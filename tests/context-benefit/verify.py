#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Recompute both history experiments offline. This file never contacts a service."""
from datetime import datetime
from hashlib import sha256
from importlib.util import module_from_spec, spec_from_file_location
from itertools import permutations
from pathlib import Path
from statistics import median
import json

HERE = Path(__file__).resolve().parent
spec = spec_from_file_location("original_score", HERE / "score.py")
grading = module_from_spec(spec)
spec.loader.exec_module(grading)
data, require, normalize = grading.data, grading.require, grading.normalize


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def check_sources():
    for manifest, root in [("driver.sha256", HERE.parents[1]), ("design/SHA256SUMS", HERE / "design")]:
        for line in (HERE / manifest).read_text().splitlines():
            expected, filename = line.split(maxsplit=1)
            path = (root / filename).resolve(strict=True)
            require(HERE in path.parents and digest(path) == expected, filename)
    receipt = data(HERE / "complete.json")
    for key, name in dict(manifest="design/SHA256SUMS", plan="plan.md", driver="collect.py",
                          observations="observed.ndjson", projections="projections.json").items():
        require(receipt[key] == digest(HERE / name), name)
    def date(text):
        return datetime.fromisoformat(text.strip().replace("Z", "+00:00"))
    require(date((HERE/"locked.utc").read_text()) < date(receipt["started"]) < date(receipt["ended"])
            < date((HERE/"replication.utc").read_text()), "study sequence")
    lock = data(HERE / "replication-lock.json")
    require(lock["plan"] == digest(HERE / "replication.md") and
            lock["stamp"] == digest(HERE / "replication.utc"), "follow-up plan")
    return lock["schedule"]


def hosted_request(messages):
    # The field order below reproduces the recorded JavaScript wire body.
    body = dict(model="deepseek-flash", stream=False, temperature=0, thinking={"type": "disabled"},
                max_tokens=128, messages=messages)
    return json.dumps(body, ensure_ascii=False, separators=(",", ":")).encode()


def verify():
    schedule = check_sources()
    details, observations = grading.score(HERE)
    local = grading.summary(details, observations)
    require(local == data(HERE / "summary.json") and details == data(HERE / "details.json"), "local outcome")
    local_rows = {(r["id"], r["arm"]): r for r in observations}
    local_marks = {(r["id"], r["arm"]): r for r in details}
    cases = data(HERE / "design/cases.json")["cases"]
    keys = {x["id"]: x for x in data(HERE / "design/key.json")["cases"]}
    inputs = {(x["id"], x["arm"]): x for x in data(HERE / "projections.json")}
    rows = [json.loads(line) for line in (HERE / "hosted.ndjson").read_bytes().splitlines()]
    require(len(rows) == len(schedule) == 54, "complete hosted schedule")
    require(len({(r["id"], r["arm"]) for r in rows}) == 54, "duplicate attempt")
    orders = list(permutations("SRD"))
    marks, answers, checks = {}, {}, {}
    previous = (HERE / "replication.utc").read_text().strip().replace("Z", ".000Z")
    for i, case in enumerate(cases):
        uid = case["id"]
        key = keys[uid]
        accepted = {normalize(str(k)) for k in [key["expected"], *key["acceptable"]]}
        bodies = {a: inputs[uid, a]["body"] for a in "SRW"}
        require(bodies["R"] == bodies["W"], "different manual request")
        require(all(inputs[uid, a]["approvals"] == int(a == "R") for a in "SRW"), "approval")
        require(all(len(json.dumps(bodies[a], ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode())
                    == local_rows[uid, a]["request_bytes"] for a in "SRW"), "request bytes")
        messages = {a: bodies[a]["messages"] for a in "SR"}
        messages["D"] = case["messages"]
        require(messages["R"][1:] == messages["D"] and messages["R"][0]["role"] == "system"
                and messages["S"][0]["role"] == "system", "direct transcript")
        require(messages["S"][-1] == messages["D"][-1], "question changed")
        for j, arm in enumerate(orders[i % 6]):
            pos = 3 * i + j
            row = rows[pos]
            signature = sha256(hosted_request(messages[arm])).hexdigest()
            require(schedule[pos] == {"id": uid, "arm": arm, "hash": signature}, "unexpected schedule")
            require((row["id"], row["arm"], row["sha256"]) == (uid, arm, signature), "request digest")
            require(row["at"] > previous, "out of order")
            previous = row["at"]
            require(row["status"] == 200 and row["completed"] and row["finish"] == "stop"
                    and row["answer"].strip(), "missing or incomplete hosted triplet")
            require(0 <= row["cached"] <= row["prompt"] and row["prompt"] > 0
                    and 0 < row["reply"] <= 128 and row["ms"] >= 0, "usage")
            answers[uid, arm] = row["answer"]
            marks[uid, arm] = normalize(row["answer"]) in accepted
        checks[uid] = dict(language=case["language"], condition=key["condition"],
                           exact=[a for a in "SRD" if marks[uid, a]],
                           witnesses={a: local_marks[uid, a]["witnesses"] for a in "SR"})
    ids = sorted(checks)
    out = {}
    for arm in "SRD":
        group = [r for r in rows if r["arm"] == arm]
        out[arm] = dict(
            correct=sum(marks[u, arm] for u in ids), completed=len(group),
            by_condition={c: sum(marks[u, arm] for u in ids if keys[u]["condition"] == c)
                          for c in ("early", "combined", "recent", "unknown")},
            by_language={lang: sum(marks[u, arm] for u in ids if checks[u]["language"] == lang)
                         for lang in ("zh", "en", "ja")},
            prompt_tokens=sum(r["prompt"] for r in group),
            cache_hits_tokens=sum(r["cached"] for r in group),
            response_tokens=sum(r["reply"] for r in group),
            median_ms_all_attempts=median(r["ms"] for r in group),
        )
    for ref in "SD":
        win = [u for u in ids if marks[u, "R"] and not marks[u, ref]]
        lose = [u for u in ids if marks[u, ref] and not marks[u, "R"]]
        out["R-" + ref] = dict(higher=win, lower=lose, equal=len(ids) - len(win) - len(lose),
                               identical_answers=sum(answers[u, "R"] == answers[u, ref] for u in ids))
    improved = [u for u in out["R-S"]["higher"] if set(checks[u]["witnesses"]["R"])
                - set(checks[u]["witnesses"]["S"])]
    controls = {a: sum(out[a]["by_condition"][k] for k in ("recent", "unknown")) for a in "SR"}
    out["improvements_with_extra_witness"] = improved
    out["target_met"] = bool(out["R"]["correct"] > out["S"]["correct"] and
                             controls["R"] >= controls["S"] and improved)
    out["local_manual_identical_answers"] = sum(
        local_rows[u, "R"]["answer"] == local_rows[u, "W"]["answer"] for u in ids)
    out["all_witnesses"] = {a: sum(local_marks[u, a]["all_witnesses"] is True for u in ids)
                            for a in "SRW"}
    out["questions_with_witnesses"] = sum(bool(keys[u]["witness_rows"]) for u in ids)
    out["per_case"] = checks
    return out


if __name__ == "__main__":
    print(json.dumps(verify(), ensure_ascii=False, indent=2))
