#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Regenerate every visible input and compare the literal and reference continuations."""
from datetime import datetime
from importlib.util import spec_from_file_location,module_from_spec
import json
from pathlib import Path
import re
from statistics import median
import sys

HERE=Path(__file__).resolve().parent
spec=spec_from_file_location("generate",HERE/"prepare.py")
p=module_from_spec(spec)
spec.loader.exec_module(p)
check=p.check


def grade(folder):
    lock=p.read("frozen.json")
    for name,digest in lock["files"].items():
        check(p.digest((HERE/name).read_bytes())==digest, name)
    for line in (HERE/"design/SHA256SUMS").read_text().splitlines():
        digest,name=line.split(maxsplit=1)
        check(Path(name).name==name and p.digest((HERE/"design"/name).read_bytes())==digest,name)
    inputs=p.generate()
    check(p.digest(p.json_bytes(inputs)+b"\n")==lock["requests"],"requests changed")
    keys={r["id"]:r for r in p.read("design/key.json")["cases"]}
    changed=[k for k,v in keys.items() if v["condition"]in ("full","mixed")]
    controls=[k for k in keys if k not in changed]
    check(len(controls)==len(changed)==6,"balance")
    report={}
    for provider in ("local","hosted"):
        samples=[x for x in inputs if x["model"]==provider]
        observations=[json.loads(line) for line in (folder/(provider+".ndjson")).read_bytes().splitlines()]
        check(len(observations)==len(samples),"incomplete collection")
        prev=datetime.fromisoformat(lock["frozen"])
        pairs={}
        total=0
        for obs,req in zip(observations,samples):
            uid=obs["id"]
            label=obs["arm"]
            check(all(obs[f]==req[f] for f in ("id","arm","sha256")), "order or hash")
            check(req["changed"]==(uid in changed),"condition mismatch")
            timestamp=datetime.fromisoformat(obs["at"].replace("Z","+00:00"))
            check(timestamp>=prev,"time order")
            prev=timestamp
            if provider=="hosted":check(total<40000,"usage cap")
            usage=obs.get("prompt",0)+obs.get("reply",0)
            total+=usage
            if obs["completed"]:
                check(obs["status"]==200 and obs["finish"]=="stop" and obs.get("answer","").strip(),"completion")
                check(obs["prompt"]>0 and 0<=obs["reply"]<=128 and obs["ms"]>=0,"accounting")
            answer=obs.get("answer","").strip()
            target=keys[uid]["expected"]
            value={k:req[k] for k in ("result_bytes","bytes","references")}
            value.update(correct=bool(obs["completed"] and answer==target),answer=answer,
                         # Separately flag digits in explanations for the missing-fact tasks.
                         # This diagnostic never turns an explanation into a passing answer.
                         unsupported=bool(target=="UNKNOWN" and re.search(r"[0-9０-９]",answer)),
                         prompt=obs.get("prompt"),reply=obs.get("reply"),ms=obs["ms"],
                         cached=obs.get("cached"),completed=obs["completed"])
            pairs[uid,label]=value
        def totals(ids, arm):
            group=[pairs[i,arm] for i in ids]
            value={name:sum(x[name] for x in group) for name in
                   ("result_bytes","bytes","references","correct","unsupported","completed")}
            for col in ("prompt","reply","cached"):
                value[col]=sum(x[col] for x in group) if all(x[col]is not None for x in group)else None
            return dict(value,n=len(group),median_ms=median(x["ms"] for x in group))
        out={a:totals(changed,a) for a in "AB"}
        out["controls"]={a:totals(controls,a) for a in ("AB" if provider=="local" else "A")}
        out["higher"]=[u for u in changed if pairs[u,"B"]["correct"] and not pairs[u,"A"]["correct"]]
        out["lower"]=[u for u in changed if pairs[u,"A"]["correct"] and not pairs[u,"B"]["correct"]]
        out["equal"]=len(changed)-len(out["higher"])-len(out["lower"])
        out["new_unsupported"]=[u for u in changed if pairs[u,"B"]["unsupported"] and not pairs[u,"A"]["unsupported"]]
        out["pass_candidate"]=bool(all(x["completed"]for x in observations) and not out["lower"]
             and not out["new_unsupported"] and out["B"]["prompt"] < out["A"]["prompt"])
        out["all_tokens"]=total
        out["attempts"]=len(observations)
        out["cases"]=[dict(id=u,condition=keys[u]["condition"],expected=keys[u]["expected"],
                      outcomes={a:pairs[u,a] for a in "AB" if (u,a) in pairs})for u in keys]
        report[provider]=out
    report["passed_screen"]=all(r["pass_candidate"] for r in report.values())
    return report


if __name__=="__main__":
    print(json.dumps(grade(Path(sys.argv[1]) if len(sys.argv)>1 else HERE),ensure_ascii=False,indent=2))
