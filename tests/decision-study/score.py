#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Recompute paired counts without a network connection, a credential or a model."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import statistics
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ARMS = ("official", "sonnet-current", "sonnet-alternate", "guest", "astra-current", "astra-alternate")
COMPARISONS = (
    ("sonnet-current", "official"), ("sonnet-alternate", "sonnet-current"),
    ("sonnet-alternate", "official"), ("astra-current", "guest"),
    ("astra-alternate", "astra-current"), ("astra-alternate", "guest"),
)


def load(name):
    return json.loads((HERE / name).read_bytes())


def check(ok, detail):
    if not ok:
        raise ValueError(detail)


def sha(name):
    return hashlib.sha256((HERE / name).read_bytes()).hexdigest()


def verify():
    subprocess.run([sys.executable, "-IB", str(HERE / "design/verify.py")], check=True, stdout=subprocess.DEVNULL)
    index = load("observations.json")
    check(index["design"] == sha("design/SHA256SUMS") ==
          "db08cc3284b0ac923d106f119b2c2bafc587eb4c6d11582c8669e093ad109cd1", "design lock")
    check(index["collectionOrder"] == sha("schedule.json") ==
          "f5e10fa01c5a412b5fc09172faae3a6c80bc09b3401346a313d79b14e1b51199", "schedule lock")
    for row in (HERE / "conditions.sha256").read_text(encoding="utf-8").splitlines():
        digest, path = row.split()
        check(sha(path) == digest, "conditions lock")
    tasks = load("design/cases.json")["cases"]
    answers = load("design/key.json")["cases"]
    key = {x["id"]: x for x in answers}
    labels = {x["id"]: x["language"] for x in tasks}
    check(len(tasks) == len(key) == 12 and set(labels) == set(key), "tasks")
    table = {(row["case"], row["arm"]): row for row in index["answers"]}
    check(len(table) == len(index["answers"]) == len(set(x["id"] for x in table.values())) == 72, "inventory")
    check(set(table) == {(question, arm) for question in labels for arm in ARMS}, "coverage")
    check(index["missing"] == [] and all(r["observed"] == "complete" for r in table.values()), "missing data")
    for record in table.values():
        for judge in "AB":
            ratings = record["ratings"][judge]
            check(len(ratings["criteria"]) == 5 and not set(ratings["criteria"]) - set("01"), "rating")
            check(type(ratings["critical"]) is bool, "critical flag")
    sequence = load("schedule.json")
    check(len(sequence) == 48, "API observations")
    for n, item in enumerate(sequence):
        i = n // 4
        provider = (i + (n // 2) % 2) % 2
        version = ("current", "alternate")[(i + provider + n % 2) % 2]
        arm = ("sonnet", "astra")[provider] + "-" + version
        question = tasks[i]["id"]
        check(item["provider"] == provider and item["variant"] == version and item["case"] == question, "order")
        measurement = table[question, arm]["api"]
        check(measurement["digest"] == item["request"] and measurement["plannedDepth"] == item["depth"], "input")
        check(all(measurement[field] > 0 for field in ["input", "output", "elapsedMs"]), "empty usage")
    return labels, key, table


def compute():
    labels, key, table = verify()
    result = {"observations": len(table), "missing": [], "judges": {}, "comparisons": {}, "api": {}}
    agreement = sum(i == j for row in table.values()
                    for i, j in zip(row["ratings"]["A"]["criteria"], row["ratings"]["B"]["criteria"]))
    result["agreement"] = {"criteria": agreement, "outOf": len(table) * 5, "critical": sum(
        row["ratings"]["A"]["critical"] == row["ratings"]["B"]["critical"] for row in table.values())}
    pairs = ["judge\tcase\tlanguage\tdecision\tleft\tright\tleft_points\tright_points\tdelta\tfull_delta\tgains\tlosses"]
    for judge in "AB":
        def points(question, arm):
            return table[question, arm]["ratings"][judge]["criteria"]

        scores = result["judges"][judge] = {}
        for arm in ARMS:
            total, dimensions, language, decision, full = 0, Counter(), Counter(), Counter(), 0
            critical = []
            for q, lang in labels.items():
                record = table[q, arm]["ratings"][judge]
                value = points(q, arm).count("1")
                full += value == 5
                total += value
                language[lang] += value
                decision[key[q]["decision"]] += value
                for (dimension, _), flag in zip(key[q]["anchors"], points(q, arm)):
                    dimensions[dimension] += int(flag)
                if record["critical"]:
                    critical.append(q)
            scores[arm] = dict(points=total, full=full, byLanguage=language, byDecision=decision,
                               dimensions=dimensions, critical=critical)
        comparisons = result["comparisons"][judge] = {}
        for left, right in COMPARISONS:
            rows = []
            for q, lang in labels.items():
                a, b = points(q, left), points(q, right)
                gains = [f"{q}.{i}" for i, (x, y) in enumerate(zip(a, b), 1) if x > y]
                losses = [f"{q}.{i}" for i, (x, y) in enumerate(zip(a, b), 1) if x < y]
                score_a, score_b = a.count("1"), b.count("1")
                delta = score_a - score_b
                full_delta = int(score_a == 5) - int(score_b == 5)
                check(delta == len(gains) - len(losses), "delta")
                rows.append((delta, full_delta))
                pairs.append("\t".join(map(str, (judge, q, lang, key[q]["decision"], left, right, score_a,
                                                score_b, delta, full_delta, ",".join(gains) or "-",
                                                ",".join(losses) or "-"))))
            def signs(column):
                return [sum((v > 0) - (v < 0) == sign for v in column) for sign in (1, 0, -1)]
            comparisons[left + "/" + right] = {"pointsWDL": signs([x[0] for x in rows]),
                                               "fullWDL": signs([x[1] for x in rows])}
    for arm in ARMS:
        usage = [table[q, arm]["api"] for q in labels if "api" in table[q, arm]]
        if not usage:
            continue
        result["api"][arm] = dict(input=sum(x["input"] for x in usage), output=sum(x["output"] for x in usage),
                                  medianMs=statistics.median(x["elapsedMs"] for x in usage),
                                  plannedDepth=Counter(x["plannedDepth"] for x in usage))
    checks = []
    for family in ("sonnet", "astra"):
        old, new = family + "-current", family + "-alternate"
        distinct = sum(table[q, new]["api"]["digest"] != table[q, old]["api"]["digest"] for q in labels)
        for judge in "AB":
            a = result["judges"][judge]
            wins, _, losses = result["comparisons"][judge][new + "/" + old]["pointsWDL"]
            checks.append(distinct >= 10 and a[new]["points"] > a[old]["points"] and wins > losses
                          and not (set(a[new]["critical"]) - set(a[old]["critical"]))
                          and result["api"][new]["output"] * 100 <= result["api"][old]["output"] * 115)
    result["improvementReplicated"] = all(checks)
    return {"summary.json": json.dumps(result, ensure_ascii=False, indent=2) + "\n",
            "pairs.tsv": "\n".join(pairs) + "\n"}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--write", action="store_true", help="regenerate the published tables")
    args = p.parse_args()
    output = compute()
    for name, content in output.items():
        f = HERE / name
        if args.write:
            f.write_bytes(content.encode())
        else:
            check(f.read_bytes() == content.encode(), "output mismatch in " + name)
    summary = json.loads(output["summary.json"])
    print("Verified 72 visible responses, 720 binary decisions and 144 matched pairs across two reviewers")
    print("Prior two-family improvement replicated:", summary["improvementReplicated"])


if __name__ == "__main__":
    main()
