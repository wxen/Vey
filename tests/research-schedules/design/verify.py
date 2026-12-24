"""Offline release and case checks. Never pass this file to either study arm."""
from collections import Counter
from fractions import Fraction as Q
from hashlib import sha256
from itertools import product
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent
FILES = ("README.md", "cases.json", "key.json", "verify.py")


def require(ok, context):
    if not ok:
        raise ValueError(context)


def unique(pairs):
    require(len(pairs) == len(dict(pairs)), "duplicate JSON field")
    return dict(pairs)


def read_cases(name):
    obj = json.loads((ROOT / name).read_text(encoding="utf-8"), object_pairs_hook=unique)
    require(set(obj) == {"cases"}, name)
    rows = obj["cases"]
    require([r["id"] for r in rows] == [f"P{i:02}" for i in range(1, 7)], name)
    return rows


def packet_checks(cases, keys):
    require(Counter(c["language"] for c in cases) == {"en": 2, "ja": 2, "zh": 2}, "languages")
    terms = {k["term"] for k in keys}
    require(len(terms) == 6, "unique search terms")
    axes = {"F": "fidelity", "S": "synthesis", "I": "initiative"}
    titles = set()
    for c, k in zip(cases, keys):
        cid = c["id"]
        require(set(c) == {"id", "language", "query", "notes"}, cid)
        require(set(k) == {"id", "term", "answer", "witnesses", "anchors"}, cid)
        require(k["answer"].strip() and 4 <= len(c["notes"]) <= 6, cid)
        names = [n["title"] for n in c["notes"]]
        require([w["title"] for w in k["witnesses"]] == names, cid + " witnesses")
        require(all(set(w) == {"title", "fact"} and w["fact"].strip()
                    for w in k["witnesses"]), cid + " witness fields")
        for s in [c["query"]] + [n["text"] for n in c["notes"]]:
            require({t for t in terms if t in s} == {k["term"]}, cid + " search isolation")
        for n in c["notes"]:
            title, body = n["title"], n["text"]
            require(set(n) == {"title", "text"} and 0 < len(title.strip()) <= 40, cid)
            require(title not in titles, cid + " duplicate title")
            titles.add(title)
            require(len(body.encode("utf-8")) <= 520, title + " bytes")
            require(1 <= len(re.findall(r"[.!?。！？]+", body)) <= 3, title + " sentences")
        require([a["id"] for a in k["anchors"]] == ["F1", "F2", "S1", "S2", "I1", "I2"], cid)
        covered = set()
        for a in k["anchors"]:
            require(set(a) == {"id", "axis", "test", "sources"}, cid)
            require(a["axis"] == axes[a["id"][0]] and a["test"].strip(), cid + " axis")
            require(a["sources"] and set(a["sources"]) <= set(names), cid + " sources")
            covered.update(a["sources"])
        require(covered == set(names), cid + " unused note")
    return len(titles)


def decision_checks(keys):
    # Independent transcription of the note facts, checked against answer markers.
    def markers(i, *items):
        require(all(str(x) in keys[i-1]["answer"] for x in items), f"P{i:02} answer markers")

    def rooms(ramp_end):
        candidates = [("Loft", 43, 176, 2200), ("Quay", 46, 174+22, max(2100, ramp_end))]
        return [n for n, seats, cost, end in candidates if seats >= 44 and cost <= 200 and end >= 2110]

    require(not rooms(2045) and rooms(2120) == ["Quay"] and Q(4,40) < Q(2,8), "P01")
    markers(1, rooms(2120)[0], 174+22, "21:20", "10%", "25%")

    plans = []
    for a, b in product(range(3), range(5)):
        qty, cost = 30*a + 20*b, 1400*a + 950*b + 300*(b > 0)
        if qty >= 90 and cost <= 4800:
            plans.append((qty, cost, a, b))
    require(plans == [(90, 4550, 1, 3)], "P02")
    markers(2, f"{plans[0][1]:,}", "第2稿", "6月5日", "6月6日")

    def stamp(arrival, windows):
        return next(max(arrival, start)+6 for start, end in windows if max(arrival, start)+6 <= end)

    bridge, tower = [(10, 25), (50, 75)], [(30, 50)]  # minutes from 14:00
    b = stamp(12, bridge)
    t = stamp(10, tower)
    first_bridge, first_tower = stamp(b+15, tower)+10, stamp(t+9, bridge)+12
    require((first_bridge, first_tower) == (49, 68) and first_bridge < 65 < first_tower, "P03")
    markers(3, "13:30", f"14:{first_bridge}", f"15:{first_tower-60:02}")

    marks = [
        (1400,"Sat","L","Ava Bo Cy Dee"), (1400,"Sat","P","Eli Flo Gus Hal Ivo"),
        (1400,"Sun","L","Kit May Gus Noa"), (1735,"Sat","P","Bo Eli Lio Noa"),
        (1800,"Sat","L","Hal"), (1801,"Sat","L","Flo Ava Cy")]
    raw, eligible = Counter(), {}
    for clock, day, choice, people in marks:
        for name in people.split():
            raw[choice] += 1
            if day == "Sat" and clock <= 1800 and name != "Lio":
                eligible[name] = choice
    require(raw == {"L":12, "P":9} and eligible.pop("Ivo") == "P", "P04 raw")
    require(Counter(eligible.values()) == {"L":4, "P":5}, "P04 eligible")
    markers(4, "Paper Press", "Ivo", "18:00", "18:01")

    frames = {31:(18,1020,"V"), 32:(18,1310,"H"), 33:(17,1500,"H")}
    names = {31:"朝", 32:"昼", 33:"夕"}
    names[31], names[32] = names[32], names[31]
    chosen = [n for n,(day,_,orient) in frames.items() if day == 18 and orient == "H"]
    require(chosen == [32] and frames[32][1] > 1200 and 12 > 10 and Q(12,30) < Q(10,16), "P05")
    markers(5, f"「{names[32]}」（原版32）", "C「池の西に黄色い花」")

    blue, orange = [20*thin + 80*thick for thin, thick in
                    [(Q(2,100), Q(2,10)), (Q(1,20), Q(6,100))]]
    require(blue > 8 >= orange and 4 < 7, "P06")
    markers(6, float(blue), float(orange), "80页", "橙机")


def main():
    require(sys.version_info >= (3,10), "Python 3.10+ required")
    lock = (ROOT / "SHA256SUMS").read_bytes()
    expected = "".join(f"{sha256((ROOT / n).read_bytes()).hexdigest()}  {n}\n" for n in FILES)
    require(lock == expected.encode("ascii"), "SHA256SUMS mismatch")
    cases, keys = read_cases("cases.json"), read_cases("key.json")
    count = packet_checks(cases, keys)
    decision_checks(keys)
    print(f"PASS: 6 cases, {count} notes, 36 anchors, 6 independent decision checks")
    print("SHA256SUMS digest:", sha256(lock).hexdigest())


if __name__ == "__main__":
    main()
