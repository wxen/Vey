"""Independent finite checks of the fixed synthetic tasks, using only Python 3.10+.

Run without -O. This script never opens a response, contacts a provider or grades prose.
It prints a reproducible JSON report. The program uses an explicit model of each prompt.
"""
from collections import Counter, deque
from fractions import Fraction
from hashlib import sha256
from itertools import combinations_with_replacement, permutations, product
from math import sqrt
from pathlib import Path
import json
import re

if not __debug__:
    raise RuntimeError("Assertion checks must remain enabled")

ROOT = Path(__file__).resolve().parent
EXPECTED_CASES = "a51f437adbd59b0fd21dc43e593296fa4f187f7fec32a30e86ac6da726f73571"
raw = (ROOT / "cases.json").read_bytes()
assert sha256(raw).hexdigest() == EXPECTED_CASES
data = json.loads(raw)
grade = json.loads((ROOT / "rubric.json").read_text(encoding="utf-8"))
assert set(data) == {"cases"} and len(data["cases"]) == len(grade["cases"]) == 8
cases = {item["id"]: item for item in data["cases"]}
rubric = {item["id"]: item for item in grade["cases"]}
ids = [f"T{n:02d}" for n in range(1, 9)]
assert list(cases) == ids == list(rubric)
assert Counter(c["language"] for c in cases.values()) == {"zh":3,"en":3,"ja":2}
assert [i for i in ids if len(cases[i]["turns"]) == 2] == ["T02", "T05"]
assert [i for i in ids if "compact" in rubric[i]] == ["T03", "T07"]
for i in ids:
    assert set(cases[i]) == {"id","language","turns"}
    turns = cases[i]["turns"]
    assert 1 <= len(turns) <= 2 and all(s and s == s.strip() for s in turns)
    assert len(rubric[i]["anchors"]) == grade["points_per_case"] == 4
    assert [a["id"] for a in rubric[i]["anchors"]] == [i+"."+x for x in "abcd"]
    assert all(a["dimension"] in grade["dimensions"] for a in rubric[i]["anchors"])
    assert Counter(a["turn"] for a in rubric[i]["anchors"]) == ({1:4} if len(turns) == 1 else {1:2, 2:2})
assert len(set(q for c in cases.values() for q in c["turns"])) == 10
report = {"cases_sha256":EXPECTED_CASES, "tasks":len(ids), "turns":10, "anchors":32}

# T01. Treat each stable hookup as one Boolean. Do not assume independent component failures.
hookups = ["".join(t) for t in product("AB", "12", "XY")]
observed = {"A1X":False, "B2X":True, "A2Y":True}
untried = sorted(set(hookups) - set(observed))
worlds = [dict(zip(hookups, row)) for row in product([False,True], repeat=8)]
consistent = [w for w in worlds if all(w[k] == v for k,v in observed.items())]
determining = [test for test in untried if all(
    len({w["A2X"] for w in consistent if w[test] == r}) == 1 for r in [False, True])]
bad_one = sum(all(not w[k] for k in hookups if "1" in k) for w in consistent)
assert len(consistent) == 32 and determining == ["A2X"] and 0 < bad_one < len(consistent)
assert any([k for k in hookups if not w[k]] == ["A1X"] for w in consistent)
report["T01"] = {"stable_tables":len(consistent), "all_cable_1_fail":bad_one,
    "single_checks_determining_A2X":determining, "fallback_B2X":observed["B2X"]}

# T02. Breadth-first distances are independent of the inversion proof used by the rubric.
start = re.search(r"[A-E]{5}",cases["T02"]["turns"][0]).group()
dist = {start:0}
queue = deque([start])
while queue:
    old = queue.popleft()
    for j in range(len(start)-1):
        new = old[:j]+old[j+1]+old[j]+old[j+2:]
        if new not in dist:
            dist[new] = dist[old]+1
            queue.append(new)
assert len(dist) == 120
for perm in permutations(start):
    order = "".join(perm)
    pairs = sum(start.index(a) > start.index(b) for j,a in enumerate(order) for b in order[j+1:])
    assert dist[order] == pairs
common = {s:d for s,d in dist.items() if s.endswith("C") and s.index("A") < s.index("D")}
first = {s:d for s,d in common.items() if "EB" in s}
second = {s:d for s,d in common.items() if "DB" in s and s.index("E") < s.index("A")}
assert first == {"ADEBC":6, "AEBDC":6, "EBADC":8} and second == {"EADBC":8}
report["T02"] = {"permutations":len(dist),"first":first,"corrected":second,"feasible_at_seven":min(second.values())<=7}

# T03. Mutate a list, then independently map destination positions back to the input.
origin = re.search("[A-H]{8}",cases["T03"]["turns"][0]).group()
cards = list(origin)
cards[1:6] = reversed(cards[1:6])
stages = ["".join(cards)]
for _ in range(2):
    cards.insert(0,cards.pop())
stages.append("".join(cards))
picked = [cards.pop(i) for i in [7,5,3,1]]
cards = picked[::-1]+cards
stages.append("".join(cards))
def original_index(dest):
    previous = 2*dest+1 if dest < 4 else 2*(dest-4)
    earlier = (previous-2) % 8
    return 6-earlier if 1 <= earlier <= 5 else earlier
assert "".join(origin[original_index(p)] for p in range(8)) == stages[-1]
answer = cards[0]+cards[-1]+cards[cards.index("A")+1]+cards[cards.index("D")-1]
assert answer == rubric["T03"]["compact"]
report["T03"] = {"stages":stages,"requested":answer}

# T04. Enumerate each multiset of seven cards over the eight property masks.
profiles = 0
minimum = [8]*8
for box in combinations_with_replacement(range(8),7):
    profiles += 1
    images,guides,water = [sum(bool(card & bit) for card in box) for bit in [1,2,4]]
    if water < 5:
        continue
    for k in range(min(images,guides)+1):
        minimum[k] = min(minimum[k],box.count(7))
# Recheck all labelled boxes meeting the waterproofing quota with bit sets of seven cards.
labelled = 0
at_quota = [8]*8
for waterproof in range(128):
    if waterproof.bit_count() < 5:
        continue
    for image,guide in product(range(128),repeat=2):
        labelled += 1
        k = min(image.bit_count(),guide.bit_count())
        at_quota[k] = min(at_quota[k],(image & guide & waterproof).bit_count())
assert minimum == [min(at_quota[k:]) for k in range(8)] == [0,0,0,0,0,1,3,5]
assert profiles == 3432 and labelled == 475136
for k,p,q,r in [(4,"1234","1567","23456"),(5,"12345","12367","34567")]:
    assert len(set(p)) >= k and len(set(q)) >= k and len(set(r)) >= 5
    assert len(set(p)&set(q)&set(r)) == minimum[k]
report["T04"] = {"unordered_boxes":profiles,"labelled_boxes_waterproof_at_least_five":labelled,
    "min_triples_by_common_quota_0_to_7":minimum,"first_quota_guaranteeing_two":next(k for k,n in enumerate(minimum) if n>=2)}

# T05. Parse the cells and apply the stated correction before computing regret.
p1,p2 = cases["T05"]["turns"]
matches = re.findall(r"([ABC]) (\d+)/(\d+)/(\d+) in (\d+) minutes",p1)
assert len(matches)==3
scores = {name:list(map(int,cells)) for name,*cells,_ in matches}
times = {row[0]:int(row[-1]) for row in matches}
def evaluate(rows):
    floors = {k:min(v) for k,v in rows.items()}
    best = list(map(max,zip(*rows.values())))
    worst = {k:max(rival[i]-v[i] for rival in rows.values() for i in range(3)) for k,v in rows.items()}
    assert worst == {k:max(b-x for b,x in zip(best,v)) for k,v in rows.items()}
    return {"maxima":best,"floors":floors,"worst_shortfalls":worst,
        "floor_pick":min(rows,key=lambda k:(-floors[k],times[k])),
        "regret_pick":min(rows,key=lambda k:(worst[k],times[k]))}
initial = evaluate(scores)
key,new,col,old = re.search(r"([ABC]) scores (\d+) on ([XYZ]), not (\d+)",p2).groups()
column = "XYZ".index(col)
assert scores[key][column] == int(old)
scores[key][column] = int(new)
revised = evaluate(scores)
assert (initial["floor_pick"],initial["regret_pick"],revised["regret_pick"]) == ("A","B","C")
assert tuple(initial["worst_shortfalls"].values()) == (5,4,5)
assert tuple(revised["worst_shortfalls"].values()) == (2,4,2)
report["T05"] = {"first":initial,"corrected":revised}

# T06. Both single-priority completions coincide on two tickets and differ only on one.
tickets = {"甲":{"star","line"},"乙":set(),"丙":{"star"}}
bins = {"star":"blue","line":"white"}
policies = [{name:next((bins[m] for m in order if m in marks),"yellow")
    for name,marks in tickets.items()} for order in permutations(bins)]
options = {name:sorted({p[name] for p in policies}) for name in tickets}
assert options == {"甲":["blue","white"],"乙":["yellow"],"丙":["blue"]}
report["T06"] = {"witness_policies":policies,"options":options}

# T07. Generate all 256 boards. No contrapositives or forced picks are built into enumeration.
letters = "ABCDEFGH"
boards = []
for bits in product([False,True],repeat=8):
    a,b,c,d,e,f,g,h = bits
    if sum(bits) != 4 or a != g or e == f:
        continue
    if (g and not d) or (d and not h) or (b and c):
        continue
    boards.append("".join(letter for letter,used in zip(letters,bits) if used))
assert len(boards) == 4
counts = [sum(c in board for board in boards) for c in letters]
labels = "".join("Y" if n == len(boards) else "N" if not n else "V" for n in counts)
assert labels == rubric["T07"]["compact"]
report["T07"] = {"legal_boards":sorted(boards),"selected_counts":counts,"statuses":labels}

# T08. Compute maximum uniform scale for both axis orientations using exact fractions.
message = cases["T08"]["turns"][0]
targets = re.findall(r"[甲乙]组是.、(.)",message)
sizes = [tuple(map(int,p)) for p in re.findall(r"(\d+)×(\d+)",message)]
art,sheet = sizes
fit = [min(Fraction(x,y) for x,y in zip(sheet,side)) for side in [art,art[::-1]]]
assert targets == ["帆","鸟"] and max(fit) == Fraction(8,5)
assert max(fit)**2 > 2 and 4*art[0]*art[1] > sheet[0]*sheet[1]
report["T08"] = {"targets":targets,"linear_double":[2*n for n in art],
    "area_double_rounded":[round(sqrt(2)*n,2) for n in art],
    "max_aligned_scale":str(max(fit)),"max_aligned_size":[str(max(fit)*n) for n in art]}
print(json.dumps(report,ensure_ascii=False,sort_keys=True,indent=2))
