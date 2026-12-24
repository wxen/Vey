#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Build the pinned Apple host with a standard I/O transport, entirely offline."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
REVISION = "ddd79b9bb2ec4721a819e7f8dafef0a902b90009"
WIRE = "platforms/apple/Network/Wire.swift"
BRIDGE = "platforms/apple/VeyBridge.h"
FLAGS = ["-Ivendor", "-Icore/include", "-Ivendor/agents-sdk/include", "-Ivendor/ai-providers-sdk/include",
         "-Ivendor/mcp-tools-sdk/include", "-Ivendor/im-gateway-sdk/include"]


def copy_sources(root, work):
    """Copy only the verified compilation inputs. Never invoke git or access a provider."""
    lock = json.loads((HERE / "sources.json").read_bytes())
    if lock["revision"] != REVISION:
        raise ValueError("wrong source revision")
    for name, expected in lock["sha256"].items():
        path = Path(name)
        if path.is_absolute() or ".." in path.parts or path.parts[0] not in {"platforms", "core", "vendor"}:
            raise ValueError("invalid build input")
        blob = (root / path).read_bytes()
        if hashlib.sha256(blob).hexdigest() != expected:
            raise ValueError("Vey input differs from locked revision: " + name)
        dest = work / path
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(blob)

    # Preserve actual ServiceRoute, URL and proxy checks. Exclude all live HTTP,
    # queueing, accounting and UserDefaults code (as in the Apple evidence tests).
    wire = (work / WIRE).read_text(encoding="utf-8")
    routes = wire[:wire.index("struct TrafficCount:")].replace("import Network\n", "")
    checks = wire[wire.index("enum Wire {"):wire.index("    private static func configuration(")]
    isolated = routes + checks + "}\n"
    if any(term in isolated for term in ("URLSession", "UserDefaults", "task.resume()")):
        raise ValueError("unexpected live transport")
    (work / WIRE).write_text(isolated, encoding="utf-8")
    return sorted(lock["sha256"])


def build(root, work):
    inputs = copy_sources(root, work)
    env = {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TMPDIR": str(work),
           "HOME": str(work), "CFFIXED_USER_HOME": str(work),
           "CLANG_MODULE_CACHE_PATH": str(work / "cache")}

    def run(*args):
        subprocess.run(["xcrun", *args], cwd=work, env=env, stdin=subprocess.DEVNULL, check=True)

    def native(unit):
        output = Path(unit).name + ".o"
        run("clang++", "-O1", "-std=c++17", "-mmacosx-version-min=14.0", "-g0", *FLAGS,
            "-c", unit, "-o", output)
        return output

    with ThreadPoolExecutor(max_workers=3) as pool:
        objects = list(pool.map(native, [s for s in inputs if s.endswith(".cpp")]))
    swift = [s for s in inputs if s.endswith(".swift")]
    run("swiftc", "-swift-version", "5", "-parse-as-library", "-whole-module-optimization",
        "-target", platform.machine() + "-apple-macosx14.0", "-module-cache-path", work / "cache",
        "-import-objc-header", BRIDGE, *FLAGS, *swift, HERE / "Host.swift", *objects,
        "-lc++", "-lsqlite3", "-o", work / "host")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_root", type=Path, help="Vey source tree at the pinned revision")
    parser.add_argument("output", type=Path, help="new executable path")
    args = parser.parse_args()
    if args.output.exists() or args.output.is_symlink():
        parser.error("output must be new")
    with tempfile.TemporaryDirectory(dir=args.output.parent, prefix="vey-build-") as tmp:
        work = Path(tmp).resolve()
        build(args.source_root.resolve(strict=True), work)
        os.link(work / "host", args.output)


if __name__ == "__main__":
    main()
