#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Report counts and paired changes. No audio or model is required."""
from collections import Counter
import json
from pathlib import Path
from statistics import median
import sys

HERE = Path(__file__).resolve().parent
# Raw counts from the published parent measurement. Retain a mismatch in the
# output if a future machine or build decodes the same recording differently.
BASELINE = {
    ("holdout", "tiny", "whole"): 120,
    ("holdout", "tiny", "previous"): 336,
    ("holdout", "tiny", "gate"): 123,
    ("holdout", "small", "whole"): 71,
    ("holdout", "small", "previous"): 86,
    ("holdout", "small", "gate"): 65,
    ("exploration", "tiny", "whole"): 216,
    ("exploration", "tiny", "gate"): 195,
    ("exploration", "small", "whole"): 105,
    ("exploration", "small", "gate"): 152,
}


def main():
    if not __debug__:
        raise SystemExit("Enable assertions")
    source = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE / "paired.json"
    data = json.loads(source.read_text())
    assert len(data["trials"]) == 96
    assert set(data["profiles"]) == {"tiny", "small"}
    for profile in data["profiles"].values():
        assert profile["verified_loopback_only"] and profile["exit_status"] == 0 and profile["model_verified"]
    print("group\tprofile\tvariant\tclips\tref\traw_errors\traw_CER_pct\tconverted_errors\tconverted_CER_pct\t"
          "net_reduction\tgain_pp\timproved\tequal\tworse\thelp_min\thelp_max\tharm_min\tharm_max\t"
          "alignment_cases\tmedian_transform_ms\tbaseline_match")
    seen = {}
    for (group, profile, variant), expected in BASELINE.items():
        rows = [
            x for x in data["trials"] if x["group"] == group and x["profile"] == profile and x["variant"] == variant
        ]
        count = 8 if group == "holdout" else 12
        assert len(rows) == len({x["case_digest"] for x in rows}) == count
        signatures = {x["case_digest"]: x["ref_units"] for x in rows}
        assert seen.setdefault(group, signatures) == signatures
        ref = sum(x["ref_units"] for x in rows)
        assert ref == (317 if group == "holdout" else 457)
        raw = sum(x["raw_edits"] for x in rows)
        converted = sum(x["converted_edits"] for x in rows)
        assert all(x["gain"] == x["raw_edits"] - x["converted_edits"]
                   and abs(x["gain"]) <= x["changed_normalized_edits"] for x in rows)
        assert all((x["raw_units"] == x["converted_units"]) == (x["aligned"] is not None) for x in rows)
        signs = Counter((x["gain"] > 0) - (x["gain"] < 0) for x in rows)
        bounds = [x["aligned"] for x in rows if x["aligned"] is not None]
        counts = [sum(x[k] for x in bounds) for k in ("min_help", "max_help", "min_harm", "max_harm")]
        print(group, profile, variant, count, ref, raw, round(raw / ref * 100, 2), converted,
              round(converted / ref * 100, 2), raw - converted, round((raw - converted) / ref * 100, 2),
              signs[1], signs[0], signs[-1], *counts, len(bounds),
              round(median(x["transform_ns"] for x in rows) / 1e6, 4), raw == expected, sep="\t")
    assert set(seen["holdout"]).isdisjoint(seen["exploration"])


if __name__ == "__main__":
    main()
