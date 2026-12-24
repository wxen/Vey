#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""No-network Apple document preflight. Only the fixed public source paths are read."""
import argparse
from hashlib import sha256
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile

sys.dont_write_bytecode=True
from compile import HERE, native, room, swift
from checks import execute, historical
from meter import measured
from report import compare

LOCK="86edd4f5b28f85838609c3c72b15192a4c0d5a988605721f00a046bea33d70ba"
HISTORY=Path("platforms/apple/Agent/History.swift")
PARTS={"candidate":"442feea0724d0aee0a1b498e8140f354d46eac80a67c655272fa2655e0395e56",
       "revised":"13653bca4cd04936bd974b479cf48cede87a5b4d1325b0ab080d02b1362b21d7"}
PINS={"fresh":"0a758d577469f59132ef4678bb42f61ab9d638cca36d36efdd59ba92e25cfb20",
      "independent":"be7d44e60fefc49446a6467e2ab5f3ff7d9d7ea03e792c392c4934cd346e1702",
      "seen":"b9a0d2b2c894f268a34ad7fef2b47b7221563f29724b4a4af79d89858afc073e"}


def checked(data,pin):
    if sha256(data).hexdigest()!=pin:
        raise ValueError("Digest mismatch")
    return data


def fragment(original,version):
    delta=(HERE/"fragments"/(version+".diff")).read_bytes().splitlines(True)
    lines=original.splitlines(True)
    i,shift=2,0
    while i<len(delta):
        header=re.fullmatch(rb"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@\n",delta[i])
        if not header:
            raise ValueError("Invalid source fragment")
        start,count,dest,size=(int(x or 1) for x in header.groups())
        pos=start-int(count>0)+shift
        removed=delta[i+1:i+1+count]
        inserted=delta[i+1+count:i+1+count+size]
        if (pos<0 or dest!=pos+int(size>0) or
            removed!=[b"-"+x for x in lines[pos:pos+count]] or len(inserted)!=size or
            any(not line.startswith(b"+") for line in inserted)):
            raise ValueError("Inapplicable source fragment")
        lines[pos:pos+count]=[x[1:] for x in inserted]
        i+=count+size+1
        shift+=size-count
    return checked(b"".join(lines),PARTS[version])


def restore(repo, work):
    lock=json.loads(checked((HERE/"sources.json").read_bytes(),LOCK))
    env={"PATH":os.defpath,"HOME":str(work),"GIT_ALLOW_PROTOCOL":"","GIT_CONFIG_GLOBAL":os.devnull,
         "GIT_NO_LAZY_FETCH":"1","GIT_CONFIG_NOSYSTEM":"1","GIT_OPTIONAL_LOCKS":"0","GIT_TERMINAL_PROMPT":"0"}
    request=["git","--no-pager","--no-replace-objects","-c","protocol.allow=never",
             "archive","--format=tar",lock["revision"],"--",*lock["files"]]
    result=subprocess.run(request,cwd=repo,env=env,stdin=subprocess.DEVNULL,capture_output=True)
    if result.returncode:
        raise RuntimeError("The pinned commit and its source objects must exist locally")
    base=work/"baseline"
    with tarfile.open(fileobj=io.BytesIO(result.stdout),mode="r:") as pack:
        for name,pin in lock["files"].items():
            target=base/name
            target.parent.mkdir(exist_ok=True,parents=True)
            with target.open("xb") as f:
                f.write(checked(pack.extractfile(name).read(),pin))
    roots={"baseline":base}
    for name in PARTS:
        target=work/name
        shutil.copytree(base,target)
        (target/HISTORY).write_bytes(fragment((base/HISTORY).read_bytes(),name))
        roots[name]=target
    return roots


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output",type=Path,help="An unused output directory")
    parser.add_argument("--repo",type=Path,default=Path.cwd())
    parser.add_argument("--seen",type=Path,help="Optional pinned original P-series input only")
    parser.add_argument("--full",action="store_true",help="Also run 402 regressions and scan measurements")
    args=parser.parse_args()
    out=args.output.resolve()
    out.mkdir(mode=0o700,parents=True,exist_ok=False)
    tests={n:HERE/(n+".json") for n in ("fresh","independent")}
    if args.seen:tests["seen"]=args.seen.resolve()
    save=lambda name,obj:(out/(name+".json")).write_text(json.dumps(obj,ensure_ascii=False,indent=2,sort_keys=True)+"\n",encoding="utf-8")
    passed=True
    with tempfile.TemporaryDirectory(dir=out) as folder:
        work=Path(folder)
        if room(work)<640:
            raise RuntimeError("Low disk space")
        roots=restore(args.repo.resolve(strict=True),work)
        native(work,roots["baseline"])
        for label,tree in roots.items():
            swift(work,tree,HERE/"Preflight.swift",work/(label+"-check"))
        for name,file in tests.items():
            cases=json.loads(checked(file.read_bytes(),PINS[name]))["cases"]
            runs={arm:json.loads(execute([work/(arm+"-check"),file,work],work)) for arm in roots}
            save(name+"-stages",runs)
            for variant in PARTS:
                report=compare(cases,runs["baseline"],runs[variant])
                save(name+"-"+variant,report)
                print(name,variant,report["all"],flush=True)
                passed &= all(report["gates"].values())
            passed &= all(a["matched"]==b["matched"] for a,b in zip(runs["candidate"],runs["revised"]))
        if args.full:
            data=historical(roots,work)
            save("historical",data)
            passed &= sum(r["count"] for r in data.values())==402 and all(
                not any(r["changes"].values()) for r in data.values())
            save("metered",measured(roots,work))
    return 0 if passed else 1


if __name__=="__main__":
    sys.exit(main())
