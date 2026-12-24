# SPDX-License-Identifier: MIT
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import sys
import time

from compile import HERE, room, swift

OLD = {
    "development":"fa2f6f2f9806956e695f112eee849e2263dada62989ba42c856a80b6ae3c5645",
    "challenge":"1663ba25cea3525453af3477d982ea01397787dfdd4e9c30e8ab3d2ac8b193c4",
    "replication":"ead00fc1f1f041a9cf6342601be453d77102249fe283b40ed5e650403dfcf032",
    "symmetry":"202b1b2653f10fa190bb784f68e1d141afa41688bd87b44a617964a00da9474c",
}


def execute(command, work):
    if room(work)<610:
        raise RuntimeError("Low scratch space. No fixture was started.")
    env=dict(PATH=os.defpath,HOME=str(work),CFFIXED_USER_HOME=str(work),TMPDIR=str(work))
    with subprocess.Popen(command,cwd=work,env=env,stdout=subprocess.PIPE,stdin=subprocess.DEVNULL) as proc:
        deadline=time.monotonic()+90
        while True:
            try:
                data,_=proc.communicate(timeout=.15)
                if proc.returncode:
                    raise RuntimeError("Local check failed")
                return data
            except subprocess.TimeoutExpired:
                if time.monotonic()>deadline or room(work)<550:
                    proc.kill()
                    raise RuntimeError("Stopped at local test safety limit")


def historical(roots, work):
    old=roots["baseline"]/"tests/apple-recall"
    for arm,tree in roots.items():
        swift(work,tree,old/"Probe.swift",work/(arm+"-regress"))
    results={}
    for key,digest in OLD.items():
        gen=[old/"fixtures.py",key] if key in {"challenge","development"} else [old/(key+".py")]
        raw=execute([sys.executable,"-B",*gen],work)
        if sha256(raw).hexdigest()!=digest:
            raise ValueError("Fixture mismatch")
        filename=work/(key+"-prior.json")
        filename.write_bytes(raw)
        compared=[]
        for tag in roots:
            result=json.loads(execute([work/(tag+"-regress"),filename,work],work))
            compared.append([{k:v for k,v in row.items() if k not in ("ms","initial_ms")}
                             for row in result["rows"]])
        if len({len(batch) for batch in compared})!=1:
            raise ValueError("Regression case count")
        changes={arm:[[left["id"],left["budget"]] for left,right in zip(compared[0],other) if left!=right]
                 for arm,other in zip(list(roots)[1:],compared[1:])}
        results[key]={"count":len(compared[0]),"changes":changes}
    return results


def costs(roots, work):
    outputs={}
    for tag,tree in roots.items():
        binary=work/(tag+"-cost")
        swift(work,tree,HERE/"Volume.swift",binary)
        outputs[tag]=json.loads(execute([binary,work],work))
    return outputs
