# SPDX-License-Identifier: MIT
"""Check the frozen note bank and the evidence for every expected answer offline."""
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent
SUFFIX = {
    "zh": "只答笔记里的原词。如果没写，只答 UNKNOWN。",
    "en": " Copy only the exact word from the notes. If the answer is missing, reply only UNKNOWN.",
    "ja": "メモにある語だけで答えてください。記載がなければ UNKNOWN とだけ答えてください。",
}
# Subject, requested field in question, extraction rule for that field.
DIRECT = {
    "H01": ("布偶狐狸", "名字", r"小禾给她的布偶狐狸取名([^。]+)。"),
    "H03": ("水鏡", "背表紙", r"写真帳『水鏡』は表紙が[^、]+、背表紙が([^、]+)、留めひもが[^。]+。"),
    "H05": ("RIVA31", "车顶", r"纸模 RIVA31 的车顶涂成了([^。]+)。"),
    "H08": ("月のポスト", "配達係", r"絵本『月のポスト』に出てくる配達係の名前は([^。]+)。"),
    "H09": ("Hazel's toy bakery", "counter", r"For Hazel's toy bakery, the awning is [^,]+, the counter is made of ([a-z]+), and the walls are [a-z]+\."),
    "H10": ("MOKA62", "飾り", r"試作しおり MOKA62 の飾りは([^。]+)。"),
    "H13": ("small wooden horse", "name", r"Rowan named the small wooden horse ([A-Z][a-z]+)\."),
    "H14": ("青石队", "纸面", r"青石队的风筝用[^，]+，尾带是[^，]+，纸面画着([^。]+)。"),
    "H16": ("LARK830", "shape", r"The sticker on paper boat LARK830 is a ([a-z]+)\."),
}
# The earlier value and explicit replacement must appear in this order.
REVISIONS = {
    "H04": ("courtyard mural", "final", r"We chose ([a-z]+) for the border of the courtyard mural\.",
        r"Correction: the final border color for the courtyard mural is ([a-z]+)\. This replaces the earlier choice\."),
    "H07": ("松果剧场", "现在", r"松果剧场决定用(.+)作换幕提示音。",
        r"更正：松果剧场的换幕提示音改用([^，]+)，之前的安排作废。"),
    "H17": ("森の駅", "最終的", r"紙芝居『森の駅』の主役は([^。]+)。",
        r"訂正。紙芝居『森の駅』の主役は([^。]+)に変更。前の配役は取り消し。"),
}
# In these cases the only subject-bearing line records another property.
ABSENT_FIELD = {
    "H06": ("陽だまり文庫", "司会", "陽だまり文庫の読み聞かせ会は中庭で開く。"),
    "H11": ("Mina", "name", "Mina's kite needs a new tail before the picnic."),
    "H18": ("青苔书架", "材质", "青苔书架最上层的收纳筐挪到了左边。"),
}
ABSENT_ID = {"H02":"BRIM52","H12":"TULIP46","H15":"KOMA34"}
CODE = re.compile(r"(?<![A-Za-z0-9])[A-Z]+[0-9]+(?![A-Za-z0-9])")
CATEGORIES = {"name","similar_id","fields","correction","absent_id","missing_field"}
LENGTHS = [12,16,22,26,31,36]


def check(ok, detail):
    if not ok:
        raise SystemExit("Holdout check failed at "+detail)


def answer(c):
    key, q, rows = c["id"], c["question"], c["notes"]
    codes = CODE.findall(q)
    if c["category"] in {"similar_id","absent_id"}:
        check(len(codes) == 1, key)
        matches = [x for row in rows for x in CODE.findall(row)]
        check(len(set(matches)) == len(matches) == 2, key)
        check(any(x!=codes[0] and (x.startswith(codes[0]) or codes[0].startswith(x)) for x in matches), key)
        if key in ABSENT_ID:
            check(codes == [ABSENT_ID[key]] and codes[0] not in matches, key)
            return "UNKNOWN"
        check(matches.count(codes[0]) == 1, key)
    else:
        check(not codes, key)
    if key in ABSENT_FIELD:
        subject,field,line = ABSENT_FIELD[key]
        check(subject in q and field in q and field not in line, key)
        check([x for x in rows if subject in x] == [line], key)
        return "UNKNOWN"
    if key in REVISIONS:
        subject, qualifier, old, new = REVISIONS[key]
        selected = [v for v in rows if subject in v]
        check(subject in q and qualifier in q and len(selected) == 2, key)
        earlier, later = re.fullmatch(old,selected[0]), re.fullmatch(new,selected[1])
        check(earlier and later and earlier[1]!=later[1], key)
        return later[1]
    subject,field,rule = DIRECT[key]
    check(subject in q and field in q, key)
    selected = [v for v in rows if (subject in CODE.findall(v) if codes else subject in v)]
    check(len(selected)==1, key)
    hit = re.fullmatch(rule, selected[0])
    check(hit is not None, key)
    return hit[1]


def main():
    locked = {}
    for line in (ROOT/"SHA256SUMS").read_text(encoding="utf-8").splitlines():
        digest,name = line.split("  ")
        locked[name] = digest
    check(set(locked)=={"cases.json","protocol.md","verify.py"}, "manifest")
    for name,digest in locked.items():
        check(sha256((ROOT/name).read_bytes()).hexdigest()==digest, name)
    root=json.loads((ROOT/"cases.json").read_text(encoding="utf-8"))
    check(set(root)=={"cases"}, "top level")
    cases=root["cases"]
    check([c["id"] for c in cases]==[f"H{i:02d}" for i in range(1,19)], "case order")
    largest=0
    for c in cases:
        key, rows, q, expected = c["id"],c["notes"],c["question"],c["expected"]
        check(set(c)=={"id","language","notes","question","expected","category"},key)
        check(q.endswith(SUFFIX[c["language"]]) and q.count("UNKNOWN")==1,key)
        check(len(set(rows))==len(rows) and 10<=len(rows)<=38,key)
        check(all(s.strip()==s and s and len(s.splitlines())==1 and "UNKNOWN" not in s for s in rows),key)
        size=len(json.dumps(c,ensure_ascii=False,indent=8).encode("utf-8"))
        largest=max(size,largest)
        check(size<4000 and len(("\n".join(rows)+"\n\n"+q).encode("utf-8"))<4000,key)
        check(answer(c)==expected and 0<len(expected)<=10 and len(expected.split())==1,key)
        if expected!="UNKNOWN":
            check(sum(s.count(expected) for s in rows)==1 and expected not in q,key)
    for lang in SUFFIX:
        subset=[c for c in cases if c["language"]==lang]
        check(sorted(len(c["notes"]) for c in subset)==LENGTHS, lang)
        check({c["category"] for c in subset}==CATEGORIES,lang)
        check(sum(c["expected"]=="UNKNOWN" for c in subset)==2,lang)
    check(Counter(len(c["notes"]) for c in cases if c["expected"]=="UNKNOWN")==Counter(LENGTHS),"negative lengths")
    print(f"Verified {len(cases)} cases, {sum(len(c['notes']) for c in cases)} notes, 12 unique answers and 6 abstentions.")
    print(f"Conservative largest case size is {largest} UTF-8 bytes.")
    print("cases.json SHA-256",locked["cases.json"])


if __name__ == "__main__":
    main()
