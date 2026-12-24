#!/usr/bin/env python3
"""Recompute the closed-world witnesses for the 12 cases. No third-party dependencies."""
from collections import Counter, defaultdict
from fractions import Fraction as F
from functools import lru_cache
from itertools import combinations, permutations, product
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent


def read(name):
    return json.loads((ROOT / name).read_text(encoding="utf-8"))


def schema():
    cases = read("cases.json")["cases"]
    assert [row["id"] for row in cases] == [f"R{i:02d}" for i in range(1, 13)]
    assert Counter(row["language"] for row in cases) == {"zh": 4, "en": 4, "ja": 4}
    assert all(set(row) == {"id", "language", "turns"} for row in cases)
    assert all(1 <= len(row["turns"]) <= 2 for row in cases)
    assert all(t.strip() == t and t for row in cases for t in row["turns"])
    assert [r["id"] for r in cases if len(r["turns"]) == 2] == ["R02", "R04", "R09"]
    seen = set()
    for k in (1, 2):
        cards = read(f"ratings-turn{k}.json")["cases"]
        applicable = [c for c in cases if len(c["turns"]) >= k]
        assert len(cards) == len(applicable)
        for record, case in zip(cards, applicable):
            assert set(record) == {"id", "language", "turn", "prompt", "anchors"}
            assert record["language"] == case["language"] and record["id"] == case["id"]
            assert record["turn"] == k and record["prompt"] == case["turns"][k - 1]
            numbers = range(1, 6) if len(case["turns"]) == 1 else (
                range(1, 3) if k == 1 else range(3, 6))
            assert [a["id"] for a in record["anchors"]] == [f'{record["id"]}.{i}' for i in numbers]
            for a in record["anchors"]:
                assert set(a) == {"id", "criterion"} and a["criterion"].strip()
                assert a["id"] not in seen
                seen.add(a["id"])
    assert len(seen) == 60
    first = (ROOT / "ratings-turn1.json").read_text(encoding="utf-8")
    assert not any(row["turns"][1] in first for row in cases if len(row["turns"]) == 2)


def r01():
    rates = ((F(6, 20), F(72, 80)), (F(32, 80), F(19, 20)))
    gain = {}
    for n in range(101):
        a, b = [first * n + other * (100 - n) for first, other in rates]
        gain[n] = b - a
    assert [n for n in gain if gain[n] >= 7] == list(range(40, 101))
    assert all(y == 5 + F(n, 20) for n, y in gain.items())
    return {"observed_successes": [6 + 72, 32 + 19], "counts_checked": len(gain),
            "gain_at_39_40_41": [str(gain[n]) for n in (39, 40, 41)]}


def r02():
    # Enumerate the nonempty patterns fitting each stock size, then the
    # unordered multisets of lengths. More than four lengths cannot improve.
    patterns = {}
    for length in (100, 102):
        patterns[length] = [(a, b) for a, b in product(range(5), repeat=2)
                            if a + b and 44*a + 27*b + 2*(a+b-1) <= length]
    def covers(stock):
        return any(tuple(map(sum, zip(*layout))) == (4, 4)
                   for layout in product(*(patterns[length] for length in stock)))
    first = [n for n in range(1, 5) if covers([100]*n)]
    assert first == [4] and (1, 1) in patterns[100]
    viable = []
    for total in range(1, 5):
        for long in range(total + 1):
            short = total - long
            if covers([100]*short + [102]*long):
                viable.append((4*short + 5*long, short, long))
    assert min(viable) == (14, 1, 2)
    assert (1, 2) in patterns[102] and (2, 0) in patterns[100]
    assert all(cost > 14 for cost, s, l in viable if (s, l) != (1, 2))
    return ({"stock_cm": 100, "patterns_large_small": patterns[100], "minimum": min(first)},
            {"new_patterns_large_small": patterns[102], "feasible_cost_short_long": sorted(viable)})


def r03():
    # If the total is wrong, the three pair sums imply 30. Otherwise the
    # total is 31. Hence each box is between zero and 31 inclusive.
    records = []
    for a, b, c in product(range(32), repeat=3):
        observed = (a+b, b+c, c+a, a+b+c)
        if sum(x != y for x, y in zip(observed, (18, 20, 22, 31))) == 1:
            records.append((a, b, c, a >= 10 and c >= 12))
    assert records == [(9, 9, 13, False), (10, 8, 12, True),
                       (11, 7, 13, True), (11, 9, 11, False)]
    collisions = {}
    for i, name in enumerate("ABC"):
        outcomes = defaultdict(set)
        for row in records:
            outcomes[row[i]].add(row[3])
        collisions[name] = sorted(k for k in outcomes if len(outcomes[k]) > 1)
    assert collisions == {"A": [11], "B": [], "C": [13]}
    return {"A_B_C_can_supply": records, "ambiguous_readings": collisions}


def r04():
    jobs = "甲乙丙丁"
    printing = dict(zip(jobs, [2, 5, 4, 6]))
    coating = dict(zip(jobs, [7, 2, 6, 3]))

    def search(outage, example):
        # Earlier printing cannot delay a downstream job. For each pair
        # of orders start every task in its earliest available interval.
        finishes = Counter()
        witness = None
        for po, co in product(permutations(jobs), repeat=2):
            release = {}
            t = 0
            for job in po:
                t += printing[job]
                release[job] = t
            t = 0
            slots = {}
            for job in co:
                start = max(t, release[job])
                length = coating[job]
                if outage and start < 14 and start + length > 10:
                    start = 14
                t = start + length
                slots[job] = [start, t]
            if outage and slots["丙"][1] > 10:
                continue
            finishes[t] += 1
            if "".join(po) == "".join(co) == example:
                witness = {"order": example, "release": release, "coating": slots, "finish": t}
        assert witness and witness["finish"] == min(finishes)
        return {"order_pairs_tested": 24**2, "feasible_order_pairs": sum(finishes.values()),
                "optimal_order_pairs": finishes[min(finishes)], "example": witness}
    first = search(False, "甲丙丁乙")
    second = search(True, "丙甲丁乙")
    assert [first["example"]["finish"], second["example"]["finish"]] == [20, 26]
    return first, second


def r05():
    before, after = (2, 6, 3, 1), (1, 3, 6, 2)
    def matrices(rows, columns):
        if len(rows) == 1:
            if sum(columns) == rows[0]:
                yield (columns,)
            return
        for row in product(*(range(x+1) for x in columns)):
            if sum(row) == rows[0]:
                rest = tuple(c-x for c, x in zip(columns, row))
                for tail in matrices(rows[1:], rest):
                    yield (row, *tail)

    def improvements(table):
        return sum(n for i, row in enumerate(table) for j, n in enumerate(row) if i < j)
    all_tables = set(matrices(before, after))
    histogram = Counter(improvements(t) for t in all_tables)
    low = ((0, 0, 0, 2), (1, 3, 2, 0), (0, 0, 3, 0), (0, 0, 1, 0))
    high = ((0, 2, 0, 0), (0, 0, 6, 0), (0, 1, 0, 2), (1, 0, 0, 0))
    assert {low, high} <= all_tables
    assert (min(histogram), max(histogram)) == (improvements(low), improvements(high)) == (4, 10)
    assert set(histogram) == set(range(4, 11))
    return {"tables_checked": len(all_tables), "histogram": dict(sorted(histogram.items())),
            "lower_witness": low, "upper_witness": high}


def r06():
    requests = (8, 12, 16)
    possible = [x for x in product(*(range(v+1) for v in requests)) if sum(x) == 17]

    def best(rate):
        def objective(x):
            return max(F(n-i, n if rate else 1) for n, i in zip(requests, x))
        optimum = min(map(objective, possible))
        return optimum, [x for x in possible if objective(x) == optimum]

    count, left = best(False)
    frac, right = best(True)
    assert count == 7 and frac == F(9, 16) and right == [(4, 6, 7)]
    # Exhaustively check all feasible partial commitments against every full completion.
    valid = [x for x in product(*(range(v+1) for v in requests))
             if all(any(all(u <= v for u, v in zip(x, y)) for y in choices)
                    for choices in (left, right))]
    largest = max(map(sum, valid))
    plans = sorted(x for x in valid if sum(x) == largest)
    assert largest == 15 and plans == [(2, 6, 7), (3, 5, 7)]
    return {"full_allocations": len(possible), "optimal_by_count": left,
            "optimal_by_rate": right, "worst_rate": str(frac), "maximum_safe_starts": plans}


def r07():
    intervals = [sum(1 << i for i in range(a, b+1)) for a in range(8) for b in range(a, 8)]
    def distinct(queries):
        return len({tuple(bool(q & (1 << i)) for q in queries) for i in range(8)})
    triples = list(combinations(intervals, 3))
    max_separable = max(map(distinct, triples))
    plan = [15 << i for i in range(4)]
    assert all(x in intervals for x in plan)
    assert max_separable < 8 and distinct(plan) == 8

    @lru_cache(None)
    def adaptive(mask):
        if mask & (mask - 1) == 0:
            return 0
        return min(1 + max(adaptive(q & mask), adaptive(mask & ~q))
                   for q in intervals if q & mask not in (0, mask))

    assert adaptive(255) == 3
    patterns = ["".join("1" if q & (1 << i) else "0" for q in plan) for i in range(8)]
    return {"fixed_triples": len(triples), "best_distinct_patterns_in_three": max_separable,
            "fixed_four_patterns_A_to_H": patterns, "optimal_adaptive_depth": adaptive(255)}


def r08():
    # Enumerate the two immediate actions and all four policies contingent
    # on the inspection. Compare lines exactly at every crossing and between crossings.
    base = {"small": (18, 50), "large": (36, 36)}
    lines = dict(base)
    for first, second in product(base, repeat=2):
        lines[f"check_{first}_{second}"] = (6+base[first][0], 6+base[second][1])
    points = {F(0), F(1)}
    for (a, b), (c, d) in combinations(lines.values(), 2):
        denominator = (b-a)-(d-c)
        if denominator:
            p = F(c-a, denominator)
            if 0 <= p <= 1:
                points.add(p)
    grid = sorted(points)
    points.update((x+y)/2 for x, y in zip(grid, grid[1:]))
    record = {}
    for p in sorted(points):
        costs = {k: a*(1-p)+b*p for k, (a,b) in lines.items()}
        optimum = sorted(k for k in costs if costs[k] == min(costs.values()))
        expected = []
        if p <= F(3,7):
            expected.append("small")
        if F(3,7) <= p <= F(2,3):
            expected.append("check_small_large")
        if p >= F(2,3):
            expected.append("large")
        assert optimum == sorted(expected)
        record[str(p)] = optimum
    assert {F(3,7), F(2,3)} <= points
    return {"costs_20_32": lines, "breakpoints_and_interior_checks": record}


def r09():
    ring = ["AB","BC","CD","DE","EA"]
    initial = ring + ["AF","BF","CF","DF"]
    corrected = initial + ["EF"]
    def colorings(edges, k):
        good = []
        for colors in product(range(1,k+1), repeat=6):
            table = dict(zip("ABCDEF", colors))
            if all(table[a] != table[b] for a,b in edges):
                good.append(colors)
        return good
    assert not colorings(initial, 2) and (1,2,1,2,3,3) in colorings(initial, 3)
    assert not colorings(corrected, 3) and (1,2,1,2,3,4) in colorings(corrected, 4)
    fixed = {e: colorings([x for x in corrected if x != e], 3) for e in ring}
    assert all(len(values) == 6 for values in fixed.values())
    return ({"minimum": 3, "example_A_to_F": [1,2,1,2,3,3]},
            {"minimum_without_move": 4, "example_A_to_F": [1,2,1,2,3,4],
             "one_three_channel_example_per_removed_edge": {e: values[0] for e, values in fixed.items()}})


def r10():
    small, large = range(3), range(3,8)
    weights = defaultdict(F)
    for flips in product((0,1), repeat=2):
        pairs = list(combinations(large,2) if flips == (1,1) else product(small,large))
        for pair in pairs:
            weights[pair] += F(1,4*len(pairs))
    assert sum(weights.values()) == 1
    per_person = [sum(w for pair,w in weights.items() if i in pair) for i in range(8)]
    assert per_person == [F(1,4)]*8
    cross = sum(w for (a,b),w in weights.items() if a < 3 <= b)
    # For every possible pair its crossing indicator is bounded by the
    # number of small-group members selected. Take expectations under fairness.
    for a,b in combinations(range(8),2):
        assert int(a < 3 <= b) <= int(a<3)+int(b<3)
    assert cross == sum(per_person[:3]) == F(3,4)
    return {"inclusion_probabilities": list(map(str,per_person)), "cross_probability": str(cross)}


def r11():
    code = {"tap":"X", "slide":"XY", "roll":"YY"}
    assert all(not x.endswith(y) for x,y in permutations(code.values(),2))
    def encode(sequence):
        return "".join(code[x] for x in sequence)
    def decode(word):
        backward = []
        while word:
            matching = [cue for cue, suffix in code.items() if word.endswith(suffix)]
            assert len(matching) == 1
            cue = matching[0]
            backward.append(cue)
            word = word[:-len(code[cue])]
        return tuple(reversed(backward))
    checked = 0
    for length in range(1,9):
        for seq in product(code,repeat=length):
            assert decode(encode(seq)) == seq
            checked += 1
    # For every n the shared prefix is algebraically X followed by 2n Ys.
    # The finite loop only checks examples of that unbounded construction.
    for n in range(1,129):
        a = encode(["tap"]+["roll"]*n+["tap"])
        b = encode(["slide"]+["roll"]*n+["tap"])
        assert a[:2*n+1] == b[:2*n+1] == "X"+"Y"*(2*n)
        assert a[2*n+1] != b[2*n+1]
    return {"suffix_free": True, "complete_logs_cross_checked": checked,
            "arbitrary_n_prefix": "X followed by 2n copies of Y", "finite_prefix_examples": 128}


def r12():
    # All lengths and cuts are integer tenths. Search actual lengths via
    # the stated rounding operation, independently of a derived interval formula.
    lengths = [[x for x in range(601) if (x+5)//10 == shown] for shown in (42,51,37)]
    outcomes = defaultdict(list)
    for a,b,c in product(*lengths):
        outcomes[b].append(a+b+c-6-6)
    minimum = {b:min(cut for cut in range(0,20,2) if all(y-cut<=1295 for y in totals))
               for b,totals in outcomes.items()}
    assert list(minimum) == list(range(505,515))
    assert list(minimum.values()) == [0,0,0,0,0,2,2,4,4,6]
    assert all(max(row) == b+786 for b,row in outcomes.items())
    assert max(map(max,outcomes.values())) == 1300
    return {"triples_checked": sum(map(len,outcomes.values())),
            "minimum_cut_by_B_in_tenths": minimum}


def main():
    if not __debug__:
        raise SystemExit("Run without Python optimization so all assertions execute.")
    schema()
    a2,b2 = r02()
    a4,b4 = r04()
    a9,b9 = r09()
    first = [r01(),a2,r03(),a4,r05(),r06(),r07(),r08(),a9,r10(),r11(),r12()]
    reports = [{f"R{i:02d}":v for i,v in enumerate(first,1)},{"R02":b2,"R04":b4,"R09":b9}]
    for k,report in enumerate(reports,1):
        name = f"witnesses-turn{k}.json"
        raw = json.dumps(report,ensure_ascii=False,indent=2)+"\n"
        path = ROOT / name
        if sys.argv[1:] == ["--create"] and not path.exists() and not (ROOT/"SHA256SUMS").exists():
            path.write_text(raw,encoding="utf-8")
        assert path.read_text(encoding="utf-8") == raw, name
    print("PASS 12 cases, 15 prompts, 60 unique turn-bound anchors and both witness sets")


if __name__ == "__main__":
    main()
