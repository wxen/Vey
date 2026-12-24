#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Offline checks for the task schema and exact decision witnesses. Python 3.10+."""
from collections import Counter, deque
from fractions import Fraction as F
from hashlib import sha256
from heapq import heappop, heappush
from itertools import permutations, product
import csv
import json
from math import isqrt, prod
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent


def load(name):
    return json.loads((ROOT / name).read_text(encoding="utf-8"))


def structure():
    tasks, key = load("cases.json")["cases"], load("key.json")["cases"]
    assert [row["id"] for row in tasks] == [f"D{i:02d}" for i in range(1, 13)]
    assert len(key) == len(tasks)
    categories, dimensions, prompts = Counter(), Counter(), set()
    by_language, anchors = Counter(), []
    for task, guide in zip(tasks, key):
        assert set(task) == {"id", "language", "turns"}
        assert set(guide) == {"id", "decision", "answer", "anchors"}
        assert task["id"] == guide["id"] and guide["answer"].strip()
        [prompt] = task["turns"]
        assert prompt and prompt.strip() == prompt and len(prompt.encode("utf-8")) < 900
        assert prompt not in prompts
        prompts.add(prompt)
        categories[task["language"], guide["decision"]] += 1
        assert len(guide["anchors"]) == 5
        assert {tag for tag, _ in guide["anchors"]} == {"U", "I", "C"}
        for i, (tag, criterion) in enumerate(guide["anchors"], 1):
            assert criterion.strip()
            dimensions[tag] += 1
            by_language[task["language"],tag] += 1
            anchors.append((task["id"], f'{task["id"]}.{i}', tag))
    for language in ("zh", "en", "ja"):
        assert categories[language, "contingent"] == 1
        assert categories[language, "decisive"] == 1
        assert categories[language, "determinate"] == 2
        assert sorted(by_language[language, tag] for tag in "UIC") == [6, 7, 7]
    with (ROOT / "scorecard.tsv").open(encoding="utf-8") as f:
        sheet = list(csv.DictReader(f, delimiter="\t"))
    assert [(row["case"],row["anchor"],row["dimension"]) for row in sheet] == anchors
    assert all(not row[name] for row in sheet for name in
               ("masked_reply", "rater", "binary_point", "evidence_or_missing_reason"))
    assert dimensions == {"U": 20, "I": 20, "C": 20}
    return {"cases": len(tasks), "anchors": dict(dimensions),
            "longest_utf8": max(len(s.encode("utf-8")) for s in prompts)}


def d01():
    # Minimize the surface path by unfolding the two vertical planes.
    straight2 = 90**2 + 120**2 + 200**2
    wall2 = (90 + 120)**2 + 200**2
    fits = [[length for length in (260, 300) if (length - 10)**2 == d]
            for d in (straight2, wall2)]
    assert fits == [[260], [300]]
    rise = F(90 * 200, 90 + 120)
    full = isqrt(wall2)
    assert rise == F(600, 7) and full**2 == wall2
    # Both parts meet the lower bound from the triangle inequality.
    assert 90**2 + rise**2 == (F(90, 210)*full)**2
    assert 120**2 + (200 - rise)**2 == (F(120, 210)*full)**2
    return {"straight_and_wall_cm": fits, "corner_rise_cm": str(rise)}


def d02():
    # The two max operations are affine between their release and cover
    # breakpoints. Endpoint comparisons cover continuous arrivals as well.
    choices = {"draft": (6, 9, 5), "layout": (14, 4, 5), "export": (14, 9, 2)}
    knots = {16, 24}
    for draft, layout, _ in choices.values():
        knots.update(t for t in (draft + 6, 24 - layout) if 16 <= t <= 24)
    finishes = {}
    for t in sorted(knots):
        result = {job: max(24, max(draft + 6, t) + layout) + export
                  for job, (draft, layout, export) in choices.items()}
        assert result["layout"] < min(result["draft"], result["export"])
        finishes[str(t)] = result
    assert [x["layout"] for x in finishes.values()] == [29, 29, 33]
    return {"minutes_from_start_at_knots": finishes}


def d03():
    solutions = []
    for k, b, w in product(range(16), range(26), range(26)):
        # Multipliers use 10 mL units. No pure addition can exceed the final volume.
        remaining = 150 - k*10
        blue = F(120, 150)*remaining + 10*b
        white = F(30, 150)*remaining + 10*w
        if blue + white == 250 and blue*3 == white*2:
            solutions.append([10*k, 10*b, 10*w])
    assert min(solutions) == [50, 20, 130]
    return {"minimum_withdraw_blue_white_ml": min(solutions),
            "withdrawals_below_optimum_checked_ml": [0, 10, 20, 30, 40]}


def d04():
    # Track exactly where all original classes end up. This BFS permits
    # even irreversible bad merges and does not assume a lower bound.
    labels, target = "ABCDEF", "BADECA"
    actions = [(x, y) for x in labels for y in labels if x != y]
    queue, distance = deque([labels]), {labels: 0}
    while queue:
        current = queue.popleft()
        if current == target:
            break
        for x, y in actions:
            nxt = current.replace(x, y)
            if nxt not in distance:
                distance[nxt] = distance[current] + 1
                queue.append(nxt)
    plan = ["BF", "AB", "FA", "CF", "EC", "DE", "FD"]
    trace = [labels]
    for x, y in plan:
        trace.append(trace[-1].replace(x, y))
    assert trace[-1] == target and distance[target] == len(plan) == 7
    return {"shortest": distance[target], "moves": plan, "states": trace}


def d05():
    cycle = [True, True, False, True, False, False]
    def opened(start, day):
        return cycle[(start + day - 1) % 6]
    starts = [p for p in range(6) if opened(p, 1)]
    assert [p+1 for p in starts] == [1, 2, 4]
    def options(positions):
        return [d for d in (10, 12) if all(opened(p, d) for p in positions)]
    assert not options(starts)
    choices = {}
    for day in (2, 3, 5):
        choices[str(day)] = {
            name: options([p for p in starts if opened(p, day) == status])
            for name, status in [("open", True), ("closed", False)]
        }
    assert [d for d in choices if all(choices[d].values())] == ["3"]
    assert choices["3"] == {"open": [12], "closed": [10]}
    return {"viable_dates_after_check": choices}


def d06():
    roles = ("司会", "受付", "案内", "撮影", "照明", "音響")
    pool = {
        "アキ": ("司会", "撮影"), "ユイ": ("照明", "音響", "司会"), "ケン": ("案内", "撮影"),
        "ミオ": ("受付", "案内"), "カイ": ("音響", "照明"), "ハル": ("受付", "案内"),
    }
    results = {}
    for yes in (False, True):
        allowed = dict(pool)
        if yes:
            allowed["ハル"] = ("撮影",)
        possible = [dict(zip(allowed, p)) for p in permutations(roles)
                    if all(role in allowed[name] for name, role in zip(allowed, p))]
        assert len(possible) == (2 if yes else 4)
        assert all(solution["アキ"] == "司会" for solution in possible)
        witness = {"アキ":"司会", "ユイ":"照明", "カイ":"音響", "ミオ":"受付",
                   "ケン":"案内" if yes else "撮影", "ハル":"撮影" if yes else "案内"}
        assert witness in possible
        results["yes" if yes else "no"] = {"valid_rosters":len(possible), "one":witness}
    return results


def d07():
    # Nothing changes the order except at these four known values. Between
    # consecutive knots the trimmed mean is affine, so there is no interior extreme.
    knots = [10, 16, 18, 20, 24, 30]
    values = {}
    for x in knots:
        trimmed = sorted([16, 18, 20, 24, x])[1:-1]
        required = F(sum(trimmed), 3) * F(115, 100)
        values[str(x)] = required
        assert min(setting for setting in (20, 24, 28) if setting >= required) == 24
    assert (min(values.values()), max(values.values())) == (F(207, 10), F(713, 30))
    return {"required_seconds_at_knots": {k:str(v) for k,v in values.items()}, "setting":24}


def d08():
    t1, t2, raw1, raw2 = 120, 720, 133, 763
    slope = F(raw2-raw1, t2-t1)
    intercept = raw1 - slope*t1
    def raw(t):
        return intercept + slope*t
    def edited(t):
        r = raw(t)
        if 301 <= r < 364:
            return None
        return r if r < 301 else r - 63
    assert raw(t1) == raw1 and raw(t2) == raw2
    assert slope == F(21,20) and intercept == 7
    assert (raw(280), raw(340)) == (301,364)
    assert edited(280) is None and edited(340) == 301
    assert raw(300) == 322 and edited(300) is None
    assert raw(600) == 637 and edited(600) == 574
    # The two strictly increasing branches have disjoint edited ranges.
    assert [t for t in range(721) if edited(t) == 574] == [600]
    return {"raw_rate":str(slope), "wall_seconds_missing_half_open":[280,340],
            "raw_recovery_seconds":322, "wall_cue_seconds_after_1500":600}


def d09():
    matches = [("青",3,"白",0), ("白",6,"赤",1), ("赤",2,"青",1)]
    def table(teams):
        result = {name: [0,0,0] for name in teams}
        for a,x,b,y in matches:
            if a not in teams or b not in teams:
                continue
            for name, scored, conceded in ((a,x,y),(b,y,x)):
                result[name][0] += int(scored > conceded)
                result[name][1] += scored - conceded
                result[name][2] += scored
        return result
    full = table(["青","白","赤"])
    assert full == {"青":[1,2,4], "白":[1,2,6], "赤":[1,-4,3]}
    tied = [k for k,v in full.items() if v[1] == max(x[1] for x in full.values())]
    pair = table(tied)
    assert max(tied, key=lambda x: full[x][2]) == "白"
    assert max(tied, key=lambda x: pair[x][1]) == "青"
    return {"full_wins_difference_goals":full, "reduced":pair}


def d10():
    costs = dict(zip(("AB","AC","AD","BC","BD","CD"), (1,3,6,5,3,8)))
    edges = list(costs)
    def step(a,b):
        edge = "".join(sorted((a,b)))
        return 1 << edges.index(edge), costs[edge]
    # Dijkstra on (current zone, traversed corridors). Repeated edges are allowed.
    all_seen = (1 << len(edges)) - 1
    queue, best = [(0, "A", 0)], {("A",0):0}
    while queue:
        time, here, seen = heappop(queue)
        if time != best[here,seen]:
            continue
        if here == "A" and seen == all_seen:
            break
        for there in "ABCD":
            if here == there:
                continue
            bit, cost = step(here, there)
            state = there, seen | bit
            if time + cost < best.get(state, float("inf")):
                best[state] = time + cost
                heappush(queue, (time + cost, *state))
    route = "ABDCADBCA"
    mask = duration = 0
    for a,b in zip(route, route[1:]):
        bit, extra = step(a,b)
        mask |= bit
        duration += extra
    assert mask == all_seen and route[0] == route[-1] == "A"
    assert sum(costs.values()) == 26 and duration == best["A",all_seen] == 32
    return {"minimum_minutes":duration, "one_optimal_route":route}


def d11():
    rates = [F(n,100) for n in (20,60,40,70)]
    winners = {}
    for choice in ("unchanged","A","B","C","D"):
        probs = rates.copy()
        if choice != "unchanged":
            probs["ABCD".index(choice)] = F(1)
        mass = won = F(0)
        for outcome in product((False,True),repeat=4):
            p = prod(q if passed else 1-q for q,passed in zip(probs,outcome))
            mass += p
            if any(a and b for a,b in zip(outcome,outcome[1:])):
                won += p
        assert mass == 1 and (500*won).denominator == 1
        winners[choice] = int(500*won)
    assert winners == {"unchanged":212,"A":356,"B":260,"C":440,"D":236}
    assert winners["C"] - winners["unchanged"] == 228
    return {"expected_winners_per_500":winners}


def d12():
    # At external contact, the center's forward tangential motion must be
    # cancelled by rotation at the inward radius. Angles increase CCW.
    R, r = 9, 3
    factor = F(R+r,r)
    # Angle of the arrow measured CCW from the rightward horizontal is
    # 90 + factor*theta. Roots are exact fractions of a degree.
    positions = [(360*k-90)/factor for k in range(1,5)]
    assert factor == 4 and positions[0] == F(135,2)
    assert (90 + factor*90) % 360 == 90
    assert all((90 + factor*t) % 360 == 0 for t in positions)
    assert positions[0]/360 == F(3,16)
    return {"ccw_spin_factor":str(factor), "rightward_orbit_degrees":list(map(str,positions)),
            "at_90_degrees":"up"}


def main():
    if not __debug__:
        raise SystemExit("Assertions must be enabled.")
    report = {"schema":structure()}
    for i, check in enumerate((d01,d02,d03,d04,d05,d06,d07,d08,d09,d10,d11,d12),1):
        report[f"D{i:02d}"] = check()
    wire = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if sys.argv[1:] == ["--json"]:
        sys.stdout.buffer.write(wire.encode("utf-8"))
        return
    if sys.argv[1:]:
        raise SystemExit("Run without arguments or with --json.")
    assert (ROOT / "witnesses.json").read_bytes() == wire.encode("utf-8")
    expected = {}
    for line in (ROOT / "SHA256SUMS").read_text().splitlines():
        digest, file = line.split("  ",1)
        assert Path(file).name == file and file not in expected
        expected[file] = digest
    assert set(expected) == {"README.md", "key.json", "cases.json", "verify.py", "witnesses.json", "scorecard.tsv"}
    for name, wanted in expected.items():
        assert sha256((ROOT / name).read_bytes()).hexdigest() == wanted, name
    print("PASS 12 cases, 60 anchors, 20 per dimension, 12 numerical witnesses and frozen source digests")


if __name__ == "__main__":
    main()
