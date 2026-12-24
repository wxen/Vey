#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Inspect a Vey bundle and unsigned APK sets locally. No device, credentials or signing operations."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
from xml.etree import ElementTree as ET
from zipfile import ZIP_STORED, ZipFile

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE.parent), str(HERE.parents[1] / "shared/tests")]
import build_bundle as bundle
from build_bundle import ANDROID, digest, require
import verify_icons
import verify_packages as packages

ABIS = {"arm64-v8a": 183, "armeabi-v7a": 40, "x86_64": 62}
META = re.compile(r"META-INF/(?:MANIFEST\.MF|[A-Za-z0-9_-]+\.(?:SF|RSA|DSA|EC))")
FORBIDDEN = (b"/Users/", b"/home/", b".private/", b"app.wxen.vey.staging", b"qa.vey.invalid",
             b"app/wxen/vey/qa/", b"Vey Staging", b"fixture.p12", b"development.p12",
             b"VEY_ANDROID_STORE_PASSWORD", b"BEGIN PRIVATE KEY", b"BEGIN OPENSSH PRIVATE KEY",
             b"QA_VISIBILITY_MARKER", b"veyContextQA")


def translations(table: str) -> int:
    # Values are multiline JSON arrays in a JavaScript object literal.
    names = set()
    decoder = json.JSONDecoder()
    body = table.split("const lexicon = {", 1)[1].rsplit("};", 1)[0]
    body = re.sub(r"^\s*//[^\n]*", "", body, flags=re.M).strip()
    while body:
        entry = re.match(r"([A-Za-z0-9_]+)\s*:\s*", body)
        require(entry and entry[1] not in names, "Malformed or duplicate locale entry")
        names.add(entry[1])
        values, pos = decoder.raw_decode(body, entry.end())
        require(isinstance(values, list) and len(values) == 3
                and all(isinstance(v, str) and v.strip() for v in values), "Missing localized string")
        body = body[pos:].lstrip()
        if body:
            require(body.startswith(","), "Invalid locale separator")
            body = body[1:].lstrip()
    require(names, "No localized strings")
    return len(names)


def native(data: bytes, abi: str) -> list[int]:
    packages.check_elf(data, ABIS[abi])
    wide = data[4] == 2
    off = struct.unpack_from("<Q" if wide else "<I", data, 32 if wide else 28)[0]
    step, count = struct.unpack_from("<HH", data, 54 if wide else 42)
    alignments = []
    stack_safe = relro = False
    for index in range(count):
        pos = off + step * index
        tag = struct.unpack_from("<I", data, pos)[0]
        flags = struct.unpack_from("<I", data, pos + (4 if wide else 24))[0]
        if tag == 0x6474E551:
            stack_safe = not (flags & 1)
        if tag == 0x6474E552:
            relro = True
        if tag == 1:
            offset, address = struct.unpack_from("<QQ" if wide else "<II", data, pos + (8 if wide else 4))
            align = struct.unpack_from("<Q" if wide else "<I", data, pos + (48 if wide else 28))[0]
            require(align >= 16384 and not (align & (align - 1)) and (address - offset) % align == 0,
                    "Incompatible ELF load segment")
            require(flags & 3 != 3, "Writable executable load segment")
            alignments.append(align)
    require(stack_safe and relro and alignments, "Missing native protection or segment")
    return alignments


def inspect_bundle(z: ZipFile, reference: ZipFile, unsigned: Path | None) -> dict:
    packages.check_members(z)
    packages.check_members(reference)
    names = set(z.namelist())
    metadata = {name for name in names if name.startswith("META-INF/")}
    require(all(META.fullmatch(name) for name in metadata), "Unexpected signing metadata")
    require(bool(metadata) == bool(unsigned), "Supply the unsigned reference for a signed bundle only")
    if unsigned:
        with ZipFile(unsigned) as source:
            packages.check_members(source)
            require(set(source.namelist()) == names - metadata, "The signed bundle changed the payload set")
            for name in source.namelist():
                require(source.read(name) == z.read(name), "The signed bundle changed " + name)
    payload = {name for name in reference.namelist() if name.startswith(("assets/", "lib/", "res/"))}
    expected = {"base/" + name for name in payload} | {
        "BundleConfig.pb", "base/manifest/AndroidManifest.xml", "base/dex/classes.dex",
        "base/resources.pb", "base/assets.pb", "base/native.pb"}
    require(names - metadata == expected, "Unexpected or missing production entry")
    require({name for name in payload if name.startswith("lib/")} ==
            {f"lib/{abi}/libvey.so" for abi in ABIS}, "Unexpected ABI or library")
    matched = 0
    for name in sorted(expected):
        data = z.read(name)
        require(not any(marker in data for marker in FORBIDDEN), "Private or test marker in " + name)
        require(not re.search(rb"(?<![A-Za-z0-9_])(?:sk-|AIza)[A-Za-z0-9_-]{25,}", data),
                "Review possible credential in " + name)
        if name == "base/dex/classes.dex" or name.startswith(("base/assets/", "base/lib/")) or name.endswith(".png"):
            original = "classes.dex" if name == "base/dex/classes.dex" else name.removeprefix("base/")
            require(data == reference.read(original), "Different application bytes in " + name)
            matched += 1
    packages.check_ui(z, "base/assets/")
    require(b'["en-US","zh-CN","ja-JP"]' in z.read("base/assets/app.js"), "Unexpected locale list")
    return {"payloadEntries": len(expected), "referenceMembersMatched": matched,
            "localizations": ["en-US", "zh-CN", "ja-JP"],
            "translatedKeys": translations(z.read("base/assets/words.js").decode()),
            "nativeLoadAlignments": {abi: native(z.read(f"base/lib/{abi}/libvey.so"), abi) for abi in ABIS}}


def main():
    if not __debug__:
        raise SystemExit("Run the verifier with ordinary Python, without -O")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", required=True, type=Path)
    parser.add_argument("--bundletool", required=True, type=Path)
    parser.add_argument("--reference-apk", required=True, type=Path, help="Verified non-staging APK from the same sources")
    parser.add_argument("--unsigned-reference", type=Path)
    parser.add_argument("--upload-cert-sha256", help="Expected public upload certificate fingerprint for a signed AAB")
    parser.add_argument("--report", type=Path, required=True, help="New local JSON receipt")
    args = parser.parse_args()
    require(bool(args.unsigned_reference) == bool(args.upload_cert_sha256), "Provide both signed-mode parameters")
    pin = re.sub(r"[:\s]", "", args.upload_cert_sha256 or "")
    if args.unsigned_reference:
        require(re.fullmatch(r"[0-9A-Fa-f]{64}", pin), "Expected a SHA-256 certificate fingerprint")
    jar = args.bundletool.resolve(strict=True)
    require(digest(jar) == bundle.BUNDLETOOL_SHA256, "Unexpected bundletool binary")
    bt = Path(os.environ["ANDROID_BUILD_TOOLS"]).resolve(strict=True)
    suffix = ".exe" if os.name == "nt" else ""
    aapt = bt / ("aapt2" + suffix)
    source = args.bundle.resolve(strict=True)
    packages.android(args.reference_apk)
    original, _ = verify_icons.apk(args.reference_apk)
    with ZipFile(source) as z, ZipFile(args.reference_apk) as ref:
        result = inspect_bundle(z, ref, args.unsigned_reference)
    with tempfile.TemporaryDirectory() as folder:
        tmp = Path(folder)
        home = tmp / "home"
        home.mkdir()
        java = ["java", "-Xmx512m", "-Duser.home=" + str(home), "-Djava.io.tmpdir=" + str(tmp)]
        def tool(*command):
            return subprocess.check_output([*java, "-jar", jar, *command, f"--bundle={source}"])
        tool("validate")
        config = json.loads(tool("dump", "config"))
        opt = config["optimizations"]["uncompressNativeLibraries"]
        require(opt == bundle.CONFIG["optimizations"]["uncompressNativeLibraries"], "Incorrect native APK policy")
        manifest = ET.fromstring(tool("dump", "manifest", "--module=base"))
        identity = bundle.manifest_check(manifest)
        require(identity == bundle.manifest_check(ET.parse(bundle.HERE / "AndroidManifest.xml").getroot()),
                "Manifest differs from the current release")
        permissions = sorted(x.get(ANDROID + "name") for x in manifest.findall("uses-permission"))
        require(permissions == ["android.permission.INTERNET", "android.permission.RECORD_AUDIO"], "Review permission changes")
        result.update({"package": manifest.get("package"), "version": identity[0], "versionCode": int(identity[1]),
                       "minSdk": 26, "targetSdk": 36, "permissions": permissions,
                       "nativeAPKPolicy": opt, "bundletool": bundle.BUNDLETOOL})
        subprocess.run(["javac", "-proc:none", "-cp", jar, "-d", tmp, HERE / "UnsignedApks.java"], check=True)
        subprocess.run([*java, "-cp", os.pathsep.join((str(jar), str(tmp))), "UnsignedApks",
                        source, aapt, tmp, *([pin] if pin else [])], check=True)
        summaries = []
        seen = set()
        with ZipFile(source) as parent:
            for kind in ["DEFAULT", "UNIVERSAL"]:
                with ZipFile(tmp / (kind + ".apks")) as apkset:
                    packages.check_members(apkset)
                    for index, entry in enumerate(apkset.namelist()):
                        if not entry.endswith(".apk"):
                            continue
                        raw = apkset.read(entry)
                        path = tmp / f"{kind}-{index}.apk"
                        path.write_bytes(raw)
                        subprocess.run([bt / ("zipalign" + suffix), "-c", "-P", "16", "4", path], check=True)
                        with ZipFile(path) as apk:
                            packages.check_members(apk)
                            require(b"APK Sig Block 42" not in raw and not any(
                                name.startswith("META-INF/") for name in apk.namelist()), "Generated APK unexpectedly signed")
                            xml = verify_icons.axml(apk.read("AndroidManifest.xml"))
                            app = verify_icons.node(xml, "application")
                            require(xml["package"] == result["package"] and xml["versionCode"] == result["versionCode"]
                                    and app.get("extractNativeLibs") is False
                                    and not app.get("debuggable") and not app.get("testOnly"), "APK policy mismatch")
                            offsets = {}
                            for name in apk.namelist():
                                if name.startswith("lib/"):
                                    pos = packages.data_offset(apk, name)
                                    require(pos % 16384 == 0 and apk.getinfo(name).compress_type == ZIP_STORED,
                                            "Native APK alignment or compression error")
                                    offsets[name] = pos
                                    if kind == "DEFAULT":
                                        seen.add(name)
                                if name.startswith(("lib/", "assets/")) or name == "classes.dex":
                                    member = "base/dex/classes.dex" if name == "classes.dex" else "base/" + name
                                    require(apk.read(name) == parent.read(member), "Generated APK differs in " + name)
                        if kind == "UNIVERSAL":
                            packages.android(path)
                            icons, _ = verify_icons.apk(path)
                            require(icons == original, "Launcher, SDK or app identity drift")
                            result["launcherAliases"] = icons["android"]["aliases"]
                        summaries.append({"file": entry, "nativeOffsets": offsets})
        require(seen == {f"lib/{abi}/libvey.so" for abi in ABIS} and "launcherAliases" in result,
                "Incomplete APK coverage")
        result["unsignedLocalAPKs"] = summaries
    result.update({"bundleSHA256": digest(source), "referenceApkSHA256": digest(args.reference_apk),
                   "verifiedUploadCertificate": bool(pin), "bytes": source.stat().st_size})
    with args.report.open("x", encoding="utf-8") as out:
        json.dump(result, out, ensure_ascii=False, indent=2, sort_keys=True)
        out.write("\n")
    print(f"Verified {result['payloadEntries']} bundle entries, {len(summaries)} unsigned test APKs "
          f"and {result['translatedKeys']} three-language strings.")


if __name__ == "__main__":
    main()
