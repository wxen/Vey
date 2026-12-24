#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Audit the published Vey scheduling study using only local, sanitized records."""
import csv
from collections import defaultdict
from datetime import datetime, timedelta
from hashlib import sha256
import io
import json
from pathlib import Path
import re
from statistics import median
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
CASES = tuple(f"P{i:02}" for i in range(1, 7))
TRIALS = ("original", "expanded", "rapid")
ARMS = "ABC"
TESTS = ("F1", "F2", "S1", "S2", "I1", "I2")
REVISION = "ddd79b9bb2ec4721a819e7f8dafef0a902b90009"


def check(ok, label):
    if not ok:
        raise ValueError(label)


def blob(name):
    return (ROOT / name).read_bytes()


def read_json(name):
    def unique(rows):
        check(len(dict(rows)) == len(rows), f"duplicate key in {name}")
        return dict(rows)
    return json.loads(blob(name), object_pairs_hook=unique)


def read_table(name, numbers):
    rows = list(csv.DictReader(io.StringIO(blob(name).decode()), delimiter="\t"))
    for row in rows:
        for field in numbers.split():
            row[field] = int(row[field])
    return rows


def table_bytes(rows):
    out = io.StringIO()
    writer = csv.DictWriter(out, list(rows[0]), delimiter="\t", lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
    return out.getvalue().encode()


def digest(data):
    return sha256(data).hexdigest()


def stamp(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def verify_files():
    for directory in ("", "design/", "harness/"):
        for entry in blob(directory + "SHA256SUMS").decode().splitlines():
            expected, name = entry.split("  ")
            check(not Path(name).is_absolute() and ".." not in Path(name).parts, "unsafe name")
            check(digest(blob(directory + name)) == expected, "file changed: " + directory + name)
    subprocess.run([sys.executable, "-IB", ROOT / "design/verify.py"], check=True, cwd=ROOT)


def verify_protocol(prov):
    check(read_json("harness/sources.json")["revision"] == prov["revision"] == REVISION, "host revision")
    check(prov["designSHA256"] == digest(blob("design/SHA256SUMS"))
          == "5da33123e75e6336af51397088803e7bf668d59cfcf507919c36d3717d858790", "design lock")
    check(prov["harnessSHA256"] == digest(blob("harness/SHA256SUMS"))
          == "4ce103342383ff3ee414ab4a8433a99db39ae2fbf74c7b9fe4f50588893384ac", "host source lock")
    check(prov["scheduleSHA256"] == digest(blob("protocol/schedule.json")), "schedule lock")
    schedule = read_json("protocol/schedule.json")
    order = [(c, a) for c, arms in zip(CASES, ("ABC", "BCA", "CAB", "CBA", "ACB", "BAC")) for a in arms]
    check([(v["id"], v["arm"]) for v in schedule] == order, "schedule")
    for i, row in enumerate(schedule):
        r = i // 3 % 3
        check(row["roles"] == [1, 2, 3][r:] + [1, 2, 3][:r], "role rotation")
    contracts = {}
    for trial in TRIALS:
        lock = prov["trials"][trial]
        protocol = blob(f"protocol/{trial}.md")
        if trial != "original":
            protocol += blob("protocol/original.md")
        check(digest(protocol) == lock["protocolSHA256"], "trial protocol " + trial)
        path = f"protocol/{trial}.json"
        check(digest(blob(path)) == lock["contractsSHA256"], "request index " + trial)
        contracts[trial] = read_json(path)
        check(len(contracts[trial]) == 24, "expected preflight body hashes")
    dry = prov["dryRuns"]
    check(all(dry[t] == dict(completedTurns=18, callsInCompletedTurns=54, peak=1) for t in TRIALS),
          "offline simulation counts")
    check(dry["rapidFirst"] == dict(completedTurns=16, callsInCompletedTurns=49, peak=1,
          stoppedAt="P06-A", issue="overall ceiling"), "first dry-run stopping point")
    return schedule, contracts


def verify_evidence(contracts):
    cases = read_json("design/cases.json")["cases"]
    fixture = read_json("harness/verification.json")
    check(fixture["casesSha256"] == digest(blob("design/cases.json"))
          and fixture["sourcesSha256"] == digest(blob("harness/sources.json")), "input provenance")
    offline = {x["id"]: x for x in fixture["cases"]}
    for case, expected in zip(cases, (5, 3, 4, 3, 2, 5)):
        cid = case["id"]
        audit = offline[cid]
        raw, full = audit["native"], audit["metadata"]
        notes = {n["title"]: n["text"] for n in case["notes"]}
        for run in (raw, full):
            check(not run["limited"] and run["matching"] == run["passages"]
                  and set(run["stored"]) == set(run["directPassages"]) == set(notes), "extraction " + cid)
        check(len(raw["matching"]) == expected and raw["keywords"] == full["keywords"]
              and sorted(full["passages"]) == sorted(notes), "controlled retrieval " + cid)
        block = "\n\n".join(f"[S{i}] {name}\n{notes[name]}" for i, name in enumerate(full["passages"], 1))
        check(digest(block.encode()) == audit["evidenceSha256"], "source block " + cid)
        for role in range(4):
            key = f"{cid}-worker-{role}" if role else f"{cid}-single-0"
            receipts = [contracts[t][key] for t in TRIALS]
            recorded = audit["requests"][f"worker{role}" if role else "single"]
            check(receipts[0] == recorded["bodySha256"] and len(set(receipts)) == (3 if role else 1),
                  "frozen request hashes " + key)
    return offline


def verify_turns(prov, schedule, contracts, offline):
    turns = read_table("turns.tsv", "reused elapsed_ms peak complete visible_chars notes")
    calls = read_table("calls.tsv", "role start_ms end_ms input output cached http accepted")
    groups = defaultdict(list)
    for call in calls:
        groups[call["trial"], call["case"], call["arm"]].append(call)
    planned = [(trial, s["id"], s["arm"]) for trial, count in zip(TRIALS, (1, 8, 18)) for s in schedule[:count]]
    check([(r["trial"], r["case"], r["arm"]) for r in turns] == planned, "attempts and stopping order")
    rotation = {s["id"]: s["roles"] for s in schedule}
    checked = {}
    previous_end = previous_request_end = None
    overlaps = []
    for turn in turns:
        trial, c, arm = k = turn["trial"], turn["case"], turn["arm"]
        reused = trial == "rapid" and c in CASES[:3] and arm == "C"
        check(turn["reused"] == int(reused), "reuse marker")
        if reused:
            original = checked["expanded", c, arm]
            check(not groups.get(k) and turn == dict(original, trial="rapid", reused=1), "reused answer changed")
            checked[k] = turn
            continue
        started = stamp(turn["start_utc"])
        check(started >= stamp(prov["trials"][trial]["preflightUTC"]), "execution before lock")
        if previous_end and started < previous_end:
            overlaps.append((k, previous_end - started))
        previous_end = started + timedelta(milliseconds=turn["elapsed_ms"])
        check(turn["evidence_sha256"] == offline[c]["evidenceSha256"]
              and turn["notes"] == len(offline[c]["metadata"]["passages"]), "evidence mismatch")
        rows = groups[k]
        complete = k not in {("original", "P01", "A"), ("expanded", "P02", "B"), ("expanded", "P03", "A")}
        expected = [] if arm == "C" else rotation[c]
        if k == ("expanded", "P02", "B"):
            expected = expected[:1]
        check([r["role"] for r in rows] == expected + ([0] if complete else []), "missing or extra call")
        check(turn["complete"] == int(complete) and (turn["visible_chars"] > 0) == complete, "visible response")
        updates = []
        last_end = 0
        for r in rows:
            role = r["role"]
            stage = "worker" if role else ("single" if arm == "C" else "synthesis")
            check(r["stage"] == stage and r["http"] == 200, "stage or transport")
            if stage != "synthesis":
                check(r["body_sha256"] == contracts[trial][f"{c}-{stage}-{role}"], "request contract")
            else:
                check(re.fullmatch("[0-9a-f]{64}", r["body_sha256"]), "synthesis hash")
            cap = (8192 if trial == "expanded" else 2048) if role else 16384
            check(0 <= r["cached"] <= r["input"] and 0 < r["output"] <= cap, "token accounting")
            finish = "unknown" if trial == "original" else ("length" if not complete and role == 2 else "stop")
            check(r["finish"] == finish and r["accepted"] == int(finish == "stop")
                  and (r["accepted"] or r["output"] == cap), "finish signal")
            check(0 <= r["start_ms"] < r["end_ms"] <= turn["elapsed_ms"], "time bounds")
            if arm != "A" or not role:
                check(r["start_ms"] >= last_end, "serial or synthesis overlap")
            last_end = max(last_end, r["end_ms"])
            updates.extend([(r["start_ms"], 1), (r["end_ms"], -1)])
        request_start = started + timedelta(milliseconds=min(r["start_ms"] for r in rows))
        if previous_request_end:
            check(request_start >= previous_request_end, "provider traffic overlaps across turns")
        if k == ("rapid", "P05", "A"):
            check(request_start - previous_request_end == timedelta(milliseconds=54), "P04-A to P05-A gap")
        previous_request_end = started + timedelta(milliseconds=last_end)
        active = peak = 0
        for _, change in sorted(updates):
            active += change
            peak = max(peak, active)
        check(turn["peak"] == peak == (3 if arm == "A" else 1), "peak in-flight count")
        allowed = {"0", "1"} if arm != "C" else {"0"}
        check(turn["shortened"] in (allowed if complete else {"-"}), "shortening flag")
        checked[k] = turn
    check(overlaps == [(("rapid", "P05", "A"), timedelta(milliseconds=2))], "turn clock discrepancy")
    check(previous_end < stamp(prov["judging"]["lockUTC"]), "grading timeline")
    check(len(groups) == 24 and len(calls) == 73, "unique attempts and calls")
    for trial, expected, cap in [
        ("original", (3, 1461, 6144, 0), None),
        ("expanded", (19, 19041, 92693, 2304), (54, 230000)),
        ("rapid", (51, 66743, 114818, 8832), (51, 225000)),
    ]:
        rows = [r for r in calls if r["trial"] == trial]
        actual = (len(rows), *(sum(r[k] for r in rows) for k in ("input", "output", "cached")))
        check(actual == expected, "physical traffic " + trial)
        if cap:
            check(actual[0] <= cap[0] and actual[1] + actual[2] <= cap[1], "trial caps")
    clipped = {(r["trial"], r["case"] + r["arm"]) for r in turns if r["shortened"] == "1"}
    check(clipped == {("expanded", "P02A")} | {("rapid", k) for k in
          ("P02A", "P02B", "P03B", "P04A", "P06A", "P06B")}, "report shortening")
    return checked, groups


def grade(prov):
    rows = read_table("ratings.tsv", "X_order Y_order X_flag Y_flag")
    check(len(rows) == len(set(r["blind_id"] for r in rows)) == 18, "anonymous labels")
    check([(r["case"], r["arm"]) for r in rows] == [(c, a) for c in CASES for a in ARMS], "ratings grid")
    tie = prov["judging"]["tie"]
    check(tie == {"case": "P04", "label": "3658d36148", "anchor": "S2", "point": 1}, "tie ruling")
    for judge in "XY":
        check(sorted(prov["judging"]["caseOrder"][judge]) == list(CASES), "case order")
        for c in CASES:
            check(sorted(r[judge + "_order"] for r in rows if r["case"] == c) == [1, 2, 3], "answer order")
    results = {}
    disagreements = []
    for r in rows:
        c, a = r["case"], r["arm"]
        check(r["language"] == ("en", "ja", "zh")[CASES.index(c) % 3], "language")
        x, y = r["X_marks"], r["Y_marks"]
        check(all(re.fullmatch("[01]{6}", bits) for bits in (x, y)), "binary marks")
        points = list(map(int, x))
        for i, criterion in enumerate(TESTS):
            if x[i] != y[i]:
                disagreements.append((c, a, criterion, r["blind_id"], x[i], y[i]))
                points[i] = tie["point"]
        flag = r["X_flag"]
        check(flag == r["Y_flag"] == int(r["flag_subject"] != "-"), "raw flags")
        check(not flag or (a != "C" and r["flag_subject"] ==
              ("source-scope" if (c, a) == ("P05", "B") else "report-attribution")), "flag subject")
        results[c, a] = dict(X=x.count("1"), Y=y.count("1"), points=sum(points), full=int(sum(points) == 6),
                             fidelity=sum(points[:2]), synthesis=sum(points[2:4]), initiative=sum(points[4:]),
                             flags=flag, report_flags=int(r["flag_subject"] == "report-attribution"))
    check(disagreements == [("P04", "C", "S2", tie["label"], "0", "1")], "grade differences")
    return results


def derive(turns, groups, grades):
    data = {}
    for c in CASES:
        for a in ARMS:
            t = turns["rapid", c, a]
            rows = groups["expanded" if t["reused"] else "rapid", c, a]
            workers = [r for r in rows if r["role"]]
            span = max(r["end_ms"] for r in workers) - min(r["start_ms"] for r in workers) if workers else 0
            data[c, a] = dict(**grades[c, a], ms=t["elapsed_ms"], worker_ms=span, calls=len(rows),
                              input=sum(r["input"] for r in rows), output=sum(r["output"] for r in rows),
                              cached=sum(r["cached"] for r in rows), final_input=rows[-1]["input"],
                              final_output=rows[-1]["output"], visible_chars=t["visible_chars"],
                              shortened=int(t["shortened"]))
    paired = []
    for c in CASES:
        for left, right in ("AB", "AC", "BC"):
            x, y = data[c, left], data[c, right]
            row = dict(case=c, baseline="reused" if c in CASES[:3] else "new", pair=left+"-"+right)
            for key in ("points", "ms", "final_input", "input", "output", "visible_chars"):
                if key in ("points", "ms", "final_input"):
                    row[key+"_left"], row[key+"_right"] = x[key], y[key]
                row[key+"_delta"] = x[key] - y[key]
            paired.append(row)
    summary = []
    for cohort, ids in (("all", CASES), ("reused", CASES[:3]), ("new", CASES[3:])):
        for a in ARMS:
            group = [data[c, a] for c in ids]
            row = dict(cohort=cohort, arm=a, cases=len(group))
            for key in ("ms", "worker_ms", "visible_chars"):
                row["median_"+key] = median(x[key] for x in group)
            row.update({key: sum(x[key] for x in group) for key in group[0]})
            summary.append(row)
    return paired, summary


def gates(paired, summary):
    a, b, c = summary[:3]
    keys = ("X", "Y", "points", "full", "flags", "report_flags", "median_ms", "input", "output", "final_input")
    check([tuple(s[k] for k in keys) for s in (a, b, c)] == [
        (35, 35, 35, 5, 4, 4, 24766, 32242, 45598, 23569),
        (34, 34, 34, 5, 5, 4, 43650.5, 32973, 49104, 24300),
        (34, 35, 35, 5, 0, 0, 22084.5, 3059, 36494, 3059)], "primary totals")
    ab = [p for p in paired if p["pair"] == "A-B"]
    check(sum(p["ms_delta"] < 0 for p in ab) >= 5 and a["median_ms"] <= .85*b["median_ms"], "speed rule")
    check(median(p["ms_delta"] for p in ab) == -17449, "paired median")
    for arm in (a, b):
        pairs = [p for p in paired if p["pair"] == arm["arm"]+"-C"]
        wins = sum(p["points_delta"] > 0 for p in pairs)
        losses = sum(p["points_delta"] < 0 for p in pairs)
        check((wins, losses) == (1, 1) and all(p["final_input_delta"] > 0 for p in pairs), "paired outcomes")
        eligible = (arm["X"] > c["X"] and arm["Y"] > c["Y"] and arm["flags"] == 0
                    and wins > losses and arm["median_ms"] <= c["median_ms"])
        check(not eligible, "automatic use rule")
    check(sum(s["calls"] for s in summary[:3]) == 54 and
          sum(s["input"]+s["output"] for s in summary[:3]) == 199470, "matched usage")


def main():
    check(sys.version_info >= (3, 10), "Python 3.10+ required")
    verify_files()
    prov = read_json("provenance.json")
    schedule, contracts = verify_protocol(prov)
    offline = verify_evidence(contracts)
    turns, groups = verify_turns(prov, schedule, contracts, offline)
    paired, summary = derive(turns, groups, grade(prov))
    gates(paired, summary)
    check(table_bytes(paired) == blob("paired.tsv"), "paired table")
    check(table_bytes(summary) == blob("summary.tsv"), "summary table")
    print("PASS   73 unique calls across three trials, 54 matched observations including three reused calls")
    print("PASS   107/108 exact mark agreements, 18/18 flag agreements, one masked tie decision")
    print("PASS   A/B/C points 35/34/35, parallel speed rule met, automatic-use and shorter-context rules unmet")


if __name__ == "__main__":
    main()
