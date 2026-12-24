#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Lock the exact typed first requests. The answer key is never read here."""
from pathlib import Path
import json,hashlib,sys

HERE=Path(__file__).resolve().parent


def check(ok,msg):
    if not ok:
        raise ValueError(msg)


def encode(value):
    return json.dumps(value,ensure_ascii=False,sort_keys=True,separators=(",",":")).encode()


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def series(source):
    questions=json.loads((HERE/"design/cases.json").read_bytes())["cases"]
    captures=json.loads(source.read_bytes())
    first={(x["id"],x["arm"]):x for x in captures}
    check(len(first)==len(captures)==72 and len(questions)==18,"capture count")
    tasks=[]
    for n,item in enumerate(questions):
        current={}
        uid=item["id"]
        for arm in ("AF" if n%2==0 else "FA"):
            record=first[uid,arm]
            check(record["clean"] and record["captured"]==1 and
                  record["mediaOutputCount"]==0 and record["reviews"]==[], "preflight")
            body=record["body"]
            check(body["messages"][-1]=={"role":"user","content":item["question"]},"question")
            check(len(body["messages"])==2 and body["messages"][0]["role"]=="system","context")
            check(body["model"]=="deepseek-flash" and not body["stream"] and
                  body["thinking"]=={"type":"enabled"} and body["reasoning_effort"]=="low"
                  and body["max_tokens"]==1024,"request settings")
            wire=encode(body)
            check(len(wire)<12000 and not any(token in wire for token in
                  (b"@",b"Bearer ",b"https://",b"http://",b"anchors",b"expected",b"condition")),"scope")
            digest=sha(wire)
            current.setdefault(digest,dict(id=uid,arms=[],sha256=digest,body=body))["arms"].append(arm)
        tasks.extend(current.values())
    check(len(tasks)<=36,"request cap")
    return tasks


if __name__=="__main__":
    todo=series(Path(sys.argv[1]))
    with Path(sys.argv[2]).open("xb")as f:
        f.write(encode(todo)+b"\n")
    print("Unique text requests",len(todo))
