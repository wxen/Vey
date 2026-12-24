#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Offline follow-up. Preserve first-stage, ranked and visible output separately."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode=True
HERE=Path(__file__).resolve().parent
PIN="ddca181762a7e38f29e6a953713012d12d344aa4d1a627232a16e1f029c2c5c8"


def controls(previous):
    rows=[]
    for case in previous:
        if case["id"] not in ("P03-zh","P11-zh"):
            continue
        q=case["question"]
        literal=q.split(" ")[-1].rstrip("。")
        first=q.split("？")[0]+"？"
        for variant,text in [("original",q),("lowercase",q.replace(literal,literal.lower())),
                             ("space",q.replace(" "+literal,literal)),("plain",first),
                             ("direct",first+"如果没写，只答 "+literal+"。")]:
            rows.append(dict(case,id=case["id"]+"_"+variant,question=text))
    return rows


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for field in ("original","japanese","combined","output"):
        parser.add_argument(field,type=Path)
    parser.add_argument("--localized",type=Path,default=HERE.parent,help="Path to the first localized probe")
    parser.add_argument("--seen",type=Path,help="Optional H-series synthetic cases")
    for arm in ("original","japanese","combined"):
        parser.add_argument("--"+arm+"-tests",type=Path,help="Matching optional SDK contract test")
    args=parser.parse_args()
    arms={k:getattr(args,k).resolve() for k in ("original","japanese","combined")}
    old=args.localized.resolve()
    common=arms["original"]/"tests/apple-recall"
    sys.path[:0]=[str(old),str(common)]
    import replay
    import run as host
    from replicate import REPLICATION
    from symmetry_run import SYMMETRY
    out=args.output.resolve()
    out.mkdir(parents=True,exist_ok=False)
    groups={"fresh":(HERE/"fresh.json",PIN),"previous":(old/"fresh.json",replay.FRESH)}
    observed=replay.checked(args.seen,replay.SEEN) if args.seen else None
    result={"sdk":{},"groups":{},"prior":{},"gates":{}}
    with tempfile.TemporaryDirectory(dir=out) as scratch:
        work=Path(scratch)
        env=dict(os.environ,TMPDIR=str(work),CLANG_MODULE_CACHE_PATH=str(work/"cache"))
        def inspect(arm, fixture):
            return json.loads(subprocess.check_output([work/arm/"inspect",fixture,work],cwd=work,env=env))
        for arm,tree in arms.items():
            host.compile_host(tree,out/(arm+"-sources.json"),work/arm,env)
            result["sdk"][arm]=replay.build_extra(host,tree,work/arm,env,getattr(args,arm+"_tests"))
        for label,(path,digest) in groups.items():
            fixtures=replay.checked(path,digest)
            stats=result["groups"][label]={}
            rows={}
            for arm in arms:
                rows[arm]=inspect(arm,path)
                stats[arm]=replay.report(fixtures,rows[arm])
                host.save(out/(arm+"-"+label+".json"),rows[arm])
            for prior in ("original","japanese"):
                lost,added=[],[]
                for c,a,b in zip(fixtures,rows[prior],rows["combined"]):
                    target=set(c["want"])
                    if (set(a["used"])&target)-set(b["used"]):
                        lost.append(c["id"])
                    if (set(b["used"])-target)-set(a["used"]):
                        added.append(c["id"])
                result["gates"][label+"-vs-"+prior]=not (lost or added)
            result["gates"][label+"-improvement"]=stats["combined"]["all"]["included"]>stats["japanese"]["all"]["included"]
        host.save(work/"controls.json",{"cases":controls(replay.checked(old/"fresh.json",replay.FRESH))})
        host.save(out/"controls.json",{arm:inspect(arm,work/"controls.json") for arm in arms})
        if observed:
            result["known_H"]={}
            for arm in arms:
                original=[x for x in inspect(arm,args.seen.resolve()) if x["variant"]=="original"]
                host.save(out/(arm+"-seen.json"),original)
                support=[x["id"] for c,x in zip(observed,original) if c["expected"]!="UNKNOWN" and
                         any(c["expected"] in c["notes"][index] for index in x["used"])]
                result["known_H"][arm]=len(support)
            result["gates"]["seen_support"]=result["known_H"]["combined"]==12
        for split,pin in {**host.PINS,"replication":REPLICATION,"symmetry":SYMMETRY}.items():
            command=["fixtures.py",split] if split in host.PINS else [split+".py"]
            raw=subprocess.check_output([sys.executable,"-B",*command],cwd=common,env=env)
            if sha256(raw).hexdigest()!=pin:
                raise RuntimeError("Unexpected earlier fixture digest")
            path=work/(split+".json")
            path.write_bytes(raw)
            comparisons=[]
            for arm in arms:
                data=json.loads(subprocess.check_output([work/arm/"evaluate",path,work],cwd=work,env=env))
                comparisons.append([{k:v for k,v in row.items() if k not in ("initial_ms","ms")} for row in data["rows"]])
            if len({len(group) for group in comparisons})!=1:
                raise RuntimeError("Regression count mismatch")
            changed=[(a["id"],a["budget"]) for a,b,c in zip(*comparisons) if not a==b==c]
            result["prior"][split]={"checks":len(comparisons[0]),"changed":changed}
        result["gates"]["prior"]=sum(x["checks"] for x in result["prior"].values())==402 and not any(
            x["changed"] for x in result["prior"].values())
        host.save(out/"summary.json",result)
        print(json.dumps(result,indent=2,sort_keys=True))
        return 0 if all(result["gates"].values()) else 1


if __name__=="__main__":
    sys.exit(main())
