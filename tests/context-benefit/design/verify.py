#!/usr/bin/env python3
"""Offline structural and evidence audit for the sealed 18-case fixture."""
from collections import Counter, defaultdict
from hashlib import sha256
import json
from pathlib import Path
import re
from statistics import median
from unicodedata import normalize


ROOT = Path(__file__).resolve().parent
CHECKSUM_FILES = {"cases.json", "key.json", "README.md", "verify.py"}
WINDOWS = (900, 1000, 1100)


def require(valid, detail):
    if not valid:
        raise ValueError(detail)


def verify_hashes():
    lines = (ROOT / "SHA256SUMS").read_text(encoding="ascii").splitlines()
    names = set()
    for line in lines:
        digest, name = line.split("  ", 1)
        require(name in CHECKSUM_FILES and name not in names, "Unexpected file in manifest")
        names.add(name)
        require(sha256((ROOT / name).read_bytes()).hexdigest() == digest, name + " changed")
    require(names == CHECKSUM_FILES, "Incomplete manifest")


def read(filename, fields):
    obj = json.loads((ROOT / filename).read_text(encoding="utf-8"))
    require(set(obj) == {"cases"} and len(obj["cases"]) == 18, filename)
    rows = obj["cases"]
    require(all(set(item) == fields for item in rows), filename + " schema")
    result = {x["id"]: x for x in rows}
    require(set(result) == {f"H{i:02}" for i in range(1, 19)}, filename + " IDs")
    return result


def estimate(message):
    # Exact integer ceiling for ASCII / 3 + all other Unicode codepoints * 1.5.
    ascii_count = len(message.encode("ascii", errors="ignore"))
    other_count = len(message) - ascii_count
    return (2 * ascii_count + 9 * other_count + 5) // 6 + 17


def start_of_paired_tail(sizes, budget):
    start = len(sizes) - 1
    used = sizes[start]
    require(used <= budget, "Final request does not fit")
    while start >= 2 and used + sum(sizes[start-2:start]) <= budget:
        used += sum(sizes[start-2:start])
        start -= 2
    return start


# Query-specific anchors are written independently of key.json. Each captures
# the final detail next to its referent or excludes superseded values.
DIRECT = {
    "H01": r"青磁の丸鉢の品番は正しくは([A-Z]\d[A-Z])",
    "H02": r"moves the harbour bridge lift to (\d\d:\d\d)",
    "H03": r"信号房的扳道演示(\d\d:\d\d)开始",
    "H04": r"葉の表用の明るい緑の袋を数え直した。.*?正しくは(\d+)本",
    "H05": r"finished Moon rim shade earlier\. It's ([A-Z]\d[A-Z]),",
    "H09": r"loose weave\. The sleeve for Reed in chalk says ([A-Z]\d[A-Z])",
    "H10": r"海沿いの路線の切符は(\d+)枚",
    "H12": r"青柠折页的印数改成(\d+)份",
    "H14": r"final count for Looking In is (\d+) cards",
    "H15": r"帰りに乗る東岸行きの出航は(\d\d:\d\d)",
    "H16": r"雾白亮光那盘刚放好了，位置码是([A-Z]\d[A-Z])",
    "H17": r"灯影定好了，原来想\d\d:\d\d开拍，改到(\d\d:\d\d)",
}

# Human review established that each candidate belongs to a different item.
# A finite candidate inventory guards against silent additions. It cannot
# prove semantic absence in arbitrary prose.
ABSENT = {
    "H06": (r"[A-Z]\d{2}", ["G42", "G24", "G44"]),
    "H07": (r"\d+枚", ["16枚", "12枚", "14枚"]),
    "H11": (r"\d{2}:\d{2}", ["10:35", "14:10", "11:50"]),
}


def restore(case_id, texts):
    history = texts[:-1]
    indices = []

    def value(pattern):
        hits = [(i, match.group(1)) for i, text in enumerate(history)
                for match in re.finditer(pattern, text)]
        require(len(hits) == 1, case_id + " evidence count")
        index, item = hits[0]
        indices.append(index)
        return item

    if case_id in DIRECT:
        answer = value(DIRECT[case_id])
    elif case_id in ABSENT:
        pattern, candidates = ABSENT[case_id]
        require(re.findall(pattern, "\n".join(history)) == candidates, case_id + " distractors")
        answer = "UNKNOWN"
    elif case_id == "H08":
        have = int(value(r"蓝色水纹贴纸一共(\d+)张"))
        used = int(value(r"实际用掉蓝色水纹贴纸(\d+)张"))
        answer = str(have - used)
    elif case_id == "H13":
        start = value(r"雲の連続観察は(\d\d:\d\d)ちょうどに開始")
        minutes = int(value(r"連続観察の長さは開始からちょうど(\d+)分"))
        hour, minute = map(int, start.split(":"))
        h, m = divmod(hour * 60 + minute + minutes, 60)
        answer = f"{h:02}:{m:02}"
    elif case_id == "H18":
        reeds = int(value(r"walk through the reeds took (\d+) minutes"))
        bank = int(value(r"full cobbled bank loop now\. It came to (\d+) minutes"))
        answer = str(reeds + bank)
    else:
        raise ValueError("No audit rule for " + case_id)
    return answer, indices


def inspect_case(case, entry):
    cid = case["id"]
    messages = case["messages"]
    require(len(messages) % 2 == 1 and len(messages) >= 3, cid + " incomplete turn")
    for i, msg in enumerate(messages):
        require(set(msg) == {"role", "content"}, cid + " message schema")
        require(msg["role"] == ("user", "assistant")[i % 2], cid + " role order")
        require(isinstance(msg["content"], str) and msg["content"].strip(), cid + " blank")
    texts = [msg["content"] for msg in messages]
    require(texts[-1].count("UNKNOWN") == 1 and not any("UNKNOWN" in x for x in texts[:-1]),
            cid + " fallback instruction")
    require(not any(re.search(r"\b(?:https?://|www\.)", text, re.I) for text in texts),
            cid + " URL")
    sizes = [estimate(x) for x in texts]
    total = sum(sizes)
    require(1700 <= total <= 2300, cid + " total")
    answer, witnesses = restore(cid, texts)
    require((answer, witnesses) == (entry["expected"], entry["witness_rows"]), cid + " key")
    require(all(messages[w]["role"] == "user" for w in witnesses), cid + " witness role")
    options = [answer] + entry["acceptable"]
    require(all(isinstance(x, str) and x.strip() == x and x for x in options)
            and len(options) == len(set(options)), cid + " equivalents")
    if answer == "UNKNOWN":
        require(len(options) == 1, cid + " fallback alternatives")
    else:
        for val in options:
            needle = normalize("NFKC", val).casefold()
            hits = [i for i, x in enumerate(texts) if needle in normalize("NFKC", x).casefold()]
            require(set(hits) <= set(witnesses), cid + " answer repeated or leaked")
        if len(witnesses) == 2:
            require(all(answer not in x for x in texts), cid + " combined answer leak")
    early = [i for i in witnesses if sum(sizes[i+1:]) >= max(WINDOWS)]
    recent = [i for i in witnesses if sum(sizes[i:]) <= min(WINDOWS)]
    require(sorted(early + recent) == witnesses, cid + " ambiguous witness boundary")
    kind = {(1, 0): "early", (1, 1): "combined", (0, 1): "recent", (0, 0): "unknown"}
    require(kind[len(early), len(recent)] == entry["condition"], cid + " condition")
    starts = [start_of_paired_tail(sizes, w) for w in WINDOWS]
    for start in starts:
        require([i for i in witnesses if i >= start] == recent, cid + " paired-tail exposure")
    gaps = [sum(sizes[i+1:]) for i in early]
    reaches = [sum(sizes[i:]) for i in recent]
    print(f"{cid} {case['language']} {entry['condition']:<8} {len(texts):2} {total:4}"
          f" {str(gaps or '-'):>7} {str(reaches or '-'):>7} {starts}")
    return total, gaps, reaches


def main():
    verify_hashes()
    cases = read("cases.json", {"id", "language", "messages"})
    key = read("key.json", {"id", "expected", "acceptable", "condition", "witness_rows"})
    groups = defaultdict(Counter)
    lengths, gaps, reaches = [], [], []
    print("ID  ln group    n  cost   after through first rows at 900 / 1000 / 1100")
    for cid, case in sorted(cases.items()):
        groups[case["language"]][key[cid]["condition"]] += 1
        size, tail, reach = inspect_case(case, key[cid])
        lengths.append(size)
        gaps.extend(tail)
        reaches.extend(reach)
    require(set(groups) == {"zh", "en", "ja"}, "Languages")
    for lang, counts in groups.items():
        require(counts == {"early": 3, "combined": 1, "recent": 1, "unknown": 1}, lang)
    print(f"PASS: {len(cases)} cases, length {min(lengths)}–{max(lengths)}, median {median(lengths)}.")
    print(f"{len(gaps)} early witnesses have {min(gaps)}–{max(gaps)} tokens strictly after them.")
    print(f"{len(reaches)} recent witnesses require {min(reaches)}–{max(reaches)} tokens through the row.")


if __name__ == "__main__":
    main()
