#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run the new set first, then verify all previous sets as regression checks."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from run import HERE, PINS, compile_host, save
from replicate import REPLICATION
from score import compare

SYMMETRY = "202b1b2653f10fa190bb784f68e1d141afa41688bd87b44a617964a00da9474c"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("baseline","second","final","output"):
        parser.add_argument(name,type=Path)
    args=parser.parse_args()
    roots={name:getattr(args,name).resolve() for name in ("baseline","second","final")}
    out=args.output.resolve()
    out.mkdir(parents=True,exist_ok=False)
    with tempfile.TemporaryDirectory(dir=out) as folder:
        work=Path(folder)
        env=dict(os.environ,TMPDIR=str(work),CLANG_MODULE_CACHE_PATH=str(work/"cache"))
        for label,root in roots.items():
            compile_host(root,out/(label+"-sources.json"),work/label,env)
        for split,digest in [("symmetry",SYMMETRY),("replication",REPLICATION),*PINS.items()]:
            cmd=["fixtures.py",split] if split in PINS else [split+".py"]
            raw=subprocess.check_output([sys.executable,"-B",*cmd],cwd=HERE,env=env)
            if hashlib.sha256(raw).hexdigest()!=digest:
                raise ValueError("Fixture mismatch")
            path=out/(split+"-inputs.json")
            path.write_bytes(raw)
            inputs=json.loads(raw)
            results={}
            for label in roots:
                response=subprocess.check_output([work/label/"evaluate",path,work],env=env,cwd=work)
                results[label]=json.loads(response)
                save(out/(label+"-"+split+".json"),results[label])
            report=compare(results["baseline"],results["final"],inputs)
            previous=compare(results["second"],results["final"],inputs)
            report["second"]=previous["baseline"]
            report["regressions_from_second"]=previous["regressions"]
            report["recoveries_from_second"]=previous["recoveries"]
            report["gates"]["no_new_losses"]=not previous["regressions"]
            if split=="challenge":
                report["gates"]["original_loss_recovered"]="zh-two-fields@4096" not in report["regressions"]
            if split=="replication":
                report["gates"]["replication_loss_recovered"]="zh-different-width@24576" in previous["recoveries"]
            save(out/(split+"-report.json"),report)
            print(split,report["candidate"]["all"],report["gates"],flush=True)
        for label in roots:
            result=subprocess.check_output([work/label/"scan",work],cwd=work,env=env)
            save(out/(label+"-scan.json"),json.loads(result))


if __name__=="__main__":
    main()
