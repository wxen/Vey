# SPDX-License-Identifier: MIT
"""Score per-record preflight output, independently of any generated answers."""
from statistics import median


def compare(cases,old,new):
    if len(cases)!=len(old) or len(old)!=len(new):
        raise ValueError("Case count")
    by_case=[]
    for case,a,b in zip(cases,old,new):
        if case["id"]!=a["id"] or a["id"]!=b["id"] or a["terms"]!=b["terms"]:
            raise ValueError("Changed source order or original topic hints")
        gold=set(case.get("gold",range(len(case["notes"]))))
        blocked=set(case.get("blocked",[]))
        before,after=set(a["selected"]["fitted"]),set(b["selected"]["fitted"])
        ma,mb=set(a["matched"]),set(b["matched"])
        if a["direct"]!=b["direct"]:
            raise ValueError("Direct passage fitting changed")
        for row in (a,b):
            for path in ("direct","selected"):
                record=row[path]
                if not record["labelsUnique"] or not record["threeDistinctJobs"]:
                    raise ValueError("Evidence packaging changed")
                if not record["bodyExact"] or record["reduced"]:
                    raise ValueError("Fixture shortened")
                if blocked & set(record["fitted"]):
                    raise ValueError("Blocked material")
            if blocked & set(row["matched"]) or row["limited"] or len(row["matched"])>16:
                raise ValueError("Candidate boundary")
        by_case.append(dict(id=case["id"],language=case["language"],gold=len(gold),
            before=len(before&gold),after=len(after&gold),extraBefore=len(before-gold),extraAfter=len(after-gold),
            exactBefore=int(before==gold),exactAfter=int(after==gold),denied=len(blocked),
            missingBefore=sorted(gold-before),missingAfter=sorted(gold-after),
            lost=sorted((gold&before)-after),introducedExtras=sorted((after-before)-gold),
            introducedPoolExtras=sorted((mb-ma)-gold),retainedOrder=b["matched"][:len(a["matched"])]==a["matched"]))
    def group(rows):
        return {k:sum(r[k] for r in rows)
                for k in ("gold","before","after","extraBefore","extraAfter","exactBefore","exactAfter","denied")}
    gates=dict(more=group(by_case)["after"]>group(by_case)["before"],
        noLost=not any(r["lost"] for r in by_case),
        noNewExtras=not any(r["introducedExtras"] or r["introducedPoolExtras"] for r in by_case),
        stableOrder=all(r["retainedOrder"] for r in by_case))
    return {"all":group(by_case),"languages":{lang:group([r for r in by_case if r["language"]==lang])
             for lang in ("en","zh","ja")},"gates":gates,"cases":by_case,
             "warmMedianMS":[median(r["warmMS"] for r in batch) for batch in (old,new)]}
