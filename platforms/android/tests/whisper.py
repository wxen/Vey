#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Offline variant checks. Optionally inspect a pair of APKs with matching ABIs."""
from __future__ import annotations
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZIP_STORED
import argparse
import struct
import sys

android = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(android))
import build
import local_whisper as voice
from native_symbols import inspect, require


def inputs():
    pins = (android.parents[1] / "examples/local-voice/whisper/build_whisper.sh").read_text()
    for value in (voice.COMMIT, *voice.ARCHIVE[1:], *voice.MODEL):
        require(str(value) in pins, "Input differs from the reviewed example")
    adapter = (voice.HERE / "RecordingDecoder.java").read_text()
    require(all(str(value) in adapter for value in voice.MODEL), "Runtime model checks differ from packaging")
    with TemporaryDirectory() as tmp:
        work = Path(tmp)
        for staging in (False, True):
            for enabled in (False, True):
                files = build.java_sources(work, staging, enabled)
                adapter = voice.HERE if enabled else android / "src/app/wxen/vey"
                selected = [p for p in files if p.name == "RecordingDecoder.java"]
                require(selected == [adapter / "RecordingDecoder.java"], "Expected one decoder factory")
        name = "sample"
        out = work / "private"
        out.mkdir()
        spec = (name, 3, sha256(b"abc").hexdigest())
        for content in (None, b"", b"abcd", b"bad"):
            if content is not None:
                (work / name).write_bytes(content)
            try:
                voice.checked_copy(work, out, spec)
            except ValueError:
                require(not (out / name).exists(), "Rejected input was staged")
            else:
                raise AssertionError("Accepted missing, truncated, oversized or altered input")
        (work / name).write_bytes(b"abc")
        require(voice.checked_copy(work, out, spec).read_bytes() == b"abc", "Copy changed validated bytes")
    print("Pinned sizes and hashes, invalid inputs and both Java source sets passed.")


def pair(default, variant):
    with ZipFile(default) as plain, ZipFile(variant) as apk, variant.open("rb") as raw:
        before, after = set(plain.namelist()), set(apk.namelist())
        require(len(before) == len(plain.infolist()) and len(after) == len(apk.infolist()), "Duplicate entries")
        abis = {abi for abi in build.ABIS if f"lib/{abi}/libvey.so" in before}
        require(abis and voice.ASSET not in before and "assets/notices/whisper.txt" not in before and
                b"vey_whisper" not in plain.read("classes.dex"), "Unexpected default APK contents")
        base = {f"lib/{abi}/libvey.so" for abi in abis}
        extra = {f"lib/{abi}/libvey_whisper.so" for abi in abis}
        require({p for p in before if p.startswith("lib/")} == base, "Unexpected default ABI")
        require({p for p in after if p.startswith("lib/")} == base | extra, "Variant ABI mismatch")
        require(all(apk.read(p) == plain.read(p) for p in base), "Core library changed")
        require(b"vey_whisper" in apk.read("classes.dex"), "Missing adapter")
        notices = apk.read("assets/notices/whisper.txt")
        require(all(k in notices for k in (b"MIT License", b"OpenAI", b"ggml authors", b"Jeffrey Quesnelle")),
                "Missing license")
        for name in sorted(extra | {voice.ASSET}):
            entry = apk.getinfo(name)
            require(entry.compress_type == ZIP_STORED, "Compressed native input")
            raw.seek(entry.header_offset + 26)
            filename, fields = struct.unpack("<HH", raw.read(4))
            offset = entry.header_offset + 30 + filename + fields
            data = apk.read(entry)
            if name == voice.ASSET:
                require(offset % 4 == 0 and len(data) == voice.MODEL[1] and
                        sha256(data).hexdigest() == voice.MODEL[2], "Incorrect model asset")
                raw.seek(offset)
                require(raw.read(len(data)) == data, "Direct mapping mismatch")
                continue
            metadata = inspect(data, name.split("/")[1])
            require(offset % 16384 == 0 and not metadata["hasSymtab"] and not metadata["hasDebug"] and
                    b"Java_app_wxen_vey_RecordingDecoder_decode\0" in data and b"libc++_shared.so" not in data,
                    "Check JNI export, stripping, static runtime or alignment")
        print("Default and optional APK checks passed for", ", ".join(sorted(abis)))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apks", nargs=2, metavar=("DEFAULT", "OPTIONAL"), type=Path)
    args = parser.parse_args()
    inputs()
    if args.apks:
        pair(*args.apks)
