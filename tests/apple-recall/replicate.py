#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run the independent replication, then replay previously known cases as regression checks."""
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
from score import compare

REPLICATION = "ead00fc1f1f041a9cf6342601be453d77102249fe283b40ed5e650403dfcf032"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("baseline","first","second","output"):
        parser.add_argument(name,type=Path)
    args = parser.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True,exist_ok=False)
    roots = {name:getattr(args,name).resolve() for name in ("baseline","first","second")}
    with tempfile.TemporaryDirectory(dir=out) as folder:
        work = Path(folder)
        env = dict(os.environ,TMPDIR=str(work),CLANG_MODULE_CACHE_PATH=str(work/"cache"))
        for label,root in roots.items():
            compile_host(root,out/(label+"-sources.json"),work/label,env)
        for split,digest in [("replication",REPLICATION),*PINS.items()]:
            cmd = ["replication.py"] if split == "replication" else ["fixtures.py",split]
            raw = subprocess.check_output([sys.executable,"-B",*cmd],cwd=HERE,env=env)
            if hashlib.sha256(raw).hexdigest()!=digest:
                raise ValueError("Fixture mismatch")
            path = out/(split+"-inputs.json")
            path.write_bytes(raw)
            inputs = json.loads(raw)
            results = {}
            for label in roots:
                result = subprocess.check_output([work/label/"evaluate",path,work],env=env,cwd=work)
                results[label] = json.loads(result)
                save(out/(label+"-"+split+".json"),results[label])
            report = compare(results["baseline"],results["second"],inputs)
            previous = compare(results["first"],results["second"],inputs)
            report["first"] = previous["baseline"]
            report["regressions_from_first"] = previous["regressions"]
            report["recoveries_from_first"] = previous["recoveries"]
            report["gates"]["no_new_losses"] = not previous["regressions"]
            if split=="challenge":
                report["gates"]["original_loss_recovered"] = "zh-two-fields@4096" in previous["recoveries"]
            save(out/(split+"-report.json"),report)
            for label in ["baseline","first","candidate"]:
                print(split,label,report[label]["all"])
            print("Gates",report["gates"])
        for label in roots:
            result = subprocess.check_output([work/label/"scan",work],env=env,cwd=work)
            save(out/(label+"-scan.json"),json.loads(result))


if __name__=="__main__":
    main()
