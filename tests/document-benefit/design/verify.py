#!/usr/bin/env python3
"""Read-only structural, evidence and answer audit for the document holdout."""
import ast
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path
import json
import re
import unicodedata

ROOT = Path(__file__).resolve().parent
SLUG = re.compile(r"\b([a-z]{4,10})([0-9]{3})\b")
FILES = {"cases.json", "key.json", "verify.py", "README.md"}


def check(ok, detail):
    if not ok:
        raise ValueError(detail)


def verify_manifest():
    names = set()
    for line in (ROOT / "SHA256SUMS").read_text(encoding="ascii").splitlines():
        digest, item = line.split("  ", 1)
        check(item in FILES and item not in names, "manifest filename")
        check(sha256((ROOT / item).read_bytes()).hexdigest() == digest, item + " digest")
        names.add(item)
    check(names == FILES, "manifest coverage")


def read(item, fields):
    obj = json.loads((ROOT / item).read_text(encoding="utf-8"))
    check(set(obj) == {"cases"} and len(obj["cases"]) == 18, item + " count")
    check(all(set(row) == set(fields.split()) for row in obj["cases"]), item + " schema")
    records = {x["id"]: x for x in obj["cases"]}
    check(set(records) == {f"D{i:02}" for i in range(1, 19)}, item + " IDs")
    return records


# Each regex captures actual operands in the order they appear in the source.
# The independent functions below supply the interpretation of those operands.
AUDIT = {
    "D01": ("arithmetic", r"壁飾りは(\d+)個.*?青いビーズを(\d+)粒.*?予備は全体で(\d+)粒",
            lambda count, size, spares: spares + size * count),
    "D02": ("extraction", r"单篇散文最多(\d+)字", lambda limit: limit),
    "D03": ("arithmetic", r"(\d+) loose plain envelopes.*?(\d+) full cartons.*?with (\d+) plain envelopes",
            lambda extra, boxes, per: extra + per * boxes),
    "D04": ("extraction", r"ポスターの仕上がりを高さ\d+ミリ、幅(\d+)ミリ", lambda width: width),
    "D05": ("arithmetic", r"共(\d+)包，每包(\d+)张.*?发出的有(\d+)张",
            lambda packs, per, sent: per * packs - sent),
    "D06": ("prompt", r"(\d+) packets of (\d+) paper corners.*?set (\d+) of those",
            lambda count, per, reserved: per * count - reserved),
    "D07": ("arithmetic", r"(\d+)日間、毎日(\d+)枚.*?合わない(\d+)枚を除外",
            lambda count, per, discard: per * count - discard),
    "D08": ("arithmetic", r"(\d+) identical panels.*?one (\d+) mm.*?one (\d+) mm",
            lambda panels, top, hem: panels * (hem + top)),
    "D09": ("arithmetic", r"主画宽(\d+)像素，题签宽(\d+)像素.*?高度都是(\d+)像素",
            lambda main, label, height: height * (label + main)),
    "D10": ("prompt", r"一束(\d+)枚ずつで(\d+)束.*?展示分として(\d+)枚",
            lambda per, bundles, reserved: per * bundles - reserved),
    "D11": ("prompt", r"有(\d+)袋，每袋装(\d+)枚.*?散放着(\d+)枚",
            lambda bags, per, extra: extra + per * bags),
    "D12": ("extraction", r"index of place names begins on page (\d+)", lambda page: page),
    "D13": ("arithmetic", r"一本(\d+)ミリの布テープを(\d+)本.*?片端だけを(\d+)ミリ",
            lambda length, strips, trim: strips * (length - trim)),
    "D14": ("arithmetic", r"frame (\d+) pixels wide and (\d+) pixels high\. Trim (\d+) pixels",
            lambda width, height, trim: height * (width - trim)),
    "D16": ("arithmetic", r"整理前有(\d+)张原片.*?重复的(\d+)张.*?补录(\d+)张",
            lambda initial, duplicate, new: initial + new - duplicate),
}
# A manual reading determined each missing quantity. These are the remaining
# distractor numbers on the exact project note, excluding its slug.
MISSING = {"D15": [37, 16], "D17": [436, 158], "D18": [34, 67]}


def evaluate(expression, bindings):
    """Interpret only names and the three allowed binary operations."""
    tree = ast.parse(expression, mode="eval")
    names = []
    operators = {ast.Add: int.__add__, ast.Sub: int.__sub__, ast.Mult: int.__mul__}

    def compute(node):
        if isinstance(node, ast.Name):
            names.append(node.id)
            return bindings[node.id]
        check(isinstance(node, ast.BinOp) and type(node.op) in operators, "illegal operation")
        result = operators[type(node.op)](compute(node.left), compute(node.right))
        check(0 <= result < 10**9, "intermediate size")
        return result

    answer = compute(tree.body)
    check(sorted(names) == sorted(bindings), "operands must each occur once")
    return answer


def check_source(cid, question, row, note, docs):
    sid = note["id"]
    kind = row["condition"]
    expected = row["expected"]
    source = "question" if kind == "prompt" else sid
    prompt = kind == "prompt"
    evidence = question if prompt else note["body"]
    witnesses = [sid] if kind in ("arithmetic", "extraction") else []
    check(row["reference_note_id"] == sid and row["witness_ids"] == witnesses, cid + " witnesses")
    check(question.count("UNKNOWN") == 1, cid + " output instruction")
    check(isinstance(expected, str), cid + " answer type")
    if cid in MISSING:
        inventory = [int(x) for x in re.findall(r"\d+", SLUG.sub("", evidence))]
        check(inventory == MISSING[cid], cid + " missing-field inventory")
        check((kind, expected, row["acceptable"], row["facts"], row["expression"])
              == ("unknown", "UNKNOWN", [], [], None), cid + " unknown")
        return
    truth, pattern, calc = AUDIT[cid]
    check(kind == truth, cid + " condition")
    hits = list(re.finditer(pattern, evidence))
    check(len(hits) == 1, cid + " evidence")
    operands = list(map(int, hits[0].groups()))
    answer = calc(*operands)
    check(expected == str(answer) and 0 < answer < 10**9, cid + " independently computed value")
    check(expected not in question, cid + " question leak")
    check(all(expected not in n["title"] + n["body"] for n in docs
              if kind != "extraction" or n["id"] != sid), cid + " extraneous answer")
    facts = row["facts"]
    check(all(set(f) == {"name", "value", "source"} and f["source"] == source
              and type(f["value"]) is int for f in facts), cid + " fact source")
    values = {f["name"]: f["value"] for f in facts}
    check(len(values) == len(facts) == (1 if kind == "extraction" else 3), cid + " fact count")
    check(sorted(values.values()) == sorted(operands), cid + " operands")
    check(evaluate(row["expression"], values) == answer, cid + " expression result")
    if not prompt:
        check(not re.search(r"\d", SLUG.sub("", question)), cid + " numeric clue")
    check(len(row["acceptable"]) == 1 and
          unicodedata.normalize("NFKC", row["acceptable"][0]) == expected, cid + " equivalents")


def main():
    verify_manifest()
    cases = read("cases.json", "id language slug question notes")
    keys = read("key.json", "id expected acceptable condition witness_ids reference_note_id facts expression")
    docs_seen, slugs, sizes = set(), set(), []
    counts, ranks = defaultdict(Counter), defaultdict(Counter)
    print("ID   language  condition   notes  position  length rank  bytes (title + two LF + body)")
    for cid, case in sorted(cases.items()):
        lang, slug, docs = case["language"], case["slug"], case["notes"]
        question = case["question"]
        count = len(docs)
        word = SLUG.fullmatch(slug)
        check(word and question.count(slug) == 1 and len(SLUG.findall(question)) == 1, cid + " slug")
        check(count in (2, 3), cid + " document count")
        target, lengths = [], []
        for index, doc in enumerate(docs):
            check(set(doc) == {"id", "title", "body"} and doc["id"] not in docs_seen, cid + " note ID")
            docs_seen.add(doc["id"])
            title, body = doc["title"], doc["body"]
            check(title.strip() and body.strip() and "\n" not in title + body, cid + " plain text")
            check("://" not in title + body + question, cid + " link")
            size = len((title + "\n\n" + body).encode("utf-8"))
            check(size < 450, cid + " byte limit")
            lengths.append(size)
            sizes.append(size)
            marker = SLUG.match(title)
            check(marker and marker.group(0) not in slugs, cid + " global slug uniqueness")
            slugs.add(marker.group(0))
            check(SLUG.findall(body) == [marker.groups()], cid + " body slug")
            check(marker.group(1) == word.group(1) and sorted(marker.group(2)) == sorted(word.group(2)),
                  cid + " near miss family")
            if marker.group(0) == slug:
                target.append(index)
                approved = {"en": "approved", "zh": "已核准|已确认", "ja": "承認済み"}
                check(re.search(approved[lang], title, re.I), cid + " approval status")
        check(len(target) == 1 and len(set(lengths)) == count, cid + " unique match and sizes")
        position = target[0]
        rank = sorted(lengths).index(lengths[position]) + 1
        ranks[count, "position"][position+1] += 1
        ranks[count, "length"][rank] += 1
        record = keys[cid]
        check_source(cid, question, record, docs[position], docs)
        kind = record["condition"]
        counts[lang][kind] += 1
        print(f"{cid}  {lang:8}  {kind:11} {count:3} {position+1:8} {rank:10}      {lengths}")
    check(set(counts) == {"zh", "ja", "en"}, "language tags")
    for lang, mix in counts.items():
        check(mix == {"arithmetic": 3, "extraction": 1, "prompt": 1, "unknown": 1}, lang + " mix")
    check(len(docs_seen) == len(slugs) == 45, "corpus count")
    for (n, metric), frequencies in ranks.items():
        check(sorted(frequencies.values()) == ([4, 5] if n == 2 else [3, 3, 3]), metric + " balance")
    print(f"PASS: {len(cases)} cases, {len(slugs)} unique notes, {min(sizes)}–{max(sizes)} UTF-8 bytes.")
    print("Recomputed all 15 known values, checked the three missing-field inventories.")


if __name__ == "__main__":
    main()
