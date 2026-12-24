#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Test arithmetic using an independent exhaustive enumerator on short toy strings."""
from itertools import product
from pathlib import Path
import subprocess
import sys
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from align import aligned


def all_paths(raw, converted, reference, i=0, j=0):
    if i == len(raw) or j == len(reference):
        yield len(raw) - i + len(reference) - j, 0, 0
        return
    for x, y in ((i + 1, j), (i, j + 1)):
        for cost, helped, harmed in all_paths(raw, converted, reference, x, y):
            yield cost + 1, helped, harmed
    for cost, helped, harmed in all_paths(raw, converted, reference, i + 1, j + 1):
        mismatch = raw[i] != reference[j]
        becomes_match = converted[i] == reference[j]
        yield cost + mismatch, helped + (mismatch and becomes_match), harmed + (not mismatch and not becomes_match)


class Checks(unittest.TestCase):
    def test_table(self):
        table = subprocess.check_output([sys.executable, "-IB", str(HERE / "summarize.py")])
        self.assertEqual(table, (HERE / "summary.tsv").read_bytes())

    def test_all_minimum_paths(self):
        strings = ["".join(s) for size in range(4) for s in product("ab", repeat=size)]
        for raw, rendered, ref in product(strings, repeat=3):
            if len(raw) != len(rendered):
                self.assertIsNone(aligned(raw, rendered, ref, 0))
                continue
            paths = list(all_paths(raw, rendered, ref))
            cost = min(x[0] for x in paths)
            help_counts = [n for c, n, _ in paths if c == cost]
            harm_counts = [n for c, _, n in paths if c == cost]
            self.assertEqual(aligned(raw, rendered, ref, cost), {
                "min_help": min(help_counts), "max_help": max(help_counts),
                "min_harm": min(harm_counts), "max_harm": max(harm_counts),
            })

    def test_worse_cases_are_retained(self):
        self.assertEqual(aligned("ab", "aa", "ab", 0)["min_harm"], 1)
        self.assertEqual(aligned("ac", "ab", "ab", 1)["min_help"], 1)

    def test_mismatched_raw_score_is_rejected(self):
        with self.assertRaises(ValueError):
            aligned("a", "a", "a", 1)


if __name__ == "__main__":
    unittest.main()
