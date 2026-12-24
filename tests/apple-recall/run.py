#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run two source snapshots on macOS. All data and compiler outputs stay in a fresh folder."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from score import compare

HERE = Path(__file__).resolve().parent
PINS = {
    "development":"fa2f6f2f9806956e695f112eee849e2263dada62989ba42c856a80b6ae3c5645",
    "challenge":"1663ba25cea3525453af3477d982ea01397787dfdd4e9c30e8ab3d2ac8b193c4",
}
FLAGS = ["-Ivendor","-Icore/include","-Ivendor/agents-sdk/include","-Ivendor/ai-providers-sdk/include",
         "-Ivendor/mcp-tools-sdk/include","-Ivendor/im-gateway-sdk/include"]
NATIVE = ["core/src/Store.cpp","vendor/agents-sdk/src/agents.cpp",
          "vendor/ai-providers-sdk/src/ai_providers.cpp","vendor/mcp-tools-sdk/src/tools.cpp"]
HOST = ["vendor/app-ui-sdk/Sources/AppUI/Theme.swift","platforms/apple/Integrations/Connectors.swift",
        "platforms/apple/Settings/Services.swift","platforms/apple/Media/MediaEngine.swift",
        "platforms/apple/Media/MediaBytes.swift"]


def save(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False, sort_keys=True)+"\n", encoding="utf-8")


def snapshot(tree, sources):
    paths = set(sources + ["platforms/apple/VeyBridge.h"])
    for directory in ["vendor", "core/include"]:
        for file in (tree / directory).rglob("*"):
            if file.suffix in {".h",".hpp"}:
                paths.add(file.relative_to(tree).as_posix())
    return {p:hashlib.sha256((tree/p).read_bytes()).hexdigest() for p in sorted(paths)}


def compile_host(root, output, build, env):
    build.mkdir()
    sources = list(HOST)
    for name in ["Agent","Storage","Network","Localization"]:
        sources += [p.relative_to(root).as_posix() for p in sorted((root/"platforms/apple"/name).glob("*.swift"))]
    native = NATIVE.copy()
    catalog = "core/src/Catalog.cpp"
    headers = []
    if (root / catalog).exists():
        native.append(catalog)
        headers = ["platforms/shared/native/" + name for name in
                   ("catalog.h", "catalog-characters.h", "catalog-offline.h")]
    save(output, snapshot(root, sources + native + headers))
    cxx = ["xcrun","clang++","-std=c++17","-O1","-g0","-mmacosx-version-min=14.0",*FLAGS]
    objects = []
    def invoke(cmd):
        subprocess.run(cmd, cwd=root, env=env, check=True)
    for source in native:
        obj=build/(Path(source).name+".o")
        invoke([*cxx,"-c",source,"-o",obj])
        objects.append(obj)
    invoke(["xcrun","swiftc","-parse-as-library","-swift-version","5","-target",
            platform.machine()+"-apple-macosx14.0","-module-cache-path",build.parent/"cache",
            "-whole-module-optimization","-import-objc-header","platforms/apple/VeyBridge.h",*FLAGS,
            *sources,*objects,"-lc++","-lsqlite3",HERE/"Probe.swift","-o",build/"evaluate"])
    invoke([*cxx,HERE/"Scan.cpp",*objects[:2],"-lsqlite3","-o",build/"scan"])


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ["baseline","candidate","output"]:
        parser.add_argument(name,type=Path)
    parser.add_argument("--split",choices=[*PINS,"both"],default="both")
    args=parser.parse_args()
    out=args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    cases={}
    for split,digest in PINS.items():
        if args.split not in {split,"both"}:
            continue
        raw=subprocess.check_output([sys.executable,"-B",HERE/"fixtures.py",split])
        if hashlib.sha256(raw).hexdigest()!=digest:
            raise ValueError("The fixture digest changed")
        path=out/(split+"-inputs.json")
        path.write_bytes(raw)
        cases[split]=json.loads(raw)
    with tempfile.TemporaryDirectory(dir=out) as directory:
        work=Path(directory)
        env=dict(os.environ,TMPDIR=str(work),CLANG_MODULE_CACHE_PATH=str(work/"cache"))
        arms={"baseline":args.baseline.resolve(),"candidate":args.candidate.resolve()}
        for label,root in arms.items():
            compile_host(root,out/(label+"-sources.json"),work/label,env)
        for split,fixtures in cases.items():
            answers={}
            for arm in arms:
                raw=subprocess.check_output([work/arm/"evaluate",out/(split+"-inputs.json"),work],
                                            env=env,cwd=work)
                answers[arm]=json.loads(raw)
                save(out/(arm+"-"+split+".json"),answers[arm])
            report=compare(answers["baseline"],answers["candidate"],fixtures)
            save(out/(split+"-report.json"),report)
            for arm in arms:
                print(split,arm,report[arm]["all"])
            print("Gates",report["gates"])
        for arm in arms:
            raw=subprocess.check_output([work/arm/"scan",work],cwd=work,env=env)
            save(out/(arm+"-scan.json"),json.loads(raw))


if __name__=="__main__":
    main()
