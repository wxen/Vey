#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Offline localization check for two macOS source snapshots. No provider is run."""
import argparse
from hashlib import sha256
import json
from math import ceil
import os
from pathlib import Path
import platform
from statistics import median
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
HERE=Path(__file__).resolve().parent
FRESH="717651fed8b566a0ede5fe5cb6b5f3f899db49bd67bb99a4bbe1342a14b5511f"
SEEN="056edb87e29ced70299362b438d286eb5b969815afa71589cbe714b1c3409ac9"


def checked(path, expected):
    data=path.read_bytes()
    if sha256(data).hexdigest()!=expected:
        raise RuntimeError("Unexpected fixture digest")
    return json.loads(data)["cases"]


def build_extra(host, root, build, env, tests):
    swift=list(host.HOST)
    for folder in ("Agent","Storage","Network","Localization"):
        swift.extend(sorted((root/"platforms/apple"/folder).glob("*.swift")))
    subprocess.run(["xcrun","swiftc","-parse-as-library","-swift-version","5",
        "-target",platform.machine()+"-apple-macosx14.0","-module-cache-path",build.parent/"cache",
        "-whole-module-optimization","-import-objc-header","platforms/apple/VeyBridge.h",*host.FLAGS,
        *swift,*sorted(build.glob("*.o")),"-lc++","-lsqlite3",HERE/"Inspect.swift","-o",build/"inspect"],
        env=env,cwd=root,check=True)
    cxx=["xcrun","clang++","-std=c++17","-O1","-g0","-mmacosx-version-min=14.0",*host.FLAGS]
    subprocess.run([*cxx,"-Ivendor/agents-sdk/src",HERE/"Overlap.cpp","-o",build/"overlap"],
                   env=env,cwd=root,check=True)
    if tests:
        subprocess.run([*cxx,build/"agents.cpp.o",tests.resolve(),"-o",build/"sdk"],env=env,cwd=root,check=True)
        return subprocess.check_output([build/"sdk"],env=env,cwd=build).decode().strip()


def report(fixtures,rows):
    keep={r["id"]:r for r in rows if r["variant"]=="original"}
    if len(keep)!=len(fixtures):
        raise RuntimeError("Missing observation")
    results=[]
    for c in fixtures:
        row=keep[c["id"]]
        wanted=set(c["want"])
        used=set(row["used"])
        initial=set(row["first"])
        if set(c["blocked"]) & (used|initial):
            raise RuntimeError("Forbidden row")
        results.append({"id":c["id"],"language":c["language"],"gold":len(wanted),
                        "first":len(wanted&initial),"included":len(wanted&used),
                        "extra":len(used-wanted),"exact":wanted==used,
                        "warm_ms":row["warm_ms"],"first_ms":row["first_ms"]})
    def group(rows):
        n=len(rows)
        times=sorted(r["warm_ms"] for r in rows)
        first=sorted(r["first_ms"] for r in rows)
        return {"cases":n,**{k:sum(r[k] for r in rows) for k in ("gold","first","included","extra","exact")},
                "median_ms":round(median(times),3),"p95_ms":round(times[ceil(n*.95)-1],3),
                "initial_ms":round(median(first),3)}
    return {"all":group(results),"by_language":{k:group([r for r in results if r["language"]==k])
             for k in ("zh","en","ja")},"misses":[r["id"] for r in results if not r["exact"]],
            "lost_targets":[r["id"] for r in results if r["included"]<r["gold"]]}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for arg in ("baseline","candidate","output"):
        parser.add_argument(arg,type=Path)
    parser.add_argument("--seen",type=Path,help="Optional original H-series cases.json")
    for arm in ("baseline","candidate"):
        parser.add_argument("--"+arm+"-tests",type=Path,help="Optional matching agents-sdk/tests/test.cpp")
    args=parser.parse_args()
    roots={tag:getattr(args,tag).resolve() for tag in ("baseline","candidate")}
    sibling=roots["baseline"]/"tests/apple-recall"
    sys.path.insert(0,str(sibling))
    import run as host
    from replicate import REPLICATION
    from symmetry_run import SYMMETRY
    out=args.output.resolve()
    out.mkdir(parents=True,exist_ok=False)
    fresh=checked(HERE/"fresh.json",FRESH)
    known=checked(args.seen,SEEN) if args.seen else []
    result={"fresh":{},"prior":{},"sdk":{}}
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        work=Path(tmp)
        env=dict(os.environ,TMPDIR=str(work),CLANG_MODULE_CACHE_PATH=str(work/"cache"))
        for tag,tree in roots.items():
            host.compile_host(tree,out/(tag+"-sources.json"),work/tag,env)
            result["sdk"][tag]=build_extra(host,tree,work/tag,env,getattr(args,tag+"_tests"))
        for tag in roots:
            rows=json.loads(subprocess.check_output([work/tag/"inspect",HERE/"fresh.json",work],env=env,cwd=work))
            host.save(out/(tag+"-fresh.json"),rows)
            result["fresh"][tag]=report(fresh,rows)
        if known:
            result["seen"]={}
            for tag in roots:
                rows=json.loads(subprocess.check_output([work/tag/"inspect",args.seen.resolve(),work],env=env,cwd=work))
                host.save(out/(tag+"-seen.json"),rows)
                overlap=json.loads(subprocess.check_output([work/tag/"overlap"],input=args.seen.read_bytes(),env=env,cwd=work))
                indexed={r["id"]:r for r in rows if r["variant"]=="original"}
                selected=0
                for case in known:
                    if case["expected"]=="UNKNOWN":
                        continue
                    values=[i for i,n in enumerate(case["notes"]) if case["expected"] in n]
                    if len(values)!=1:
                        raise RuntimeError("Seen target ambiguity")
                    selected+=int(values[0] in indexed[case["id"]]["used"])
                result["seen"][tag]={"previously_seen_support":selected,"overlap":overlap}
        total=0
        for split,pin in {**host.PINS,"replication":REPLICATION,"symmetry":SYMMETRY}.items():
            command=["fixtures.py",split] if split in host.PINS else [split+".py"]
            raw=subprocess.check_output([sys.executable,"-B",*command],cwd=sibling,env=env)
            if sha256(raw).hexdigest()!=pin:
                raise RuntimeError("Existing regression inputs changed")
            path=work/(split+".json")
            path.write_bytes(raw)
            previous={}
            for tag in roots:
                data=json.loads(subprocess.check_output([work/tag/"evaluate",path,work],env=env,cwd=work))
                previous[tag]=[{k:v for k,v in row.items() if k not in ("initial_ms","ms")} for row in data["rows"]]
            if len(previous["baseline"])!=len(previous["candidate"]):
                raise RuntimeError("Regression count changed")
            changes=[(x["id"],x["budget"]) for x,y in zip(previous["baseline"],previous["candidate"]) if x!=y]
            result["prior"][split]={"checks":len(previous["baseline"]),"changed":changes,"digest":pin}
            total+=len(previous["baseline"])
        a,b=result["fresh"].values()
        result["prior_checks"]=total
        result["gates"]={"more_targets":b["all"]["included"]>a["all"]["included"],
            "no_target_loss":set(b["lost_targets"])<=set(a["lost_targets"]),
            "no_new_inexact":set(b["misses"])<=set(a["misses"]),
            "regressions":total==402 and not any(x["changed"] for x in result["prior"].values())}
        host.save(out/"results.json",result)
        print(json.dumps(result,indent=2,sort_keys=True))
        return 0 if all(result["gates"].values()) else 1


if __name__=="__main__":
    sys.exit(main())
