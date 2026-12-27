#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Build and validate an unsigned Vey production AAB, without a signing identity or device."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import subprocess
import sys
import tempfile
from xml.etree import ElementTree as ET
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile, ZipInfo

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
if "VEY_SDK_ROOT" in os.environ:
    raise SystemExit("Use the committed vendor tree for a release bundle. Unset VEY_SDK_ROOT.")
import build as apk

BUNDLETOOL = "1.18.3"
BUNDLETOOL_SHA256 = "a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29"
ANDROID = "{http://schemas.android.com/apk/res/android}"
CONFIG = {"optimizations": {"uncompressNativeLibraries": {
    "enabled": True, "alignment": "PAGE_ALIGNMENT_16K"}}}


def require(value, message):
    if not value:
        raise ValueError(message)


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def manifest_check(root: ET.Element) -> tuple[str, str]:
    require(root.get("package") == "app.wxen.vey", "Unexpected production application ID")
    version, code = root.get(ANDROID + "versionName"), root.get(ANDROID + "versionCode")
    require(version and code and code.isdigit() and int(code) > 0, "Missing release version")
    sdk = root.find("uses-sdk")
    require(sdk is not None and sdk.get(ANDROID + "minSdkVersion") == "26"
            and sdk.get(ANDROID + "targetSdkVersion") == "36", "Review SDK changes before release")
    app = root.find("application")
    require(app is not None and app.get(ANDROID + "label") == "Vey", "Missing Vey application")
    for key in ("debuggable", "testOnly"):
        require(app.get(ANDROID + key, "false") == "false", "Found a development-only flag")
    for key in ("allowBackup", "usesCleartextTraffic", "extractNativeLibs"):
        require(app.get(ANDROID + key) == "false", "Unexpected manifest setting for " + key)
    require(root.find("instrumentation") is None and app.find("provider") is None,
            "Unexpected instrumentation or provider")
    return version, code


def write_module(archive: Path, dex: Path, libraries, module: Path):
    # Supply a single base module containing only production resources and code.
    seen = set()
    with ZipFile(archive) as resources, ZipFile(module, "x") as output:
        def add(name, payload, compression=ZIP_DEFLATED):
            path = PurePosixPath(name)
            require(not path.is_absolute() and ".." not in path.parts and "\\" not in name
                    and name not in seen, "Invalid or repeated module path")
            seen.add(name)
            entry = ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            entry.external_attr = 0o100644 << 16
            output.writestr(entry, payload, compress_type=compression)

        for entry in sorted(resources.infolist(), key=lambda f: f.filename):
            name = entry.filename
            require(name in {"AndroidManifest.xml", "resources.pb"} or name.startswith(("res/", "assets/")),
                    "Unexpected linked resource " + name)
            if name == "AndroidManifest.xml":
                name = "manifest/" + name
            add(name, resources.read(entry))
        require({"manifest/AndroidManifest.xml", "resources.pb", "assets/index.html"} <= seen,
                "Missing protobuf manifest, resource table or UI")
        add("dex/classes.dex", dex.read_bytes())
        for file, name in libraries:
            add(name, file.read_bytes(), ZIP_STORED)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundletool", type=Path, required=True, help="Pinned bundletool-all-1.18.3.jar")
    parser.add_argument("--build", type=Path, default=apk.ROOT / ".build/android-bundle")
    parser.add_argument("--output", type=Path, required=True, help="New unsigned .aab output")
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--native-symbols", type=Path,
                        help="Also export a new private, ABI-indexed symbol table ZIP")
    parser.add_argument("--llvm-objcopy", type=Path,
                        help="Trusted llvm-objcopy executable, default is the selected NDK tool")
    args = parser.parse_args()
    apk.configure_symbols(args)
    if args.native_symbols is not None:
        import native_symbols
        args.native_symbols = args.native_symbols.absolute()
        require(args.native_symbols.suffix == ".zip" and not args.native_symbols.exists()
                and not args.native_symbols.is_symlink(), "Select a new private .zip path")
    tool = args.bundletool.resolve(strict=True)
    require(digest(tool) == BUNDLETOOL_SHA256, "Incorrect bundletool SHA-256")
    output = args.output.absolute()
    require(output.suffix.lower() == ".aab" and not output.exists() and not output.is_symlink(),
            "Select a new .aab path. Existing files are never overwritten.")
    manifest = HERE / "AndroidManifest.xml"
    identity = manifest_check(ET.parse(manifest).getroot())
    sdk = Path(os.getenv("ANDROID_HOME", "."))
    jar = Path(os.getenv("ANDROID_JAR", sdk / "platforms/android-36/android.jar")).resolve(strict=True)
    bt = Path(os.getenv("ANDROID_BUILD_TOOLS", sdk / "build-tools/36.0.0")).resolve(strict=True)
    aapt2 = bt / ("aapt2.exe" if os.name == "nt" else "aapt2")
    d8 = bt / ("d8.bat" if os.name == "nt" else "d8")
    args.build.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.build.resolve()) as tmp:
        work = Path(tmp)
        args.build = work / "objects"
        args.abis = tuple(apk.ABIS)
        home = work / "java-home"
        home.mkdir()
        java = ["java", "-Xmx512m", "-Duser.home=" + str(home), "-Djava.io.tmpdir=" + str(work),
                "-jar", str(tool)]
        require(subprocess.check_output([*java, "version"], text=True).strip() == BUNDLETOOL,
                "Unexpected bundletool version")
        libs = apk.shared_objects(args, work)
        resources = apk.generate_resources(work)
        assets = work / "assets"
        apk.stage_web(assets, True)
        apk.notices(assets / "notices")
        subprocess.run([aapt2, "compile", "--dir", resources, "-o", work / "res.zip"], check=True)
        linked = work / "linked.zip"
        # Resource protobufs otherwise retain paths to the local build tree.
        subprocess.run([aapt2, "link", "--proto-format", "--exclude-sources", "-I", jar, "--manifest", manifest,
                        "-A", assets, "--min-sdk-version", "26", "--target-sdk-version", "36",
                        "-o", linked, work / "res.zip"], check=True)
        classes = work / "classes"
        classes.mkdir()
        subprocess.run(["javac", "--release", "8", "-encoding", "UTF-8", "-g:none", "-cp", jar,
                        "-d", classes, *apk.java_sources(work, False)], check=True)
        subprocess.run([d8, "--min-api", "26", "--lib", jar, "--release", "--output", work,
                        *sorted(classes.rglob("*.class"))], check=True)
        require(sorted(p.name for p in work.glob("*.dex")) == ["classes.dex"], "Review multidex layout")
        module, config, bundle = work / "base.zip", work / "BundleConfig.json", work / "unsigned.aab"
        write_module(linked, work / "classes.dex", libs, module)
        config.write_text(json.dumps(CONFIG), encoding="utf-8")
        subprocess.run([*java, "build-bundle", f"--modules={module}", f"--config={config}",
                        f"--output={bundle}"], check=True)
        subprocess.run([*java, "validate", f"--bundle={bundle}"], check=True)
        actual = subprocess.check_output([*java, "dump", "manifest", f"--bundle={bundle}",
                                          "--module=base"])
        require(manifest_check(ET.fromstring(actual)) == identity, "Packaged application identity changed")
        packed = json.loads(subprocess.check_output([*java, "dump", "config", f"--bundle={bundle}"]))
        require(packed["optimizations"]["uncompressNativeLibraries"] == CONFIG["optimizations"]["uncompressNativeLibraries"],
                "The bundle must request uncompressed, 16 KiB-aligned native libraries")
        with ZipFile(bundle) as z:
            require(z.testzip() is None and not any(n.startswith("META-INF/") for n in z.namelist()),
                    "Unexpected signature or corrupt unsigned bundle")
            require({n for n in z.namelist() if n.startswith("base/lib/")} ==
                    {"base/lib/" + abi + "/libvey.so" for abi in apk.ABIS}, "Unexpected native slices")
            private_markers = (b"/Users/", b"/home/", b".private/cross/", b"app.wxen.vey.staging",
                               b"app/wxen/vey/qa/", b"qa.vey.invalid", b"BEGIN PRIVATE KEY",
                               str(work).encode(), str(apk.ROOT).encode())
            for name in z.namelist():
                data = z.read(name)
                require(not any(marker in data for marker in private_markers),
                        "Unexpected build or staging marker in " + name)
            require(z.read("base/dex/classes.dex") == (work / "classes.dex").read_bytes(),
                    "Changed DEX payload")
        if args.native_symbols is not None:
            native_symbols.write(bundle, work / "symbols", args.native_symbols)
        output.parent.mkdir(parents=True, exist_ok=True)
        with output.open("xb") as dest, bundle.open("rb") as source:
            shutil.copyfileobj(source, dest)
        require(digest(output) == digest(bundle), "Bundle output readback failed")
    print(f"Unsigned Vey {identity[0]} ({identity[1]}) bundle")
    print(digest(output), output)


if __name__ == "__main__":
    main()
