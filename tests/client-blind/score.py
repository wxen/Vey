# SPDX-License-Identifier: MIT
"""Reproduce the aggregate counts and all predeclared case-level comparisons offline."""
import csv
from collections import Counter
from hashlib import sha256
import io
import json
from pathlib import Path
from statistics import median
import sys

BASE = Path(__file__).resolve().parent
DESIGN = BASE / "design"


def load(path):
    return json.loads(path.read_bytes())


def check():
    record = load(BASE / "ratings.json")
    for root, manifest, pin in (
        (BASE, "conditions.sha256", "operatorManifest"),
        (DESIGN, "SHA256SUMS", "designerManifest"),
    ):
        file = root / manifest
        assert sha256(file.read_bytes()).hexdigest() == record[pin]
        for row in file.read_text().splitlines():
            digest, name = row.split("  ", 1)
            assert "/" not in name and sha256((root / name).read_bytes()).hexdigest() == digest
    cases = {r["id"]: r for r in load(DESIGN / "cases.json")["cases"]}
    owners = {}
    for turn in (1, 2):
        for case in load(DESIGN / f"ratings-turn{turn}.json")["cases"]:
            for anchor in case["anchors"]:
                assert anchor["id"] not in owners
                owners[anchor["id"]] = (case["id"], turn)
    assert Counter(t for _, t in owners.values()) == {1: 51, 2: 9}
    families = record["families"]
    assert set(families) == {"Sonnet", "GPT"}
    votes = Counter()
    observations = 0
    for name, arms in families.items():
        assert set(arms) == set("UVF")
        for arm, group in arms.items():
            assert set(group) == set(cases)
            for identifier, facts in group.items():
                question = cases[identifier]
                assert facts["language"] == question["language"]
                assert facts["observed"] == len(question["turns"])
                observations += facts["observed"]
                assert set(facts["votes"]) == {k for k, (i, _) in owners.items() if i == identifier}
                assert len(facts["votes"]) == 5
                for label, pair in facts["votes"].items():
                    assert len(pair) == 2 and all(type(v) is int and v in (0, 1) for v in pair)
                    votes[owners[label][1], pair[0] == pair[1]] += 1
                if arm == "U":
                    assert "usage" not in facts
                else:
                    assert len(facts["usage"]) == facts["observed"]
                    for item in facts["usage"]:
                        assert item["plannedDepth"] in ("medium", "high")
                        assert all(item[k] >= 0 for k in ("input", "output", "elapsedMs", "cached"))
        for identifier in cases:
            paths = [[turn["plannedDepth"] for turn in arms[a][identifier]["usage"]] for a in "VF"]
            assert paths[0] == paths[1]
    assert observations == record["completed"] == 90 and record["missing"] == []
    assert votes == {(1, True): 306, (2, True): 54}
    return families, owners


def total(case, grader):
    return sum(v[grader] for v in case["votes"].values())


def sign(value):
    return "win" if value > 0 else "loss" if value < 0 else "tie"


def paired_rows(families):
    for family, arms in families.items():
        for index in [0, 1]:
            for left, right in (("V", "U"), ("F", "V"), ("F", "U")):
                for identifier in sorted(arms[left]):
                    a, b = arms[left][identifier], arms[right][identifier]
                    s, t = total(a, index), total(b, index)
                    delta = {k: a["votes"][k][index] - b["votes"][k][index] for k in a["votes"]}
                    gains = ",".join(sorted(k for k, v in delta.items() if v > 0))
                    losses = ",".join(sorted(k for k, v in delta.items() if v < 0))
                    yield [family, f"J{index+1}", left + "-" + right, identifier, s, t, s-t, sign(s-t),
                           int(s == 5), int(t == 5), sign(int(s == 5) - int(t == 5)), gains, losses, ""]


def render(families, owners):
    out = io.StringIO()
    header = (DESIGN / "pairs.tsv").read_text().splitlines()[0].split("\t")
    writer = csv.writer(out, delimiter="\t", lineterminator="\n")
    writer.writerow(header)
    rows = list(paired_rows(families))
    writer.writerows(rows)
    data = {"observed_turns": 90, "missing": [], "agreement": {"first": [306, 306], "later": [54, 54]}}
    for family, arms in families.items():
        section = data[family] = {}
        for arm, cases in arms.items():
            detail = section[arm] = {"by_case": {}}
            for grader in [0, 1]:
                scores = {k: total(v, grader) for k, v in cases.items()}
                detail[f"J{grader+1}"] = [sum(scores.values()), sum(i == 5 for i in scores.values())]
                detail["by_case"] = scores
            detail["by_language"] = {lang: sum(total(v, 0) for v in cases.values() if v["language"] == lang)
                                     for lang in ("zh", "en", "ja")}
            detail["by_turn"] = [sum(v[0] for sample in cases.values() for k, v in sample["votes"].items()
                                     if owners[k][1] == t) for t in [1, 2]]
            if arm != "U":
                usage = [r for case in cases.values() for r in case["usage"]]
                detail.update({k: sum(x[k] for x in usage) for k in ["input", "output", "cached"]})
                detail["median_ms"] = median(x["elapsedMs"] for x in usage)
                detail["effort"] = dict(Counter(x["plannedDepth"] for x in usage))
        for pair in ("V-U", "F-V", "F-U"):
            selected = [r for r in rows if r[0] == family and r[2] == pair and r[1] == "J1"]
            section[pair] = {key: [sum(r[col] == outcome for r in selected) for outcome in ("win", "tie", "loss")]
                             for key, col in [("anchors", 7), ("complete", 10)]}
            section[pair]["losses"] = [r[3] for r in selected if r[7] == "loss"]
    assert len(rows) == 144
    return {"pairs.tsv": out.getvalue(), "summary.json": json.dumps(data, indent=2, sort_keys=True)+"\n"}


if __name__ == "__main__":
    assert __debug__, "Run with normal assertion checks enabled"
    assert sys.argv[1:] in ([], ["--write"])
    for name, content in render(*check()).items():
        path = BASE / name
        if "--write" in sys.argv:
            path.write_text(content)
        else:
            assert path.read_bytes() == content.encode("utf-8"), name
    print("Checked 90 observed turns, 720 ratings and 144 paired comparisons")
