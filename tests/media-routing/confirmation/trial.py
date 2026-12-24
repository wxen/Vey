#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Prepare paired release inputs or replay only the visible first responses."""
from importlib.util import spec_from_file_location,module_from_spec
from pathlib import Path
import argparse,json,hashlib,os

HERE=Path(__file__).resolve().parent
spec=spec_from_file_location("fixture",HERE.parent/"capture.py")
cap=module_from_spec(spec)
spec.loader.exec_module(cap)
cap.DESIGN=HERE/"cases.json"


def encode(data):
    return json.dumps(data,ensure_ascii=False,sort_keys=True,separators=(",",":")).encode()


def seal(data):
    return hashlib.sha256(encode(data)).hexdigest()


def produce(old,new,observations=()):
    cases=json.loads(cap.DESIGN.read_bytes())["cases"]
    cap.check(len(cases)==11, "case count")
    responses={"L":{},"N":{}}
    for obs in observations:
        for arm in obs["arms"]:
            if obs["status"]==200:
                responses[arm][obs["id"]+"-A"]={"choices":[{"message":obs["message"],"finish_reason":obs["finish"]}]}
    captured={}
    for arm,exe in (("L",old),("N",new)):
        captured[arm]={x["id"]:x for x in cap.run(exe,"A",responses[arm])}
    tasks=[]
    for i,q in enumerate(cases):
        uid=q["id"]
        groups={}
        for arm in (("LN" if i%2==0 else "NL") if i<9 else "N"):
            row=captured[arm][uid]
            body=row["body"]
            cap.check(body["messages"][-1]=={"role":"user","content":q["question"]},"user input")
            cap.check(len(body["messages"])==2 and body["messages"][0]["role"]=="system","context")
            cap.check(body["model"]=="deepseek-flash" and not body["stream"] and
                      body["thinking"]=={"type":"enabled"} and body["reasoning_effort"]=="low" and
                      body["max_tokens"]==1024, "controls")
            cap.check(row["mediaOutputCount"]==0,"no media execution")
            if not observations:cap.check(row["captured"]==1 and row["clean"] and not row["reviews"],"capture")
            d=seal(body)
            groups.setdefault(d,dict(id=uid,arms=[],sha256=d,body=body))["arms"].append(arm)
        tasks.extend(groups.values())
    cap.check(11<=len(tasks)<=20,"upper bound")
    return captured,tasks


if __name__=="__main__":
    os.umask(0o077)
    p=argparse.ArgumentParser(description=__doc__)
    for item in ("original","adopted","output"):
        p.add_argument(item,type=Path)
    p.add_argument("--replay",type=Path)
    parser=p.parse_args()
    obs=[json.loads(r)for r in parser.replay.read_bytes().splitlines()] if parser.replay else []
    capture,tasks=produce(parser.original,parser.adopted,obs)
    with parser.output.open("xb")as f:
        f.write(encode(capture if obs else tasks)+b"\n")
    print("Captured",len(tasks),"distinct inputs and",sum(len(t["arms"])>1 for t in tasks),"shared response(s)")
