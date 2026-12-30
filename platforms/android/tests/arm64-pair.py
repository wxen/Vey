#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Compare the optional Arm64 kernel with the pinned ggml CPU implementation on Apple silicon."""
import argparse
from pathlib import Path
import platform
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import local_whisper as voice


def check_dispatch_guard(root, work):
    # Keep both substitution patterns intact but move the trait under the wrong key.
    cpu = root / "ggml/src/ggml-cpu"
    source = (cpu / "ggml-cpu.c").read_text(encoding="utf-8")
    edited = work / "edited"
    edited.mkdir()
    changed = source.replace("[GGML_TYPE_Q5_1]", "[GGML_TYPE_Q4_1]")
    (edited / "ggml-cpu.c").write_text(changed, encoding="utf-8")
    try:
        voice.arm64_dispatch(edited, work)
    except ValueError as error:
        if "ggml-cpu.c" in str(error) and not (work / "ggml-cpu.c").exists():
            return
        raise
    raise AssertionError("Accepted a changed ggml CPU type table")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="directory containing the pinned source.tar.gz")
    parser.add_argument("--jobs", type=int, default=3, choices=range(1, 5))
    parser.add_argument("--sanitize", action="store_true", help="enable AddressSanitizer and UndefinedBehaviorSanitizer")
    args = parser.parse_args()
    if (platform.system(), platform.machine()) != ("Darwin", "arm64"):
        parser.error("Run with native arm64 Python on macOS")
    clang = "/usr/bin/clang++"
    flags = ["-mcpu=generic", "-march=armv8-a"]
    if args.sanitize:
        flags.extend(["-fsanitize=address,undefined", "-fno-sanitize-recover=all"])
    with TemporaryDirectory() as tmp:
        work = Path(tmp)
        root = voice.prepare_sources(args.directory, work)
        check_dispatch_guard(root, work)
        driver = HERE / "arm64-pair-check.c"
        output, objects = voice.compile_ggml(root, "arm64-v8a", clang, flags, args.jobs, [driver])
        test = output / "check"
        subprocess.run([clang, *flags, "-Wl,-dead_strip", *objects, "-o", test], check=True)
        subprocess.run([test], check=True, timeout=60)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
