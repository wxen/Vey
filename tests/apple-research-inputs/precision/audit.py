#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Offline reproduction on macOS. Builds one compiler job at a time in a fresh local folder."""
import argparse
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile

sys.dont_write_bytecode=True
from score import ARMS, FIXTURES, HERE, LABELS, digest, inputs, require, stable, summarize

HISTORY = "platforms/apple/Agent/History.swift"
STORE = "platforms/apple/Storage/Store.swift"

def restore(repo,work,lock):
    # Reuse the public document preflight's pinned source list and build settings.
    for f,pin in lock["helpers"].items():
        require(digest((repo/f).read_bytes())==pin,"public helper "+f)
    helper=repo/"tests/apple-research-inputs"
    sys.path.insert(0,str(helper))
    import replay
    src=json.loads((helper/"sources.json").read_bytes())["files"]
    env={"PATH":os.defpath,"HOME":str(work),"GIT_ALLOW_PROTOCOL":"","GIT_CONFIG_GLOBAL":os.devnull,
         "GIT_NO_LAZY_FETCH":"1","GIT_CONFIG_NOSYSTEM":"1","GIT_OPTIONAL_LOCKS":"0","GIT_TERMINAL_PROMPT":"0"}
    args=["git","--no-pager","--no-replace-objects","-c","protocol.allow=never",
          "archive","--format=tar",lock["revision"],"--",*src]
    raw=subprocess.check_output(args,cwd=repo,env=env,stdin=subprocess.DEVNULL)
    roots={arm:work/arm for arm in ARMS}
    with tarfile.open(fileobj=io.BytesIO(raw),mode="r:") as archive:
        for name,pin in src.items():
            data=archive.extractfile(name).read()
            require(digest(data)==pin,"public source "+name)
            path=roots["baseline"]/name
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_bytes(data)
    shutil.copytree(roots["baseline"],roots["candidate"])
    h=(roots["baseline"]/HISTORY).read_bytes()
    (roots["candidate"]/HISTORY).write_bytes(replay.fragment(h,"candidate"))
    shutil.copytree(roots["candidate"],roots["guarded"])
    subprocess.run(["patch","-s","-f","-p1","-i",HERE/"guard.patch"],cwd=roots["guarded"],
                   stdin=subprocess.DEVNULL,check=True,env={**env,"TMPDIR":str(work)})
    for arm,tree in roots.items():
        require(digest((tree/HISTORY).read_bytes())==lock["history"][arm],arm+" code")
    return roots

def meter(tree,work):
    src=(tree/STORE).read_text(encoding="utf-8")
    before="    func request(_ args: Object) throws -> Object {"
    after="        return reply"
    require(src.count(before)==src.count(after)==1,"meter placement")
    src=src.replace(before,"    var measurements = [[Int]]()\n"+before)
    src=src.replace(after,'''        if args.string("op") == "recall" {
            measurements.append([reply.integer("scanned"),reply.integer("bytes"),(args["terms"] as? [String])?.count ?? 0])
        }
'''+after)
    path=work/"MeteredStore.swift"
    path.write_text(src,encoding="utf-8")
    return path

def run(work,roots,repo):
    from compile import native, swift
    from checks import execute, historical
    helper=repo/"tests/apple-research-inputs"
    native(work,roots["baseline"])
    docs={"fresh":helper/"fresh.json","independent":helper/"independent.json",
          "seen":repo/"tests/research-schedules/design/cases.json"}
    for name,content in inputs().items():
        (work/(name+".json")).write_bytes(content)
    measured={}
    prior={}
    for arm,tree in roots.items():
        print("Running",arm,flush=True)
        app=work/"app"
        swift(work,tree,HERE/"Probe.swift",app,{STORE:meter(tree,work)})
        rows=[v for f in inputs() for v in json.loads(execute([app,work/(f+".json"),work],work))]
        app.unlink()
        measured[arm]={row["id"]:row for row in rows}
        require(len(rows)==len(measured[arm])==sum(map(len,FIXTURES)),"test inventory")
        swift(work,tree,helper/"Preflight.swift",app)
        prior[arm]={k:stable(json.loads(execute([app,f,work],work))) for k,f in docs.items()}
        app.unlink()
    print("Running historical host checks",flush=True)
    regressions=historical(roots,work)
    return assemble(measured,prior,regressions,docs)

def assemble(measured,prior,regressions,docs):
    summary={}
    for k,path in docs.items():
        tests=json.loads(path.read_bytes())["cases"]
        rows=[prior[a][k] for a in ARMS]
        require(all(len(r)==len(tests) for r in rows),k+" count")
        plans={a:0 for a in ARMS}
        changed=[]
        index=[]
        for i,t in enumerate(tests):
            require(all(r[i]["id"]==t["id"] for r in rows),k+" order")
            if rows[1][i]!=rows[2][i]:
                changed.append(t["id"])
            gold=set(t.get("gold",range(len(t["notes"]))))
            for a,r in zip(ARMS,rows):
                plans[a]+=len(gold&set(r[i]["selected"]["fitted"]))
            index.append(dict(id=t["id"],fitted=[r[i]["selected"]["fitted"] for r in rows]))
        summary[k]=dict(count=len(tests),useful=plans,changes=changed,stages=index)
    out={"regression":{"historical":regressions,"documents":summary}}
    for name,tests in zip(LABELS,FIXTURES):
        out[name]=[]
        for t in tests:
            row={k:t[k] for k in ("id","family","gold","blocked")}
            for arm in ARMS:
                reading=measured[arm][t["id"]].copy()
                require(reading.pop("id")==t["id"],"case identity")
                terms=reading.pop("terms")
                require(row.setdefault("terms",terms)==terms,"topic hints")
                for k in ["initialMS","warmMS"]:
                    reading[k]=round(reading[k],5)
                row[arm]=reading
            out[name].append(row)
    out["summary"]=summarize(out)
    return out

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output",type=Path,help="New output directory")
    parser.add_argument("--repo",type=Path,default=Path.cwd())
    args=parser.parse_args()
    lock=json.loads((HERE/"manifest.json").read_bytes())
    require({k:digest(v) for k,v in inputs().items()}==lock["inputs"],"fixture bytes")
    for name,pin in lock["files"].items():
        require(digest((HERE/name).read_bytes())==pin,name+" digest")
    dest=args.output.resolve()
    dest.mkdir(mode=0o700,parents=True,exist_ok=False)
    repo=args.repo.resolve(strict=True)
    with tempfile.TemporaryDirectory(dir=dest) as tmp:
        work=Path(tmp)
        require(shutil.disk_usage(work).free>=640*1024*1024,"low disk space")
        result=run(work,restore(repo,work,lock),repo)
    (dest/"observations.json").write_text(json.dumps(result,ensure_ascii=False,sort_keys=True)+"\n",encoding="utf-8")
    print(json.dumps(result["summary"],indent=2))
    if (HERE/"observations.json").exists():
        expected=json.loads((HERE/"observations.json").read_bytes())
        require(stable(result)==stable(expected),"non-timing comparison")
        print("All non-timing observations agree with the archive.")

if __name__=="__main__":
    main()
