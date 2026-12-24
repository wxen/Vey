# SPDX-License-Identifier: MIT
"""Rescore local observations using only standard Python and the published fixture generators."""
import hashlib
import json
from pathlib import Path
from statistics import median
import sys
sys.dont_write_bytecode=True
import cases
import holdout

HERE=Path(__file__).resolve().parent
ARMS=("baseline","candidate","guarded")
LABELS=("development","holdout","cost")
FIXTURES=(cases.fixtures(),holdout.cases(),list(cases.loads()))

def digest(data):
    return hashlib.sha256(data).hexdigest()

def inputs():
    return {name: (json.dumps(dict(cases=rows),ensure_ascii=False,indent=2)+"\n").encode()
            for name,rows in (("design",FIXTURES[0]+FIXTURES[2]),("holdout",FIXTURES[1]))}

def require(value,name):
    if not value:
        raise ValueError(name)

def stage_stats(group,arm,key):
    good=missing=extra=blocked=exact=added=lost=0
    for r in group:
        gold=set(r["gold"])
        deny=set(r["blocked"])
        ids=set(r[arm][key])
        orig=set(r["baseline"][key])
        good+=len(ids&gold)
        missing+=len(gold-ids)
        extra+=len(ids-gold)
        added+=len(ids-orig-gold)
        lost+=len((gold&orig)-ids)
        blocked+=len(ids&deny)
        exact+=int(ids==gold)
    return dict(useful=good,missing=missing,extra=extra,addedExtra=added,lost=lost,blocked=blocked,exact=exact)

def metrics(rs):
    return {arm:dict(matched=stage_stats(rs,arm,"matched"),fitted=stage_stats(rs,arm,"fitted"),
                     supplements=sum(len(r[arm]["reads"])>1 for r in rs),
                     medianColdMS=round(median(r[arm]["initialMS"] for r in rs),4),
                     medianWarmMS=round(median(r[arm]["warmMS"] for r in rs),4)) for arm in ARMS}

def summarize(data):
    summary={}
    for label,tests in zip(LABELS,FIXTURES):
        rows=data[label]
        require(len(rows)==len(tests),label+" count")
        for t,r in zip(tests,rows):
            message=t["id"]
            require(all(r[k]==t[k] for k in ("id","family","gold","blocked")),message+" identity")
            total=t.get("count",len(t["notes"]))
            original=r["baseline"]["matched"]
            for arm in ARMS:
                s=r[arm]
                items=s["matched"]
                fit=s["fitted"]
                require(len(items)<=16 and len(fit)<=8 and set(fit)<=set(items),message+" bounds")
                require(len(items)==len(set(items)) and len(fit)==len(set(fit)),message+" unique IDs")
                require(all(0<=i<total and i not in t["blocked"] for i in items),message+" blocked IDs")
                require(items[:len(original)]==original,message+" first-pass order")
                require(1<=len(s["reads"])<=2 and s["reads"][0]==r["baseline"]["reads"][0],message+" ordinary search")
                for i,(n,b,h) in enumerate(s["reads"]):
                    require(0<=n<=8192 and 0<=b<=1536*1024 and h==len(r["terms"])+i<=13,message+" scan")
                require(0<s["initialMS"] and 0<s["warmMS"],message+" timings")
                if arm=="guarded" and len(items)>len(original):
                    require(len(items)<=8 and not s["limited"],message+" expansion bound")
                if label!="cost":
                    require(not s["limited"],message+" unexpected cap")
        if label!="cost":
            summary[label]=metrics(rows)
        else:
            for r in rows:
                if r["id"] in {"en-memory","en-saturated-8193","en-many-hits-512","en-many-hits-4096"}:
                    require(all(len(r[a]["reads"])==1 for a in ARMS),r["id"]+" redundant scan")
    return summary

def stable(data):
    if isinstance(data,dict):
        return {k:stable(v) for k,v in data.items() if not k.endswith("MS")}
    if isinstance(data,list):
        return [stable(v) for v in data]
    return data

def check_archive(root=HERE):
    lock=json.loads((root/"manifest.json").read_bytes())
    for name,pin in lock["files"].items():
        require(digest((root/name).read_bytes())==pin,name+" digest")
    require({key:digest(value) for key,value in inputs().items()}==lock["inputs"],"frozen fixture bytes")
    result=json.loads((root/"observations.json").read_bytes())
    require(summarize(result)==result["summary"],"score totals")
    reg=result["regression"]
    require(sum(g["count"] for g in reg["historical"].values())==402,"historical count")
    require(all(not any(g["changes"].values()) for g in reg["historical"].values()),"historical changes")
    require(sum(g["count"] for g in reg["documents"].values())==42,"document count")
    require(all(not g["changes"] for g in reg["documents"].values()),"document changes")
    for label,m in result["summary"].items():
        for arm in ARMS:
            print(label,arm,m[arm]["fitted"])
    for label in ("development","holdout"):
        for arm in ARMS:
            f=result["summary"][label][arm]["fitted"]
            require(not f["lost"] and not f["blocked"],label+" ordinary support")
    rows=json.loads((root/"han-results.json").read_bytes())
    require(len({r["id"] for r in rows})==len(rows),"Han inventory")
    for pair,support,expected in [(False,True,(75,75,75,75)),(False,False,(16,13,14,12)),
                                  (True,True,(15,15,15,15)),(True,False,(15,7,13,7))]:
        group=[r for r in rows if r["id"].startswith("pairs/")==pair and r["useful"]==support]
        actual=(len(group),sum(r["words"] for r in group),sum(r["unicode"] for r in group),
                sum(r["words"] and r["unicode"] for r in group))
        require(actual==expected,"Han boundaries")
    print("Verified the Han diagnostic, 42 document and 402 historical summaries.")
    return result

if __name__=="__main__":
    check_archive()
