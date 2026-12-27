#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Compile command-line fixtures. No app, provider session, user credentials or device."""
from pathlib import Path
import argparse, os, platform, subprocess, sys, tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
APPLE = ROOT/"platforms/apple"
WIRE = APPLE/"Network/Wire.swift"
INCLUDES = ["-Ivendor", "-Ivendor/agents-sdk/include", "-Ivendor/ai-providers-sdk/include",
            "-Ivendor/mcp-tools-sdk/include"]


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--baseline-wire", type=Path, help="Compare with an unmodified Wire.swift")
    cli.add_argument("--require-cache-split", action="store_true", help="Check explicit hit/miss precedence in the updated SDK")
    args = cli.parse_args()
    os.umask(0o077)
    if args.baseline_wire:
        args.baseline_wire = args.baseline_wire.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="vey-transport-") as tmp:
        temp=Path(tmp)
        home=temp/"home"; home.mkdir()
        cache=temp/"modules"; cache.mkdir()
        env={"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","HOME":str(home),"CFFIXED_USER_HOME":str(home),
             "TMPDIR":str(temp),"CLANG_MODULE_CACHE_PATH":str(cache),"SWIFT_MODULE_CACHE_PATH":str(cache),
             "PYTHONDONTWRITEBYTECODE":"1"}
        def run(*command):
            subprocess.run(command,cwd=ROOT,env=env,check=True,timeout=120,stdin=subprocess.DEVNULL)
        objects=[]
        for unit in ["agents-sdk/src/agents.cpp","ai-providers-sdk/src/ai_providers.cpp","mcp-tools-sdk/src/tools.cpp"]:
            dest=temp/(Path(unit).name+".o")
            run("xcrun","clang++","-std=c++17","-mmacosx-version-min=14.0","-g0","-O1",
                *INCLUDES,"-c",ROOT/"vendor"/unit,"-o",dest)
            objects.append(dest)
        flags=["xcrun","swiftc","-parse-as-library","-target",platform.machine()+"-apple-macosx14.0",
               "-swift-version","5","-strict-concurrency=complete","-warnings-as-errors",
               "-module-cache-path",cache]
        swift=[*flags,"-import-objc-header",HERE/"Bridge.h",*INCLUDES,APPLE/"Agent/Native.swift",HERE/"Defaults.swift"]
        feature=["-D","UPDATED_PROVIDER"] if args.require_cache_split else []
        run(*swift,*feature,WIRE,APPLE/"Agent/ChatTransport.swift",APPLE/"Agent/Activity.swift",
            APPLE/"Localization/Language.swift",HERE/"Host.swift",HERE/"Checks.swift",*objects,"-lc++","-o",temp/"check")
        run(sys.executable,"-B",HERE/"loopback.py",temp/"check")

        # Test the actual proxy configuration, reservation, cancellation, credential partition and
        # fallback decisions with an in-memory URLProtocol instead of changing system trust.
        source=WIRE.read_text()
        seam="let c = URLSessionConfiguration.ephemeral"
        if source.count(seam)!=1:raise RuntimeError("Update the test-only session configuration seam")
        local=temp/"MockWire.swift"
        local.write_text(source.replace(seam,seam+"\n        c.protocolClasses = [OfflineProtocol.self]"))
        run(*swift,local,HERE/"Proxy.swift",*objects,"-lc++","-o",temp/"proxy")
        run(temp/"proxy")
        run(*swift,local,APPLE/"Agent/ChatTransport.swift",APPLE/"Agent/Activity.swift",
            APPLE/"Localization/Language.swift",HERE/"Host.swift",HERE/"Balance.swift",
            *objects,"-lc++","-o",temp/"balance")
        run(temp/"balance")

        run(*swift,local,APPLE/"Agent/ChatTransport.swift",APPLE/"Agent/Activity.swift",
            APPLE/"Localization/Language.swift",HERE/"Host.swift",HERE/"Interruptions.swift",
            *objects,"-lc++","-o",temp/"interruptions")
        run(temp/"interruptions")

        if args.baseline_wire:
            for name,wire,flag in [("before",args.baseline_wire,"BASELINE"),("after",WIRE,"POOLED")]:
                run(*flags,"-O","-D",flag,wire,HERE/"Defaults.swift",HERE/"Benchmark.swift","-o",temp/name)
            run(sys.executable,"-B",HERE/"benchmark.py",temp/"before",temp/"after")

if __name__=="__main__":main()
