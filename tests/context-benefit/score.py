#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Score synthetic assistant outputs against the independent key after collection."""
import argparse
import hashlib
import itertools
import json
from pathlib import Path
from statistics import median
import unicodedata

HERE = Path(__file__).resolve().parent


def normalize(text):
    val = unicodedata.normalize("NFKC", text).strip().casefold()
    return val[:-1].rstrip() if val.endswith((".", "。", "!", "?")) else val


def require(cond, label):
    if not cond:
        raise ValueError(label)


def data(path):
    return json.loads(path.read_bytes())


def body_hash(body):
    raw = json.dumps(body, sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode()
    return hashlib.sha256(raw).hexdigest()


def score(folder):
    cases = data(HERE / "design/cases.json")["cases"]
    keys = {row["id"]:row for row in data(HERE / "design/key.json")["cases"]}
    rows = [json.loads(line) for line in (folder / "observed.ndjson").read_text().splitlines()]
    schedule = list(itertools.permutations("SRW"))
    order = [(item["id"], arm, slot) for i,item in enumerate(cases)
             for slot,arm in enumerate(schedule[i % 6])]
    require(len(cases)==len(keys)==18 and len(rows)==54, "complete inventory")
    require([(r["id"],r["arm"],r["position"]) for r in rows]==order, "collection order")
    pairs = {(r["id"],r["arm"]): r for r in rows}
    projections = None
    if (folder / "projections.json").exists():
        source = data(folder / "projections.json")
        projections = {(r["id"],r["arm"]):r for r in source}
        require(len(projections)==len(source)==54, "projection count")
    details = []
    for item in cases:
        uid = item["id"]
        key = keys[uid]
        accepted = {normalize(str(x)) for x in [key["expected"], *key["acceptable"]]}
        require("" not in accepted, "empty answer")
        for arm in "SRW":
            row = pairs[uid,arm]
            require(row["ms"]>=0, "negative time")
            if row["completed"]:
                require(row["status"]==200 and row["finish"]=="stop" and row["answer"].strip(),
                        "empty or incomplete answer")
                require(row["reply"]<=128 and row["prompt"]>0, "token accounting")
            values = dict(id=uid, arm=arm, language=item["language"], condition=key["condition"],
                          pass_exact=bool(row["completed"] and normalize(row["answer"]) in accepted))
            if projections is not None:
                captured=projections[uid,arm]
                body=captured["body"]
                require(body_hash(body)==row["sha256"] and row["approval"]==captured["approvals"], "capture")
                require(body["max_completion_tokens"]==128 and body["temperature"]==0, "generation limits")
                texts = [m["content"] for m in body["messages"]]
                values["sent_rows"]=len(texts)
                values["witnesses"]=[i for i in key["witness_rows"]
                                     if any(item["messages"][i]["content"] in text for text in texts)]
                values["all_witnesses"]=(len(values["witnesses"])==len(key["witness_rows"])) if key["witness_rows"] else None
            details.append(values)
    return details,rows


def summary(details,rows):
    index = {(v["id"],v["arm"]):v for v in details}
    counts = {}
    for arm in "SRW":
        group = [v for v in details if v["arm"]==arm]
        observations = [r for r in rows if r["arm"]==arm]
        complete = [r for r in observations if r["completed"]]
        counts[arm] = {
            "n": len(group), "completed": len(complete),
            "correct": sum(v["pass_exact"] for v in group),
            "by_condition": {name: sum(v["pass_exact"] for v in group if v["condition"]==name)
                             for name in ["early","combined","recent","unknown"]},
            "by_language": {name: sum(v["pass_exact"] for v in group if v["language"]==name)
                            for name in ["zh","en","ja"]},
            "prompt_tokens":sum(v.get("prompt",0) for v in observations),
            "response_tokens":sum(v.get("reply",0) for v in observations),
            "median_ms_all_attempts":median(v["ms"] for v in observations),
            "approvals":sum(v["approval"] for v in observations),
        }
    observations = {(v["id"],v["arm"]):v for v in rows}
    ids = sorted({v["id"] for v in details})
    for reference in "SW":
        gain=[uid for uid in ids if index[uid,"R"]["pass_exact"] and not index[uid,reference]["pass_exact"]]
        loss=[uid for uid in ids if index[uid,reference]["pass_exact"] and not index[uid,"R"]["pass_exact"]]
        counts["R-"+reference] = dict(
            higher=gain, lower=loss, equal=len(ids)-len(gain)-len(loss),
            identical_bodies=sum(observations[u,"R"]["sha256"]==observations[u,reference]["sha256"] for u in ids))
    if "witnesses" in details[0]:
        gained_witness = [u for u in counts["R-S"]["higher"]
                          if set(index[u,"R"]["witnesses"])-set(index[u,"S"]["witnesses"])]
        controls = lambda a:sum(counts[a]["by_condition"][k] for k in ("recent","unknown"))
        counts["improvements_with_extra_witness"]=gained_witness
        counts["target_met"]=bool(counts["R"]["correct"]>counts["S"]["correct"] and
                                   controls("R")>=controls("S") and gained_witness)
    return counts


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, nargs="?", default=HERE)
    args = parser.parse_args()
    results,samples = score(args.folder)
    if "witnesses" not in results[0]:
        public=data(args.folder/"details.json")
        require(len(public)==len(results), "public details")
        for current,recorded in zip(results,public):
            require(all(recorded[k]==v for k,v in current.items()),"published mark")
        results=public
    report=summary(results,samples)
    if (args.folder/"summary.json").exists():
        require(report==data(args.folder/"summary.json"), "published totals")
    print(json.dumps(report,indent=2,ensure_ascii=False))
