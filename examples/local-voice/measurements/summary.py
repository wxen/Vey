# SPDX-License-Identifier: MIT
"""Recompute the speech comparison without a network or model."""

import json
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parent
if not __debug__:
    raise RuntimeError("Run with assertions enabled")


def load(name):
    return json.loads((ROOT / name).read_bytes())


def main():
    manifest = load("manifest.json")
    seen = set()
    for name, count, conditions in [
        ("exploration", 12, ["whole", "gate"]),
        ("holdout", 8, ["whole", "previous", "gate"]),
    ]:
        trials = load(name + ".json")
        files = {Path(f).stem for f, info in manifest["files"].items() if info["group"] == name}
        assert len(files) == count * 3 and files.isdisjoint(seen)
        seen |= files
        print(name, len(files), "utterances")
        sizes = {}
        for profile in ("tiny", "small"):
            record = trials["profiles"][profile]
            assert (
                record["verified_loopback_only"]
                and record["model_verified"]
                and record["exit_status"] == 0
            )
            print(profile, round(record["server_peak_rss_bytes"] / 1048576, 1), "MiB server peak")
            for language in ("en", "zh", "ja"):
                for condition in conditions:
                    subset = [
                        t
                        for t in trials["trials"]
                        if t["profile"] == profile
                        and t["variant"] == condition
                        and t["lang"] == language
                    ]
                    assert len(subset) == count == len({t["case"] for t in subset})
                    assert all(t["available"] and t["case"] in files for t in subset)
                    for item in subset:
                        shape = (language, item["reference"], item["source_ms"])
                        assert sizes.setdefault(item["case"], shape) == shape
                    edits = sum(t["edits"] for t in subset)
                    reference = sum(t["reference"] for t in subset)
                    lost = sum(t["segments"] == 0 for t in subset)
                    durations = [t["elapsed_ms"] for t in subset if t["segments"]]
                    print(
                        f"  {language} {condition:8} {edits}/{reference} = {100 * edits / reference:.1f}%"
                        f"  missed={lost}  median={median(durations):.1f} ms"
                    )
        assert set(sizes) == files
        print("Duration", round(sum(item[2] for item in sizes.values()) / 1000, 2), "s")


if __name__ == "__main__":
    main()
