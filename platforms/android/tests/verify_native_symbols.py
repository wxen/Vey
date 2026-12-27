#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Validate the optional symbol path with tiny local stand-ins for application code."""
from argparse import ArgumentParser, Namespace
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch
from zipfile import ZipFile

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build
from native_symbols import TARGETS, inspect, require, verify, write


def rejects(action, reason):
    try:
        action()
    except ValueError as error:
        require(reason in str(error), "Unexpected diagnostic")
        return
    raise AssertionError("Accepted invalid state")


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--llvm-objcopy", required=True, type=Path)
    args = parser.parse_args()
    require(set(TARGETS) == set(build.ABIS), "Review new ABI")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        sample = work / "fixture.cpp"
        sample.write_text("""
static __attribute__((noinline)) unsigned internal_label(unsigned x) {
    return (x + 11u) * (x + 13u);
}
extern "C" __attribute__((visibility("default"))) unsigned public_label(unsigned x) {
    return internal_label(x);
}
""", encoding="utf-8")
        calls = []

        def compile_sample(compiler, folder, sources, flags, jobs):
            folder.mkdir(parents=True, exist_ok=True)
            obj = folder / "sample.o"
            subprocess.run([compiler, "-std=c++17", "-Os", "-g", "-fvisibility=hidden",
                            *flags, "-c", sample, "-o", obj], check=True)
            calls.append(folder.name)
            return [obj]

        out = work / "synthetic-symbols.zip"
        options = Namespace(build=work / "objects", abis=tuple(build.ABIS), jobs=1,
                            native_symbols=out, llvm_objcopy=args.llvm_objcopy)
        with patch.object(build, "compile_core", compile_sample):
            pairs = build.shared_objects(options, work)
        require(calls == list(build.ABIS), "Unexpected rebuild")
        sample_zip = work / "only-fixtures.zip"
        with ZipFile(sample_zip, "x") as raw:
            for file, name in pairs:
                raw.write(file, "base/" + name)
        write(sample_zip, work / "symbols", out)
        require(os.name == "nt" or (out.stat().st_mode & 0o077) == 0, "Unsafe output mode")
        with ZipFile(out) as symbols, ZipFile(sample_zip) as wrapped:
            for abi in TARGETS:
                name = abi + "/libvey.so"
                table = symbols.read(name)
                release = wrapped.read("base/lib/" + name)
                ident = verify(abi, table, release)
                require(ident and b"internal_label" in table and b"internal_label" not in release,
                        "Lost local function or leaked symbol table")
                require(str(work).encode() not in table, "Leaked temporary path")
                require(inspect((work / (abi + "-linked.so")).read_bytes(), abi)["hasDebug"],
                        "Debug fixture did not exercise metadata removal")
                rejects(lambda: verify(abi, release, release), "symbol library")
                rejects(lambda: verify(abi, table + b"/Users/sample/not-for-export", release), "private paths")
                rejects(lambda: inspect(release[:10], "wrong"), "ELF class")
                print(abi + " kept internal symbols only in the private ZIP and preserved the build ID.")
        try:
            write(sample_zip, work / "symbols", out)
        except FileExistsError:
            pass
        else:
            raise AssertionError("Overwrote an existing ZIP")
        original = {name: file.read_bytes() for file, name in pairs}
        with patch.object(build, "compile_core", compile_sample):
            reference = Namespace(build=work / "reference", abis=tuple(build.ABIS), jobs=1,
                                  native_symbols=True, llvm_objcopy=args.llvm_objcopy)
            build.configure_symbols(reference)
            for file, name in build.shared_objects(reference, work):
                require(original[name] == file.read_bytes(), "Reference library differs")
            old = Namespace(build=work / "legacy", abis=tuple(build.ABIS), jobs=1,
                            native_symbols=False, llvm_objcopy=None)
            build.configure_symbols(old)
            for file, _ in build.shared_objects(old, work):
                require(not inspect(file.read_bytes(), file.stem)["hasSymtab"], "Default path changed")
            sample.write_text(sample.read_text().replace("11u", "21u"))
            for file, name in build.shared_objects(reference, work):
                other = (work / "symbols" / file.stem / "libvey.so").read_bytes()
                rejects(lambda: verify(file.stem, other, original[name]), "mismatched build ID")
            print("Reference parity, legacy behavior, different builds and output protection passed.")


if __name__ == "__main__":
    main()
