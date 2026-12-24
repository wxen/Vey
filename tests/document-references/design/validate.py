#!/usr/bin/env python3
"""Validate the fixture locally. No candidate answers or model outputs are read."""
from collections import Counter
from itertools import product
from pathlib import Path
import hashlib
import json
import re

ROOT = Path(__file__).resolve().parent
FAMILIES = ("full", "mixed", "different", "later")
LANGUAGES = ("en", "zh", "ja")


def require(condition, detail):
    if not condition:
        raise ValueError(detail)


def unique_fields(pairs):
    require(len(dict(pairs)) == len(pairs), "Duplicate JSON field")
    return dict(pairs)


def records(filename, fields):
    obj = json.loads((ROOT / filename).read_text(encoding="utf-8"),
                     object_pairs_hook=unique_fields)
    require(set(obj) == {"cases"} and isinstance(obj["cases"], list), filename)
    indexed = {}
    for entry in obj["cases"]:
        require(set(entry) == set(fields.split()), filename)
        case_id = entry["id"]
        require(re.fullmatch("[a-z]{4}", case_id) and case_id not in indexed, case_id)
        indexed[case_id] = entry
    require(len(indexed) == len(FAMILIES) * len(LANGUAGES), filename)
    return indexed


def display_text(s):
    return isinstance(s, str) and s and s == s.strip() and s.replace("　", " ").isprintable()


def inspect_case(case):
    tag = case["id"]
    language, q = case["language"], case["question"]
    require(language in LANGUAGES and display_text(q), tag)
    require({"zh": "半角数字", "ja": "半角数字", "en": "ASCII digits"}[language] in q, tag)
    require(q.count("UNKNOWN") == 1, tag)
    docs = {}
    for d in case["documents"]:
        require(set(d) == {"id", "title", "body"}, tag)
        label = d["id"]
        require(re.fullmatch("[a-z]{3}", label) and label not in docs, tag)
        require(display_text(d["title"]) and display_text(d["body"]), label)
        require(200 <= len(d["body"].encode("utf-8")) <= 650, label)
        docs[label] = d
    require(len({doc["title"] for doc in docs.values()}) == len(docs), tag)
    groups, queries, repeated = [], [], []
    for batch in case["batches"]:
        require(isinstance(batch, list) and batch, tag)
        results, seen = [], set()
        for call in batch:
            require(set(call) == {"query", "ids"}, tag)
            require(display_text(call["query"]), tag)
            queries.append(call["query"])
            ids = call["ids"]
            require(isinstance(ids, list) and 1 <= len(ids) <= 3, tag)
            require(len(ids) == len(set(ids)) and set(ids) <= docs.keys(), tag)
            repeated.append(len(seen.intersection(ids)))
            seen.update(ids)
            results.append(tuple(ids))
        groups.append(results)
    require(len(queries) == len(set(queries)), tag)
    for text in queries + [q]:
        require(not any(ch.isdigit() for ch in text), tag)
        reserved = (tag, *docs, *FAMILIES, "expected", "condition", "batch", "key")
        require(not re.search(r"\b(?:" + "|".join(reserved) + r")\b", text), tag)
    order = [x for group in groups for result in group for x in result]
    require(set(order) == set(docs), tag)
    body_counts = Counter(doc["body"] for doc in docs.values())
    same_text = sum(n - 1 for n in body_counts.values())
    overlap = len(order) - len(docs)
    if len(groups) == 2:
        first, second = groups
        require(len(first) == 1 and len(second) == 2 and first[0] == second[0], tag)
        require(len(first[0]) == 1 and not set(second[1]).intersection(first[0]), tag)
        require(overlap == 1 and not sum(repeated) and not same_text, tag)
        family = "later"
    else:
        require(len(groups) == 1 and len(groups[0]) >= 2, tag)
        group = groups[0]
        if same_text:
            require(same_text == 1 and overlap == 0, tag)
            family = "different"
        elif all(len(result) == 1 for result in group):
            require(overlap == 1 and len(docs) >= 2 and sum(repeated) == 1, tag)
            family = "full"
        else:
            require(len(group) == 2 and all(2 <= len(r) <= 3 for r in group), tag)
            require(repeated == [0, 1] and overlap == 1, tag)
            family = "mixed"
    return family, [docs[i] for i in dict.fromkeys(order)]


def number(pattern, text):
    hits = re.findall(pattern, text)
    require(len(hits) == 1, pattern)
    return int(hits[0])


def possible(values):
    results = set(values)
    require(bool(results), "Inconsistent bounds")
    return next(iter(results)) if len(results) == 1 else "UNKNOWN"


def derive(case, family, docs):
    # Work from the ranked search results, independent of the inventory's order.
    kind = family, case["language"]
    text = "\n".join(d["body"] for d in docs)
    if kind == ("full", "en"):
        return number(r"confirmed order is (\d+)", text) - number(r"set out (\d+)", text)
    if kind == ("full", "zh"):
        return number(r"实际出勤 (\d+) 人", text) * number(r"每人 (\d+) 元", text)
    if kind == ("full", "ja"):
        capacity = number(r"合計 (\d+) 席", text)
        bookings = number(r"申込は (\d+) 件", text)
        require("一人から四人まで" in text and "受付件数だけ" in text, kind)
        return possible(capacity - persons
                        for persons in range(bookings, min(capacity, 4 * bookings) + 1))
    if kind == ("mixed", "en"):
        require("packing tickets" in case["batches"][0][0]["query"], kind)
        return number(r"dial showed (\d+) kg", docs[0]["body"]) - number(r"subtract (\d+) kg", text)
    if kind == ("mixed", "zh"):
        require("取代此前的预算草案" in text, kind)
        return number(r"场租总额为 (\d+) 元", text) - number(r"预付的场租 (\d+) 元", text)
    if kind == ("mixed", "ja"):
        morning, = [d["body"] for d in docs if "朝便の受領票" in d["title"]]
        return number(r"紙袋は (\d+) 枚", morning) // number(r"一箱に (\d+) 枚", text)
    if kind == ("different", "en"):
        desks = {d["title"].split(" · ")[1]: number(r"accepted (\d+) sealed", d["body"])
                 for d in docs if d["title"].endswith("Signed return")}
        require(len(desks) == 2, kind)
        return sum(desks.values()) * number(r"earns (\d+) credits", text)
    if kind == ("different", "zh"):
        votes = {d["title"].split("｜")[-1]: number(r"每张票定价 (\d+) 元", d["body"])
                 for d in docs if d["title"].startswith("栈桥专场票价建议")}
        require("至少有两个不同评议组" in text and len(votes) == 3, kind)
        return possible(p for p, n in Counter(votes.values()).items() if n >= 2)
    if kind == ("different", "ja"):
        rates = dict(re.findall(r"(\w{2}回収所)では (\d+) 円", text))
        receipts = {d["title"].split("　")[-1].split("の受領票")[0]:
                    number(r"良品は (\d+) 個", d["body"]) for d in docs if "受領票" in d["title"]}
        require(rates.keys() == receipts.keys() and len(rates) == 2, kind)
        return sum(int(rates[name]) * n for name, n in receipts.items())
    if kind == ("later", "en"):
        start, stop = [int(h) * 60 + int(m) for h, m in re.findall(r"(\d\d):(\d\d)", text)]
        return stop - start - number(r"stopped for (\d+) minutes", text)
    if kind == ("later", "zh"):
        stock = number(r"合格杯 (\d+) 只", text)
        samples = number(r"展示样杯 (\d+) 只", text)
        shipped = number(r"共 (\d+) 只陶杯", text)
        require("既有合格杯，也有带釉斑的展示样杯" in text and "只登记了总数" in text, kind)
        return possible(stock - n for n in range(1, min(stock, shipped - 1) + 1)
                        if 1 <= shipped - n <= samples)
    if kind == ("later", "ja"):
        return number(r"売上は (\d+) 円", text) - number(r"会場費を (\d+) 円で確定", text)
    raise ValueError(kind)


def main():
    cases = records("cases.json", "id language question documents batches")
    keys = records("key.json", "id expected condition explanation")
    require(cases.keys() == keys.keys(), "Unmatched case IDs")
    coverage = Counter()
    sizes = []
    all_ids = set()
    for label, case in cases.items():
        family, docs = inspect_case(case)
        ids = {d["id"] for d in docs}
        require(all_ids.isdisjoint(ids), label)
        all_ids.update(ids)
        sizes.extend(len(d["body"].encode("utf-8")) for d in docs)
        coverage[family, case["language"]] += 1
        key = keys[label]
        require(display_text(key["explanation"]) and key["condition"] == family, label)
        require(re.fullmatch(r"(?:0|[1-9][0-9]*|UNKNOWN)", key["expected"]), label)
        require(str(derive(case, family, docs)) == key["expected"], label)
    require(coverage == Counter(product(FAMILIES, LANGUAGES)), "Family/language coverage")
    print(f"Verified {len(cases)} cases, {len(sizes)} documents, "
          f"{min(sizes)}–{max(sizes)} bytes per passage.")
    manifest = (ROOT / "SHA256SUMS").read_text(encoding="ascii").splitlines()
    files = ("README.md", "cases.json", "key.json", "validate.py")
    require(manifest == [hashlib.sha256((ROOT / f).read_bytes()).hexdigest() + "  " + f
                         for f in files], "Manifest mismatch")
    print("Verified SHA256SUMS.")


if __name__ == "__main__":
    main()
