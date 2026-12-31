#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Preview or apply one Vey release version and build across the client targets."""
import argparse
import os
from pathlib import Path
import re
import shutil
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PROJECT = "project.yml"
XCODE = "Vey.xcodeproj/project.pbxproj"
ANDROID = "platforms/android/AndroidManifest.xml"
MSIX = "platforms/windows/AppxManifest.xml"
ASSEMBLY = "platforms/windows/Vey.manifest"

# Replace just the captured value. Each field has one owner except for the
# project-level Debug and Release settings in the generated Xcode project.
FIELDS = {
    PROJECT: [(r'^[ \t]*MARKETING_VERSION:[ \t]*"([^"\r\n]*)"', "version"),
              (r'^[ \t]*CURRENT_PROJECT_VERSION:[ \t]*"([^"\r\n]*)"', "build")],
    XCODE: [(r'^[ \t]*MARKETING_VERSION = ([^;\r\n]*);', "version"),
            (r'^[ \t]*CURRENT_PROJECT_VERSION = ([^;\r\n]*);', "build")],
    ANDROID: [(r'<manifest\b[^>]*?\sandroid:versionName="([^"]*)"', "version"),
              (r'<manifest\b[^>]*?\sandroid:versionCode="([^"]*)"', "build")],
    MSIX: [(r'<Identity\b[^>]*?\sVersion="([^"]*)"', "windows")],
    ASSEMBLY: [(r'<assemblyIdentity\b[^>]*?\sversion="([^"]*)"', "windows")],
    "platforms/windows/build.py": [(r'^VERSION = "([^"\r\n]*)"', "windows")],
    "platforms/windows/Vey.rc": [
        (r'^FILEVERSION ([^\r\n]*)', "resource"), (r'^PRODUCTVERSION ([^\r\n]*)', "resource"),
        (r'^[ \t]*VALUE "FileVersion", "([^"]*)\\0"', "windows"),
        (r'^[ \t]*VALUE "ProductVersion", "([^"]*)\\0"', "version"),
    ],
    "platforms/shared/ui/app.js": [(r'"Vey ([^"\r\n]*) · "', "version")],
}


def values(version, build):
    if (not re.fullmatch(r"[1-9][0-9]{0,4}(?:\.(?:0|[1-9][0-9]{0,4})){2}", version)
            or any(int(n) > 65535 for n in version.split("."))):
        raise ValueError("Expected major.minor.patch with major 1-65535 and minor/patch 0-65535")
    if not re.fullmatch(r"[1-9][0-9]{0,9}", build) or int(build) > 2_100_000_000:
        raise ValueError("Expected an integer build from 1 to 2100000000")
    return dict(version=version, build=build, windows=version + ".0", resource=version.replace(".", ",") + ",0")


def check_manifest(name, text, expected):
    # The markup and the version-bearing node must agree. A commented-out
    # element or a nested dependency cannot stand in for the real identity.
    root = ET.fromstring(text)
    if name == ANDROID:
        ns = "{http://schemas.android.com/apk/res/android}"
        if (root.tag != "manifest" or root.get(ns + "versionName") != expected["version"]
                or root.get(ns + "versionCode") != expected["build"]):
            raise ValueError(f"{name} has unexpected versionName or versionCode")
    else:
        tag, key = ("Identity", "Version") if name == MSIX else ("assemblyIdentity", "version")
        nodes = root.findall("{*}" + tag)
        if len(nodes) != 1 or nodes[0].get(key) != expected["windows"]:
            raise ValueError(f"{name} needs one matching {tag} version")


def fields(name, text):
    if name in (PROJECT, XCODE):
        # A duplicate in Debug cannot compensate for a missing Release entry.
        sections = [text] if name == PROJECT else text.split("isa = XCBuildConfiguration;")[1:]
        for key in ("MARKETING_VERSION", "CURRENT_PROJECT_VERSION"):
            owners = []
            for section in sections:
                slots = re.findall(rf"^[ \t]*{key}[ \t]*[:=]", section, re.MULTILINE)
                config = re.search(r"^[ \t]*name = (\w+);", section, re.MULTILINE)
                owners.extend([config[1] if config else "base"] * len(slots))
            if sorted(owners) != (["base"] if name == PROJECT else ["Debug", "Release"]):
                raise ValueError(f"{name} has missing or ambiguous {key} settings")
    for pattern, key in FIELDS[name]:
        matches = list(re.finditer(pattern, text, re.MULTILINE))
        count = 2 if name == XCODE else 1
        if len(matches) != count:
            raise ValueError(f"{name} expected {count} {key} field(s), found {len(matches)}")
        for match in matches:
            yield key, match


def plan(root, version, build):
    originals = {}
    changes = {}
    for name in FIELDS:
        path = root / name
        if path.is_symlink() or not path.is_file() or path.resolve() != path:
            raise ValueError(f"Missing or redirected file {name}")
        originals[path] = path.read_bytes()

    manifest = originals[root / PROJECT].decode("utf-8")
    old = values(**{key: match[1] for key, match in fields(PROJECT, manifest)})
    new = values(old["version"] if version is None else version, build)
    for path, original in originals.items():
        name = path.relative_to(root).as_posix()
        text = original.decode("utf-8")
        places = list(fields(name, text))
        if name in (ANDROID, MSIX, ASSEMBLY):
            check_manifest(name, text, old)
        for key, match in sorted(places, key=lambda place: place[1].start(1), reverse=True):
            if match[1] != old[key]:
                raise ValueError(f"{name} expected {key} {old[key]}, found {match[1]!r}")
            start, end = match.span(1)
            text = text[:start] + new[key] + text[end:]
        if name in (ANDROID, MSIX, ASSEMBLY):
            check_manifest(name, text, new)
        updated = text.encode("utf-8")
        if updated != original:
            changes[path] = updated
    return old, new, originals, changes


def apply(root, originals, changes):
    # Prepare every replacement and rollback copy on the checkout filesystem
    # before replacing any target. Preserve recoverable originals on rollback failure.
    stage = Path(tempfile.mkdtemp(prefix=".set-version-", dir=root))
    keep = False
    installed = []
    try:
        for path, data in changes.items():
            for folder, content in (("old", originals[path]), ("new", data)):
                temp = stage / folder / path.relative_to(root)
                temp.parent.mkdir(parents=True, exist_ok=True)
                temp.write_bytes(content)
                shutil.copymode(path, temp)
        for path, original in originals.items():
            if path.resolve() != path or path.read_bytes() != original:
                raise ValueError(f"{path.relative_to(root)} changed during preparation")
        try:
            for path in changes:
                os.replace(stage / "new" / path.relative_to(root), path)
                installed.append(path)
        except BaseException:
            for path in reversed(installed):
                try:
                    os.replace(stage / "old" / path.relative_to(root), path)
                except OSError:
                    keep = True
            if keep:
                raise OSError(f"Rollback incomplete. Recover originals from {stage / 'old'}")
            raise
    finally:
        if not keep:
            shutil.rmtree(stage)


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--version", help="MAJOR.MINOR.PATCH (omit to keep the marketing version)")
    parser.add_argument("--build", required=True, help="Shared Apple build and Android version code")
    parser.add_argument("--write", action="store_true", help="Apply the previewed changes")
    args = parser.parse_args()
    try:
        old, new, originals, changes = plan(ROOT, args.version, args.build)
        print(f"Vey {old['version']} ({old['build']}) -> {new['version']} ({new['build']})")
        for path in changes:
            print("  " + path.relative_to(ROOT).as_posix())
        if not changes:
            print("Already aligned. No changes.")
        elif args.write:
            apply(ROOT, originals, changes)
            print(f"Updated {len(changes)} files.")
        else:
            print(f"Dry run. {len(changes)} files would change. Add --write to apply.")
    except (OSError, ValueError, ET.ParseError) as error:
        raise SystemExit(f"Version update failed. {error}") from None


if __name__ == "__main__":
    main()
