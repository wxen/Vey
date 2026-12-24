"""Check offline fixture structure and file integrity using the standard library."""
from collections import Counter
import hashlib
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent
EXPECTED = {"paired": ["image", "video"], "still": ["image"],
            "clip": ["video"], "text": []}
COUNTS = {"paired": 3, "still": 1, "clip": 1, "text": 1}


def check(value, label):
    if not value:
        raise ValueError(label)


def read(name, fields):
    data = json.loads((ROOT / name).read_text(encoding="utf-8"))
    check(set(data) == {"cases"} and isinstance(data["cases"], list), name)
    items = {}
    for obj in data["cases"]:
        check(set(obj) == set(fields.split()), name)
        ident = obj["id"]
        check(re.fullmatch("[a-z]{7}", ident) and ident not in items, ident)
        items[ident] = obj
    check(len(items) == 18, name)
    return items


def main():
    items = read("cases.json", "id language question")
    keys = read("key.json", "id expected condition anchors")
    check(items.keys() == keys.keys(), "Case and key IDs differ")
    seen, counts = set(), Counter()
    for ident, item in items.items():
        key, q = keys[ident], item["question"]
        check(isinstance(q, str) and q.strip() == q and q and q not in seen, ident)
        check(q.isprintable() and not re.search(r"https?://|www\.", q), ident)
        seen.add(q)
        kind = key["condition"]
        check(kind in EXPECTED and key["expected"] == EXPECTED[kind], ident)
        anchors = key["anchors"]
        check(isinstance(anchors, list) and len(anchors) == len(set(anchors)) == 3, ident)
        check(all(re.fullmatch(r"[a-z]+(?:[ -][a-z]+){0,5}", a) for a in anchors), ident)
        counts[item["language"], kind] += 1
    check(counts == {(lang, kind): n for lang in ("en", "zh", "ja")
                     for kind, n in COUNTS.items()}, "Unexpected coverage")
    files = ("README.md", "cases.json", "key.json", "validate.py")
    lines = [hashlib.sha256((ROOT / f).read_bytes()).hexdigest() + "  " + f for f in files]
    check((ROOT / "SHA256SUMS").read_text(encoding="ascii").splitlines() == lines,
          "Manifest mismatch")
    size = sum((ROOT / f).stat().st_size for f in (*files, "SHA256SUMS"))
    check(size < 1024 ** 2, "Fixture exceeds size limit")
    print(f"Verified 18 requests, 54 anchors, 3 languages, 4 conditions, {size} bytes.")


if __name__ == "__main__":
    main()
