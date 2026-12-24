#!/usr/bin/env python3
"""Offline independent D-series audit. No application imports or remote calls."""
import ast
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import statistics

ROOT = Path(__file__).resolve().parents[1]
FILES = {
    "design/cases.json": "8f4cd189e8dc0d30174d5d02266e65cb7f9092814c2e578955fc0b1d96c161d6",
    "design/key.json": "348b9375646a1dfc9882eb6c11cee931c9a9ad6d08c015097cdb71f0f80709aa",
    "plan.md": "634d5b046dc0e60e4040b1de00393421b2d817bcd0eed996cefdacfa1a5325b4",
    "collected.ndjson": "c4a61150f83b25496c32ed54aa7e75a9b175dd64da14eed352c88713a23ee011",
    "attempts.ndjson": "adef56eb19bda0a7bb06b2cce53a515b5c46a0243516c7513ef6f90cfd17c8e2",
}
VARIANT = "D01 D03 D05 D07 D08 D09 D13 D14".split()


def require(valid, label):
    if not valid:
        raise ValueError(label)


def read(name):
    raw = (ROOT / name).read_bytes()
    require(sha256(raw).hexdigest() == FILES[name], name + " differs from audited file")
    if name.endswith(".ndjson"):
        return [json.loads(line) for line in raw.splitlines()]
    if name.endswith(".json"):
        return {c["id"]: c for c in json.loads(raw)["cases"]}
    return raw.decode()


def compute(expression, values):
    tree = ast.parse(expression, mode="eval")
    operations = {ast.Add: int.__add__, ast.Sub: int.__sub__, ast.Mult: int.__mul__}

    def apply(n):
        if isinstance(n, ast.Name):
            return values[n.id]
        if isinstance(n, ast.Constant) and type(n.value) is int:
            return n.value
        require(isinstance(n, ast.BinOp) and type(n.op) in operations, expression)
        return operations[type(n.op)](apply(n.left), apply(n.right))

    return str(apply(tree.body))


def schedule():
    for i, base in enumerate("DPA DAP PDA PAD ADP APD".split() * 3, start=1):
        cid = f"D{i:02}"
        if cid in VARIANT:
            base = base.replace("A", "AC" if VARIANT.index(cid) % 2 else "CA")
        yield from ((cid, arm) for arm in base)


def check_ledger(rows):
    ledger = iter(read("attempts.ndjson"))
    require([(r["id"], r["arm"]) for r in rows] == list(schedule()), "order")
    used = issued = 0
    for r in rows:
        require(r["denied"] == 0 and 1 <= len(r["calls"]) <= 4, r["id"])
        for step, call in enumerate(r["calls"], start=1):
            start, end = next(ledger), next(ledger)
            issued += 1
            require(issued <= 140 and used < 150000 and start["issued"] == issued, "limit")
            for event in [start, end]:
                require((event["id"], event["arm"], event["step"]) == (r["id"], r["arm"], step), issued)
            used += call["prompt"] + call["reply"]
            require(0 < call["reply"] <= 1024 and 0 <= call["cached"] <= call["prompt"], issued)
            require(end["status"] == call["status"] == 200 and end["used"] == used and not end["failed"], issued)
    require(next(ledger, None) is None, "unmatched requests")
    print(f"{len(rows)} attempts, {issued} requests, {used} tokens. Schedule and ledger agree.")


def signature(tc):
    f = tc["function"]
    return tc["id"], f["name"], json.loads(f["arguments"])


def passages(content, text_to_id):
    # Parse only complete, byte-exact fixture passages. Never infer a match
    # just because a slug, numerical answer or title is present.
    rest = content.encode("utf-8")
    chunks = []
    while rest:
        hits = [p for p in text_to_id if rest == p or rest.startswith(p + b"\n")]
        require(len(hits) == 1, "unexpected or ambiguous passage")
        chunks.append(hits[0])
        rest = rest[len(hits[0])+1:]
    require(b"\n".join(chunks) == content.encode("utf-8"), "boundary mismatch")
    return chunks


def inspect(r, case, key):
    cid, arm, steps = r["id"], r["arm"], r["calls"]
    condition, gold = key["condition"], key["expected"]
    facts = {f["name"]: f["value"] for f in key["facts"]}
    if key["expression"] is not None:
        require(compute(key["expression"], facts) == gold, cid + " answer key")
    docs = {n["id"]: n for n in case["notes"]}
    target = key["reference_note_id"]
    ref = docs[target]
    payloads = {f"[{n['title']}]\n{n['body']}".encode(): i for i, n in docs.items()}
    user = case["question"]
    if arm == "P" and condition != "prompt":
        user = ref["title"] + "\n\n" + ref["body"] + "\n\n" + user
    initial = steps[0]["request"]
    schema = {t["function"]["name"] for t in initial.get("tools", [])}
    require(initial["messages"][-1] == {"role": "user", "content": user}, cid + " prompt")
    if arm in "DP":
        require(len(steps) == len(initial["messages"]) == 1 and not schema, cid + " plain")
    else:
        require(len(initial["messages"]) == 2 and initial["messages"][0]["role"] == "system", cid)
        require("document_find" in schema, cid + " lookup schema")
    stats = Counter(attempts=1, elapsed=r["elapsed"], calls=len(steps), offered=int("calculate" in schema))
    all_ids, prior_docs = set(), set()
    for step, call in enumerate(steps):
        for k in ["prompt", "reply", "cached"]:
            stats[k] += call[k]
        request = call["request"]
        require(request.get("tools") == initial.get("tools"), cid + " schema drift")
        if step == len(steps)-1:
            break
        require(call["finish"] == "tool_calls", cid + " round")
        asked = [signature(t) for t in call["message"]["tool_calls"]]
        before = request["messages"]
        after = steps[step+1]["request"]["messages"]
        require(after[:len(before)] == before, cid + " history")
        msg, *results = after[len(before):]
        require(msg["role"] == "assistant" and [signature(t) for t in msg["tool_calls"]] == asked, cid)
        require(len(results) == len(asked), cid + " tool coverage")
        seen, owners, ids = {}, {}, set()
        seen_results = set()
        for (tid, name, args), tool in zip(asked, results):
            require(name in schema and tid not in all_ids, cid + " tool")
            all_ids.add(tid)
            require(tool["role"] == "tool" and tool["tool_call_id"] == tid, cid + " mapping")
            content = tool["content"]
            if name == "calculate":
                require(content == compute(args["expression"], {}) == gold, cid + " calculation")
                stats["calculated"] += 1
                continue
            require(name == "document_find", cid + " other tool")
            stats["searches"] += 1
            stats["slug_searches"] += case["slug"] in args["query"]
            stats["same_result"] += content in seen_results
            seen_results.add(content)
            chunks = passages(content, payloads)
            encoded, references = [], {}
            for rank, part in enumerate(chunks, 1):
                note_id = payloads[part]
                ids.add(note_id)
                stats["passages"] += 1
                stats["other_notes"] += note_id != target
                if part in seen:
                    stats["repeats"] += 1
                    stats["repeat_bytes"] += len(part)
                    # One pointer instead of the exact passage. Keep all tool
                    # messages, IDs, ranks and novel parts, even in mixed replies.
                    marker = f"[same as {seen[part]}]".encode()
                    references[rank] = seen[part]
                    encoded.append(marker)
                else:
                    token = f"{tid}.{rank}"
                    seen[part] = token
                    owners[token] = part
                    encoded.append(part)
            # Rebuild each tool payload, retaining original boundaries and rank.
            packed = b"\n".join(encoded)
            restored = packed
            for token in references.values():
                restored = restored.replace(f"[same as {token}]".encode(), owners[token])
            require(restored == content.encode(), cid + " lossy reference")
            saved = len(restored) - len(packed)
            stats["bytes"] += len(restored)
            stats["packed"] += len(packed)
            stats["history_savings"] += saved * (len(steps) - step - 1)
            stats["mixed"] += 0 < len(references) < len(chunks)
        if ids:
            stats["batches"] += 1
            stats["between_batches"] += len(ids & prior_docs)
            prior_docs.update(ids)
            require({payloads[p] for p in owners.values()} == ids, cid + " lost unique notes")
    if arm in "AC":
        stats["exposed"] = int(target in prior_docs)
        stats["has_evidence"] = int(bool(key["witness_ids"]) and target in prior_docs)
    public = call["message"]["content"].strip()
    complete = call["finish"] == "stop" and r["state"] == "complete"
    require(complete or (call["finish"], r["state"], public) == ("length", "incomplete", ""), cid)
    stats["correct"] = int(complete and public == gold)
    stats["alternate"] = int(complete and public in key["acceptable"])
    stats["abstain"] = int(complete and public == "UNKNOWN")
    stats["incomplete"] = int(not complete)
    stats["absent_number"] = int(public.isdecimal() and (condition == "unknown" or
        (arm == "D" and bool(key["witness_ids"])) or
        (arm in "AC" and bool(key["witness_ids"]) and not stats["exposed"])))
    stats["duplicate_attempts"] = int(bool(stats["repeats"]))
    if not stats["correct"] and (not stats["abstain"] or arm != "D"):
        print("Other misses", cid, arm, "got", repr(public), "expected", gold, "finish", call["finish"])
    return stats


def main():
    read("plan.md")
    cases, key = read("design/cases.json"), read("design/key.json")
    records = read("collected.ndjson")
    check_ledger(records)
    data = {(r["id"], r["arm"]): inspect(r, cases[r["id"]], key[r["id"]]) for r in records}
    arithmetic = [cid for cid in cases if key[cid]["condition"] == "arithmetic"]
    print("\nScores and resource totals")
    for label, arms, ids in [("primary", "DAP", arithmetic), ("all", "DAP", list(cases)),
                             ("exploratory", "AC", VARIANT)]:
        for arm in arms:
            rows = [data[i, arm] for i in ids]
            combined = Counter()
            for row in rows:
                combined.update(row)
            keys = "correct attempts calls prompt reply cached elapsed abstain incomplete absent_number alternate".split()
            print(label, arm, {k:combined[k] for k in keys}, "median ms", statistics.median(r["elapsed"] for r in rows))
        comparisons = [("C","A")] if "C" in arms else [("A","P"), ("A","D")]
        for a, b in comparisons:
            buckets = Counter((data[i,a]["correct"], data[i,b]["correct"]) for i in ids)
            print(label, a, "vs", b, "win loss both right both wrong",
                  [buckets[k] for k in [(1,0),(0,1),(1,1),(0,0)]])
    for arm in "AC":
        rows = {i:s for (i,a),s in data.items() if a == arm}
        print("\nTool diagnostics", arm)
        for k in "offered calculated exposed has_evidence duplicate_attempts between_batches mixed".split():
            print(k, [cid for cid,r in rows.items() if r[k]])
        for k in "batches searches slug_searches passages repeats same_result other_notes bytes repeat_bytes packed history_savings".split():
            print(k, sum(r[k] for r in rows.values()))
    print("\nBy condition, strict correct / total")
    for cond in ("arithmetic", "extraction", "prompt", "unknown"):
        for arm in "DPAC":
            sub = [s for (i,a),s in data.items() if a == arm and key[i]["condition"] == cond]
            if sub:
                print(cond, arm, sum(row["correct"] for row in sub), len(sub))
    print("PASS. Every same-batch exact reference reconstructs all original ordered passage bytes.")


if __name__ == "__main__":
    main()
