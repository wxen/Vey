"""Reproduce all paired scores, agreement and review sensitivity from visible-answer judgments."""
from hashlib import sha256
from pathlib import Path
import json

root = Path(__file__).resolve().parent
data = json.loads((root / "ratings.json").read_bytes())
manifest = root / "manifest.sha256"
if not __debug__:
    raise RuntimeError("Run without -O so the trial assertions remain enabled")
assert sha256(manifest.read_bytes()).hexdigest() == data["designSHA256"]
for row in manifest.read_text().splitlines():
    digest, filename = row.split("  ", maxsplit=1)
    assert sha256((root / filename).read_bytes()).hexdigest() == digest

tasks = {c["id"]: len(c["turns"]) for c in json.loads((root / "cases.json").read_bytes())["cases"]}
grades = {}
contested, points = 0, 0
for r in data["results"]:
    key = r["arm"], r["case"]
    assert key not in grades and r["arm"] in data["arms"] and tasks[r["case"]] == r["turns"]
    a, b, t = r["review1"], r["review2"], r["adjudication"]
    assert sorted(a) == sorted(b) == list("abcd")
    assert set(t) == {k for k in a if a[k] != b[k]}
    contested += len(t)
    points += len(a)
    assert all(v in (0, 1) for d in (a, b, t) for v in d.values())
    assert r["deduction"] == 0 or (r["deduction"] == 1 and r["case"] in ("T03", "T07"))
    grades[key] = [max(0, sum(rating.values()) - r["deduction"]) for rating in (a | t, a, b)]
missing = {(r["arm"], r["case"]) for r in data["missing"]}
assert missing.isdisjoint(grades)
assert set(grades) | missing == {(a, c) for a in data["arms"] for c in tasks}
for client, control in [("sonnet", "official"), ("astra", "guest")]:
    ids = [c for c in tasks if (client, c) in grades and (control, c) in grades]
    print(client, control, "coverage", len(ids), "/", len(tasks))
    for index, key in enumerate(["adjudicated", "review1", "review2"]):
        rows = [(c, grades[client, c][index], grades[control, c][index]) for c in ids]
        scores = [a - b for _, a, b in rows]
        if not index:
            for c, a, b in rows:
                print(c, a, b, f"{a-b:+d}")
        print(key, sum(r[1] for r in rows), sum(r[2] for r in rows), "out of", len(rows) * 4,
              "higher/equal/lower", *(sum(1 for x in scores if (x > 0) - (x < 0) == i) for i in (1, 0, -1)),
              "mean difference", round(sum(scores) / len(rows), 3))
print("Independent agreements", points - contested, "of", points)
