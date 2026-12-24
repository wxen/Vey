# SPDX-License-Identifier: MIT
"""Score factual coverage and contamination independently of the retrieval implementation."""
import argparse
import json
import statistics
import math
from pathlib import Path


def grade(data, fixtures):
    cases = {x["id"]:x for x in fixtures}
    expected = {(i,b) for i in cases for b in (4096,24576)}
    assert len(data["rows"]) == len(expected)
    result = []
    for row in data["rows"]:
        case = cases[row["id"]]
        expected.remove((row["id"], row["budget"]))
        assert row["tokens"] <= row["budget"] and row["source"] == case["source"]
        by = {x["id"]:x["grade"] for x in case["records"]}
        hit = set(row["visible"])
        initial = set(row["first"])
        gold = {i for i,g in by.items() if g=="wanted"}
        assert hit <= by.keys() and initial <= by.keys()
        r = {key:case[key] for key in ("id","language","family","source")}
        r.update(budget=row["budget"], ms=row["ms"], tokens=row["tokens"],
                 returned=len(hit), gold=len(gold), tp=len(hit & gold), fp=len(hit-gold),
                 fn=len(gold-hit), stale=sum(by[i]=="stale" for i in hit),
                 denied=sum(by[i]=="denied" for i in hit),exact=int(hit==gold),
                 empty=int(not gold),correct_empty=int(not gold and not hit),
                 initial_recall=len(gold&initial),initial_denied=sum(by[i]=="denied" for i in initial))
        for field in ("initial_ms","omitted","limited","clamped","read_bytes","extended","scanned"):
            if field in row:
                r[field] = row[field]
        result.append(r)
    assert not expected
    return result


def summary(rows):
    x = {key:sum(r[key] for r in rows) for key in
         ("tp","fp","fn","returned","gold","initial_recall","exact","denied","stale","empty","correct_empty","initial_denied")}
    latencies=sorted(r["ms"] for r in rows)
    p=x["tp"]/x["returned"] if x["returned"] else None
    r=x["tp"]/x["gold"] if x["gold"] else None
    cold=sorted(row["initial_ms"] for row in rows if "initial_ms" in row)
    if cold:
        x.update(initial_median_ms=round(statistics.median(cold),3),
                 initial_p95_ms=round(cold[math.ceil(0.95*len(cold))-1],3))
    for field in ("limited","clamped","extended","omitted","read_bytes"):
        observed=[int(row[field]) for row in rows if field in row]
        if observed:
            x[field+"_sum"]=sum(observed)
            x[field+"_max"]=max(observed)
    return {**x, "n":len(rows), "precision":p,"recall":r,"median_ms":round(statistics.median(latencies),3),
            "p95_ms":round(latencies[math.ceil(0.95*len(rows))-1],3)}


def evaluate(data, fixtures):
    rows = grade(data,fixtures)
    report = {"all":summary(rows),"peak_rss_bytes":data["peak_rss_bytes"]}
    for key in ["source","language","budget","family"]:
        report[key] = {str(choice):summary([r for r in rows if r[key]==choice]) for choice in sorted({r[key] for r in rows})}
    report["misses"] = [r for r in rows if r["exact"]==0]
    return report


def compare(baseline, candidate, fixtures):
    l = evaluate(baseline,fixtures)
    r = evaluate(candidate,fixtures)
    def ids(report):
        return {x["id"]+"@"+str(x["budget"]) for x in report["misses"]}
    old,new = l["all"],r["all"]
    revivals = sorted(ids(l)-ids(r))
    regressions = sorted(ids(r)-ids(l))
    gates = {
        "exact_regression":not regressions,
        "isolation":new["denied"]==0 and new["initial_denied"]==0,
        "precision":new["precision"]>old["precision"],
        "recall":new["recall"]>=old["recall"],
        "strata":all(r[key][item]["tp"]>=l[key][item]["tp"] for key in ("source","language") for item in l[key]),
        "median":new["median_ms"] <= 1.5*old["median_ms"]+2,
        "p95":new["p95_ms"] <= 1.5*old["p95_ms"]+5,
        "memory":r["peak_rss_bytes"]<=l["peak_rss_bytes"]+20*1024*1024,
    }
    return dict(baseline=l,candidate=r,gates=gates,regressions=regressions,recoveries=revivals)


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("fixtures",type=Path)
    p.add_argument("baseline",type=Path)
    p.add_argument("candidate",type=Path,nargs="?")
    args=p.parse_args()
    read=lambda path: json.loads(path.read_text(encoding="utf-8"))
    if args.candidate:
        report=compare(read(args.baseline),read(args.candidate),read(args.fixtures))
    else:
        report=evaluate(read(args.baseline),read(args.fixtures))
    print(json.dumps(report,ensure_ascii=False,indent=2,sort_keys=True))
