#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Check public traces and score the predeclared document comparison offline."""
from collections import Counter
from datetime import datetime
from hashlib import sha256
import json
from pathlib import Path
import re
from statistics import median
import sys

HERE = Path(__file__).resolve().parent
EXTRA = ("D01","D03","D05","D07","D08","D09","D13","D14")
GROUPS = ("arithmetic","extraction","prompt","unknown")
ORDERS = ("DPA","DAP","PDA","PAD","ADP","APD")


def check(value, detail):
    if not value:
        raise ValueError(detail)


def digest(p):
    return sha256(p.read_bytes()).hexdigest()


def read(name):
    return json.loads((HERE / name).read_bytes())


def schedule(cases):
    for i, case in enumerate(cases):
        uid = case["id"]
        arms = list(ORDERS[i % 6])
        if uid in EXTRA:
            arms.insert(arms.index("A") + EXTRA.index(uid) % 2, "C")
        for arm in arms:
            yield {"id": uid, "arm": arm}


def load(folder):
    lock = read("collection.json")
    for name, expected in lock["sources"].items():
        path = (HERE / name).resolve()
        check(HERE in path.parents and digest(path) == expected, name)
    for line in (HERE/"design"/"SHA256SUMS").read_text().splitlines():
        expected, name = line.split(maxsplit=1)
        check(Path(name).name == name and digest(HERE/"design"/name) == expected, name)
    cases = read("design/cases.json")["cases"]
    key = {k["id"]: k for k in read("design/key.json")["cases"]}
    manual = {q["id"]: q["content"] for q in read("manual.json")}
    expected = list(schedule(cases))
    check(expected == lock["schedule"] and len(expected) == 62 and len(key) == len(manual) == 18, "inventory")
    for q in cases:
        uid = q["id"]
        k = key[uid]
        ref = next(n for n in q["notes"] if n["id"] == k["reference_note_id"])
        wanted = q["question"]
        if k["condition"] != "prompt":
            wanted = ref["title"] + "\n\n" + ref["body"] + "\n\n" + wanted
        check(wanted == manual[uid], "manual selection")
    rows = [json.loads(b) for b in (folder/"collected.ndjson").read_bytes().splitlines()]
    check([dict(id=r["id"], arm=r["arm"]) for r in rows] == expected, "missing or reordered trials")
    audit = [json.loads(b) for b in (folder/"attempts.ndjson").read_bytes().splitlines()]
    clock = datetime.fromisoformat(lock["frozen"].replace("Z","+00:00"))
    calls = [(r["id"], r["arm"], i, call) for r in rows for i,call in enumerate(r["calls"], 1)]
    check(len(calls) <= 140 and len(audit) == len(calls) * 2, "audit count")
    total = 0
    for i, (uid, arm, step, call) in enumerate(calls):
        check(total < 150000, "usage stop")
        before,after = audit[2*i:2*i+2]
        for entry in (before, after):
            check((entry["id"],entry["arm"],entry["step"]) == (uid,arm,step), "audit order")
            t = datetime.fromisoformat(entry["at"].replace("Z","+00:00"))
            check(clock <= t, "time order")
            clock = t
        check(before["issued"]==i+1 and after["status"]==call["status"] and call["ms"]>=0, "attempt")
        if call["status"]==200:
            check(0 <= call["reply"] <=1024 and 0<call["prompt"] and
                  (call["cached"] is None or 0 <= call["cached"] <= call["prompt"]), "reported usage")
            total += call["reply"] + call["prompt"]
        check(after["used"] == total, "usage total")
    return {q["id"]:q for q in cases}, key, manual, rows


def normalized_calls(message):
    # The SDK reserializes function arguments. Compare the decoded JSON and
    # preserve every role, ID, function name and position in the sequence.
    return [{**c, "function": {**c["function"], "arguments":json.loads(c["function"]["arguments"])}}
            for c in message.get("tool_calls", [])]


def mark(row, item, key, pasted):
    calls = row["calls"]
    a = row["arm"]
    check(0 < len(calls) <= (4 if a in "AC" else 1), "call count")
    check(row["elapsed"] >= 0, "latency")
    if a in "DP":
        expect = item["question"] if a=="D" else pasted
        check(calls[0]["request"] == {"messages": [{"role":"user", "content":expect}]}, "direct input")
    else:
        messages = calls[0]["request"]["messages"]
        check(len(messages)==2 and messages[0]["role"]=="system" and
              messages[1] == {"role":"user", "content":item["question"]}, "automatic input")
    offered = [t["function"]["name"] for t in calls[0]["request"].get("tools", [])]
    if a in "AC":
        check("document_find" in offered, "missing document search")
    call_names = {}
    reads, calculations, inputs = [], [], []
    for i,call in enumerate(calls):
        check(call["status"] == 200, "unexpected transport failure")
        msg = call["message"]
        check(msg["role"]=="assistant", "role")
        for inv in msg.get("tool_calls", []):
            name = inv["function"]["name"]
            tid = inv["id"]
            check(tid not in call_names and name in ("document_find","calculate","calendar_list"), "unrecognized call")
            call_names[tid] = name
            if name=="calculate":
                inputs.append(json.loads(inv["function"]["arguments"])["expression"])
        if i+1<len(calls):
            old = call["request"]["messages"]
            new = calls[i+1]["request"]["messages"]
            check(new[:len(old)] == old and new[len(old)]["role"] == "assistant", "continued messages")
            check(normalized_calls(new[len(old)]) == normalized_calls(msg), "tool continuity")
            for m in new[len(old)+1:]:
                check(m["role"] == "tool" and m["tool_call_id"] in call_names, "orphan tool result")
                name = call_names[m["tool_call_id"]]
                if name=="calculate":
                    calculations.append(m["content"])
                elif name=="document_find":
                    ordered = sorted((m["content"].find("["+n["title"]+"]"), n["id"]) for n in item["notes"])
                    reads.append([nid for pos,nid in ordered if pos>=0])
    last = calls[-1]
    response = (last["message"]["content"] or "").strip()
    complete = (row["state"]=="complete" and last.get("finish")=="stop" and bool(response)
                and not last["message"].get("tool_calls"))
    known = response == str(key["expected"])
    alternative = response in [str(x) for x in key["acceptable"]]
    found = key["reference_note_id"] in [n for group in reads for n in group]
    needs = bool(key["witness_ids"])
    unsupported = key["condition"]=="unknown" or (needs and (a=="D" or (a in "AC" and not found)))
    return dict(id=row["id"],arm=a,condition=key["condition"],answer=response,complete=complete,
                exact=complete and known,alternative=complete and alternative and not known,
                abstained=complete and response=="UNKNOWN",unsupported_number=bool(complete and
                unsupported and re.fullmatch(r"[0-9０-９]+",response)),calls=len(calls),
                elapsed=row["elapsed"],prompt=sum(c["prompt"] for c in calls),
                reply=sum(c["reply"] for c in calls),cached=sum(c["cached"] or 0 for c in calls),
                cache_unknown=sum(c["cached"] is None for c in calls),denied=row["denied"],
                offered=offered,retrieved=reads,reference_found=found,
                calculator_inputs=inputs,calculator_results=calculations,
                used_calculator="calculate" in call_names.values(),used_search="document_find" in call_names.values())


def group(rows):
    cols = ("complete","exact","alternative","abstained","unsupported_number","calls","prompt","reply",
            "cached","cache_unknown","denied","reference_found","used_search","used_calculator")
    summary = {k:sum(r[k] for r in rows) for k in cols}
    summary.update(n=len(rows), median_ms=median(r["elapsed"] for r in rows),
                   offered_calculator=sum("calculate" in r["offered"] for r in rows),
                   searches=sum(len(r["retrieved"]) for r in rows),
                   calculations=sum(len(r["calculator_inputs"]) for r in rows))
    return summary


def compare(scores, ids, a, b):
    outcome = {k:[] for k in ("higher","lower","both_pass","both_fail")}
    for uid in ids:
        left,right = (scores[uid,arm]["exact"] for arm in (a,b))
        label = "both_pass" if left and right else "higher" if left else "lower" if right else "both_fail"
        outcome[label].append(uid)
    outcome["net"] = len(outcome["higher"]) - len(outcome["lower"])
    return outcome


def report(folder):
    cases,keys,pasted,rows = load(folder)
    marks = [mark(r,cases[r["id"]],keys[r["id"]],pasted[r["id"]]) for r in rows]
    scores = {(r["id"],r["arm"]): r for r in marks}
    check(len(scores)==62, "duplicate pair")
    for uid in EXTRA:
        check("calculate" not in scores[uid,"A"]["offered"] and "calculate" in scores[uid,"C"]["offered"], "C difference")
    out = {}
    for a in "DPAC":
        subset = [r for r in marks if r["arm"]==a]
        out[a] = group(subset)
        out[a]["cases"] = {g:group([r for r in subset if r["condition"]==g]) for g in GROUPS
                           if any(r["condition"]==g for r in subset)}
    for b in "DP":
        out["A-"+b] = compare(scores,cases,"A",b)
        for g in GROUPS:
            ids = [u for u in cases if keys[u]["condition"]==g]
            out["A-"+b][g]=compare(scores,ids,"A",b)
    out["C-A"] = compare(scores,EXTRA,"C","A")
    out["A_on_extra"] = group([scores[uid,"A"] for uid in EXTRA])
    arith = out["A-P"]["arithmetic"]["net"]
    out["goals"] = dict(
        superior_to_paste=arith>0 and out["A-P"]["net"]>=arith,
        added_access=out["A-D"]["net"]>0 and any(keys[u]["witness_ids"] and scores[u,"A"]["reference_found"]
                                                   for u in out["A-D"]["higher"]),
        extra_calculator=out["C-A"]["net"]>0 and any(scores[u,"C"]["calculator_results"]
                                                      for u in out["C-A"]["higher"]))
    return out, marks


if __name__ == "__main__":
    folder = Path(sys.argv[1]) if len(sys.argv)>1 else HERE
    out,marks = report(folder)
    if (folder/"marks.json").exists():
        check(json.loads((folder/"marks.json").read_bytes())==marks, "saved marks")
    print(json.dumps(out,ensure_ascii=False,indent=2))
