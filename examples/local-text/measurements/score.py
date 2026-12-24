# SPDX-License-Identifier: MIT
"""Check local, paired, visible answer observations. No engine, network or user data."""
from __future__ import annotations

import argparse
import hashlib
import json
import statistics
from pathlib import Path

HERE = Path(__file__).resolve().parent
PIPELINE = HERE.parent / "tests"
NEW = PIPELINE / "holdout" / "cases.json"


def checked(samples, arms):
    expected = {s["id"]: s for s in samples}
    assert len(arms) == len(samples) * 2
    pairs = {k: {} for k in expected}
    for j, observation in enumerate(arms):
        key = observation["id"]
        case = expected[key]
        used = observation["notebook"]
        assert used == ((j % 4) in (1, 2))
        assert isinstance(used, bool) and used not in pairs[key]
        assert observation["language"] == case["language"]
        assert observation["received"] and not observation["marker"] and not observation["credentialDetected"]
        assert observation["count"] == len(case["notes"])
        assert observation["complete"] == (not observation["truncated"] and not observation["refused"])
        assert not observation["exact"] or observation["targetPresent"]
        assert observation["included"] == 0 or used
        assert observation["elapsedMs"] >= 0 and observation["preparationUs"] >= 0
        pairs[key][used] = observation
    return pairs


def summarize(samples, arms):
    cases = {s["id"]: s for s in samples}
    pairs = checked(samples, arms)
    summary = {}
    for used, label in ((False, "inline"), (True, "retrieved")):
        data = list(v[used] for v in pairs.values())
        detail = summary[label] = {k: sum(r[k] for r in data) for k in (
            "exact", "targetPresent", "complete", "truncated", "input", "output", "included",
        )}
        detail["high"] = sum(r["depth"] == "high" for r in data)
        detail["medianMs"] = statistics.median(r["elapsedMs"] for r in data)
        detail["medianPrepareUs"] = statistics.median(r["preparationUs"] for r in data)
        detail["byLanguage"] = {lang: sum(r["exact"] for r in data if r["language"] == lang)
                                for lang in ("zh", "en", "ja")}
        for subject, test in (
            ("answerable", lambda r: cases[r["id"]]["expected"] != "UNKNOWN"),
            ("absent", lambda r: cases[r["id"]]["expected"] == "UNKNOWN"),
        ):
            subset = [r for r in data if test(r)]
            detail[subject] = [sum(r["exact"] for r in subset), len(subset)]
        detail["missingEvidence"] = [r["id"] for r in data if not r["targetInPrompt"]
                                     and cases[r["id"]]["expected"] != "UNKNOWN"]
    summary["gains"] = [k for k, v in pairs.items() if v[True]["exact"] and not v[False]["exact"]]
    summary["losses"] = [k for k, v in pairs.items() if v[False]["exact"] and not v[True]["exact"]]
    summary["ties"] = len(pairs) - len(summary["gains"]) - len(summary["losses"])
    return summary


def read(name):
    return [json.loads(s) for s in (HERE / name).read_bytes().splitlines()]


def compute():
    import sys
    sys.path.insert(0, str(PIPELINE))
    from table_cases import inputs

    assert hashlib.sha256(NEW.read_bytes()).hexdigest() == "056edb87e29ced70299362b438d286eb5b969815afa71589cbe714b1c3409ac9"
    data = json.loads(NEW.read_bytes())["cases"]
    earlier = inputs()
    assert len(earlier) == 27 and len(data) == 18
    result = {}
    for part, sample, efforts in (
        ("holdout", data, ["auto", "low", "medium", "high", "max"]),
        ("long", earlier, ["auto", "medium"]),
    ):
        for effort in efforts:
            name = part + "-" + effort
            rows = read("scores-" + name + ".ndjson")
            if effort != "auto":
                assert all(item["depth"] == effort for item in rows)
            result[name] = summarize(sample, rows)
    result["qwen-recheck"] = summarize(data, read("qwen-recheck.ndjson"))
    full = read("astra-control.ndjson")
    result["astra-control"] = summarize(data, full)
    recheck = read("astra-retrieved-recheck.ndjson")
    assert len(recheck) == 18 and len({r["id"] for r in recheck}) == 18
    assert all(r["notebook"] and r["received"] and r["complete"] for r in recheck)
    before = {r["id"]: r for r in full if r["notebook"]}
    after = {r["id"]: r for r in recheck}
    for item in recheck:
        if item["reused"]:
            assert before[item["id"]] == {k: v for k, v in item.items() if k != "reused"}
    fresh = [r for r in recheck if not r["reused"]]
    result["astra-recheck"] = {
        "new": [r["id"] for r in fresh],
        "reused": len(recheck) - len(fresh),
        "exactNew": sum(r["exact"] for r in fresh),
        "combinedExact": sum(r["exact"] for r in recheck),
        "newInput": sum(r["input"] for r in fresh),
        "newOutput": sum(r["output"] for r in fresh),
        "gains": [key for key, r in after.items() if r["exact"] and not before[key]["exact"]],
        "losses": [key for key, r in after.items() if before[key]["exact"] and not r["exact"]],
    }
    assert result["astra-recheck"]["new"] == ["H03", "H06", "H08", "H17"]
    for mode in ("reference", "q8", "cpu"):
        rows = read("long-" + mode + ".ndjson")
        assert len(rows) == 27 and all(r["http"] == 200 and not r["markup"] and r["complete"] for r in rows)
        groups = {}
        for size in (24, 115, 315):
            group = [v for v in rows if v["records"] == size]
            assert len(group) == 9
            groups[size] = {"exact": sum(r["exact"] for r in group),
                            "present": sum(r["targetPresent"] for r in group),
                            "medianMs": statistics.median(r["ms"] for r in group)}
        result["bare-" + mode] = groups
    return json.dumps(result, ensure_ascii=False, indent=2) + "\n"


if __name__ == "__main__":
    assert __debug__
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true")
    result = compute()
    file = HERE / "summary.json"
    if parser.parse_args().write:
        file.write_text(result)
    else:
        assert file.read_text() == result
    print("Checked 216 local notebook observations, 108 long-list trials, 81 direct model tests and 40 distinct hosted calls.")
