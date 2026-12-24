#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Verify the paired research attribution record. No credentials or network."""
import csv
import hashlib
import json
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent
CRITERIA = ("F1", "F2", "S1", "S2", "I1", "I2")
FLAGS = ("unsupported", "intermediary", "conflict_omitted")
ARMS = ("control", "variant")


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read(name):
    with (HERE / name).open(encoding="utf-8", newline="") as source:
        return list(csv.DictReader(source, delimiter="\t"))


def check(value, message):
    if not value:
        raise ValueError(message)


def main():
    names = set()
    for line in (HERE / "SHA256SUMS").read_text().splitlines():
        digest, name = line.split("  ")
        check(name == Path(name).name and name not in names, "unexpected entry")
        check(sha(HERE / name) == digest, name)
        names.add(name)
    check(names == {"protocol.md", "old.txt", "new.txt", "start.utc", "ratings.tsv",
                    "requests.tsv", "cases.tsv", "record.json"}, "incomplete manifest")
    record = json.loads((HERE / "record.json").read_text())
    check(sha(HERE / "protocol.md") == record["initialPlanSHA256"], "plan changed")
    check(sha(HERE.parent / "research-schedules/design/SHA256SUMS") == record["originalSHA256"],
          "diagnostic set changed")
    check(record["preflight"] == {"allCases": 10, "requestCount": 50}, "preflight")
    check(record["continuation"]["positionsNotReplayed"] == ["P01", "P02"], "continuation")
    trials = read("cases.tsv")
    calls = read("requests.tsv")
    ratings = read("ratings.tsv")
    check([t["case"] for t in trials] == [f"P{i:02}" for i in range(1, 6)], "attempt order")
    check(len(calls) == 22 and len({c["request_sha256"] for c in calls}) == 22, "request counts")
    check(all(re.fullmatch("[0-9a-f]{64}", c["request_sha256"]) for c in calls), "request digests")
    check(all(int(c["ms"]) >= 0 for c in calls), "timings")
    complete = set()
    outcomes = []
    for index, item in enumerate(trials):
        tag = item["case"]
        group = [c for c in calls if c["case"] == tag]
        order = ARMS if index % 2 == 0 else ARMS[::-1]
        check(item["first"] == order[0], "allocation")
        check([c["slot"] for c in group[:3] if c["role"] == "worker"] == ["1","2","3"], tag)
        check(tuple(c["role"] for c in group[3:]) == order[:len(group)-3], "parent order")
        completed = all(c["outcome"] == "complete" for c in group) and len(group) == 5
        check(int(item["paired"]) == int(completed), "pair disposition")
        if completed:
            check(item["shortened"] in ("0", "1") and len(item["common_payload_sha256"]) == 64,
                  "missing shared input")
            complete.add(tag)
        for row in group:
            if row["outcome"] == "complete":
                cap = 2048 if row["role"] == "worker" else 16384
                check(0 < int(row["output"]) <= cap and 0 <= int(row["cached"]) <= int(row["input"]),
                      "usage")
                check(len(row["answer_sha256"]) == 64, "missing answer digest")
            else:
                check(not any(row[k] for k in ("input", "output", "cached", "answer_sha256")),
                      "unobserved usage")
                outcomes.append((tag, row["role"], row["outcome"]))
    check(complete == {"P01", "P03", "P04"}, "complete cases")
    check(outcomes == [("P02", "worker", "no_status")] * 3 + [("P05", "control", "timeout")],
          "missing responses")
    observed = sum(int(c["input"]) + int(c["output"]) for c in calls if c["outcome"] == "complete")
    check(observed == 71663, "usage subtotal")
    check(len(ratings) == 4 * len(complete), "rating count")
    seen = set()
    for case in sorted(complete):
        for arm in ARMS:
            rows = [r for r in ratings if r["case"] == case and r["arm"] == arm]
            check(len(rows) == 2 and {v["reviewer"] for v in rows} == {"X","Y"}, "reviewers")
            x, y = rows
            check(x["answer"] == y["answer"] and x["answer"] not in seen, "masked ID")
            seen.add(x["answer"])
            check(all(x[key] == y[key] and x[key] in ("0","1") for key in CRITERIA + FLAGS), "agreement")
    print(f"{len(complete)} complete pairs, {len(trials)-len(complete)} stopped cases, "
          f"{10-len(trials)} unattempted. {observed} measured tokens, 4 missing responses.")
    for arm in ARMS:
        group = [r for r in ratings if r["reviewer"] == "X" and r["arm"] == arm]
        points = sum(int(r[k]) for r in group for k in CRITERIA)
        flags = [sum(int(r[k]) for r in group) for k in FLAGS]
        output = sum(int(c["output"]) for c in calls if c["case"] in complete and c["role"] == arm)
        print(arm, points, "of", len(group)*6, dict(zip(FLAGS, flags)), "output tokens", output)
    check(len(complete) < 8 and not complete.intersection({"P07","P08","P09","P10"}), "eligibility")
    print("Insufficient complete and unseen pairs. Keep existing wording.")


if __name__ == "__main__":
    main()
