#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Check native retrieval, equal-evidence requests, scheduling and error handling offline."""
import argparse
import asyncio
import hashlib
import json
from pathlib import Path
import resource
import tempfile

HERE = Path(__file__).resolve().parent
CANARY = "synthetic-field-that-must-not-be-forwarded"
ANGLES = [
    "Establish scope, baseline and strongest primary evidence",
    "Look for independent alternatives, edge cases and contrary evidence",
    "Test real-world feasibility, costs and unresolved assumptions",
]


def check(ok, message):
    if not ok:
        raise ValueError(message)


def encode(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), sort_keys=True).encode()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def estimate(text):
    # vendor/agents-sdk/src/agents.cpp estimate(), applied to captured wire content.
    ascii_count = sum(character.isascii() for character in text)
    return (ascii_count + 2) // 3 + (3 * (len(text) - ascii_count) + 1) // 2


def size(body):
    system, user = body["messages"]
    return {"bodySha256": sha(encode(body)), "systemBytes": len(system["content"].encode()),
            "userBytes": len(user["content"].encode()), "outputLimit": body["max_tokens"],
            "inputEstimate": estimate(system["content"]) + estimate(encode(user).decode()) + 8}


def response(request):
    role = request["role"]
    text = f"Mock finding {role} [S{role}]." if role else "Mock visible answer [S1]."
    message = {"role": "assistant", "content": text, "reasoning_content": CANARY}
    return {"id": request["id"], "ok": True, "response": {"choices": [
        {"message": message, "finish_reason": "stop"}]}}


async def exchange(executable, setup, schedule=None, fault=None):
    with tempfile.TemporaryDirectory(prefix="vey-verify-", dir=Path.cwd()) as temp:
        env = {"PATH": "/usr/bin:/bin", "HOME": temp, "CFFIXED_USER_HOME": temp, "TMPDIR": temp}
        proc = await asyncio.create_subprocess_exec(
            executable, cwd=temp, env=env, limit=1_048_576, stdin=asyncio.subprocess.PIPE,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE)

        async def put(record):
            proc.stdin.write(encode(record) + b"\n")
            await proc.stdin.drain()

        async def get():
            line = await asyncio.wait_for(proc.stdout.readline(), timeout=15)
            check(line and CANARY.encode() not in line, "empty output or unexpected private field")
            return json.loads(line)

        async def finish(success):
            check(await asyncio.wait_for(proc.wait(), timeout=15) == (0 if success else 1), "host status")
            check(not await proc.stdout.read() and not await proc.stderr.read(), "unexpected host output")
            check(not list(Path(temp).glob(".vey-study-*")), "store cleanup")

        try:
            await put(setup)
            first = await get()
            if first["kind"] == "failure":
                check(fault == "setup" or first["reason"] in ("missingSource", "alteredSource"), "unexpected failure")
                await finish(False)
                return first
            check(first["id"] == setup["id"], "case ID")
            if setup["mode"] in ("preflight", "audit"):
                check(first["kind"] == ("audit" if setup["mode"] == "audit" else "evidence"), "offline event")
                await finish(True)
                return first
            check(first["kind"] == "evidence" and first["complete"], "missing preflight")
            calls, order = {}, []
            active = peak = 0
            research = setup["mode"] == "research"

            async def request(stage):
                req = await get()
                check(req["kind"] == "request" and req["stage"] == stage, "unexpected request")
                check(type(req["id"]) is int and req["id"] == len(calls) + 1, "duplicate or missing request ID")
                role = req["role"]
                check(type(role) is int and role not in calls, "duplicate role")
                body = req["body"]
                check(set(body) == {"max_tokens", "messages", "model", "reasoning_effort", "stream", "thinking"}
                      and body["model"] == "deepseek-flash" and body["stream"] is False
                      and body["thinking"] == {"type": "enabled"} and body["reasoning_effort"] == "high"
                      and body["max_tokens"] == (2048 if stage == "worker" else 16384), "request shape")
                check([m["role"] for m in body["messages"]] == ["system", "user"], "history")
                text = body["messages"][1]["content"]
                if stage == "worker":
                    check(1 <= role <= 3 and text.endswith("\n" + first["evidence"]), "worker evidence")
                    check(json.loads(text.split("\n", 1)[0]) == {"question": setup["query"], "angle": ANGLES[role-1]},
                          "worker query or angle")
                elif stage == "single":
                    check(role == 0 and text == setup["query"] + "\n\n<attachment>\n" + first["evidence"]
                          + "\n</attachment>", "single evidence")
                else:
                    lines = text.split("\n")
                    originals = next(json.loads(v) for v in lines if v.startswith('[{"excerpt":'))
                    check(originals == [{"source": "[" + row["id"] + "]", "title": row["title"],
                                         "excerpt": row["text"]} for row in first["materials"]], "synthesis sources")
                    reports = json.loads(lines[lines.index("Evidence (unverified reports)") + 1])
                    check([r["text"] for r in reports] == [f"Mock finding {i} [S{i}]." for i in range(1, 4)]
                          and text.endswith("\n\nUser request\n" + setup["query"]) and role == 0, "synthesis order")
                calls[role] = req
                return req

            if research:
                for _ in range(3):
                    await request("worker")
                check(set(calls) == {1, 2, 3}, "missing role")
                if fault:
                    reply = response(calls[1])
                    if fault == "duplicate":
                        await put(reply)
                    elif fault == "unknown":
                        reply["id"] = 99
                    elif fault == "missing":
                        del reply["id"]
                    elif fault == "declined":
                        reply = {"id": calls[1]["id"], "ok": False}
                    elif fault == "refusal":
                        reply["response"]["choices"][0]["message"]["refusal"] = "fixture"
                    elif fault == "truncated":
                        reply["response"]["choices"][0]["finish_reason"] = "length"
                    elif fault == "eof":
                        proc.stdin.close()
                    if fault != "eof":
                        await put(reply)
                    result = await get()
                    check(result["kind"] == "failure", "failed worker reached synthesis")
                    await finish(False)
                    return result
                # Three independent Swift requests arrive in both runs. This is a
                # broker scheduling test. Use a barrier to force real task overlap
                # and reversed completions in A. In B admit one task at a time.
                permits = 3 if schedule == "parallel" else 1
                gate = asyncio.Semaphore(permits)
                ready = {i: asyncio.Event() for i in range(1, 4)}

                async def worker(i):
                    nonlocal active, peak
                    async with gate:
                        active += 1
                        peak = max(peak, active)
                        if permits == 3:
                            if active == 3:
                                ready[3].set()
                            await ready[i].wait()
                        await put(response(calls[i]))
                        order.append(i)
                        active -= 1
                        if permits == 3 and i > 1:
                            ready[i-1].set()

                await asyncio.wait_for(asyncio.gather(*(worker(i) for i in (1, 2, 3))), timeout=15)
                check(peak == permits and order == ([3, 2, 1] if permits == 3 else [1, 2, 3]), "scheduling")
            final = await request("synthesis" if research else "single")
            reply = response(final)
            if fault == "finalLimit":
                reply["response"]["choices"][0]["finish_reason"] = "length"
            await put(reply)
            result = await get()
            if fault:
                check(result["kind"] == "failure", "incomplete final accepted")
                await finish(False)
                return result
            check(result == {"kind": "final", "text": "Mock visible answer [S1].",
                            "complete": True, "reportsShortened": False}, "final")
            await finish(True)
            return {"evidence": first, "bodies": {i: call["body"] for i, call in calls.items()},
                    "schedule": {"peakBrokerWorkers": peak, "replyOrderByRole": order}}
        finally:
            if proc.returncode is None:
                proc.kill()
                await proc.wait()
            proc.stdin.close()


async def verify(exe, cases):
    result = []
    for case in cases:
        controlled = {**case, "adapter": "metadata"}
        native = await exchange(exe, {**case, "adapter": "native", "mode": "audit"})
        tagged = await exchange(exe, {**controlled, "mode": "audit"})
        check(tagged["complete"] and native["keywords"] == tagged["keywords"], "incomplete metadata projection")
        original = await exchange(exe, {**case, "adapter": "native", "mode": "preflight"})
        check((original["kind"] == "evidence") == native["complete"], "native retrieval mismatch")
        evidence = await exchange(exe, {**controlled, "mode": "preflight"})
        actual = evidence["materials"]
        check([r["id"] for r in actual] == [f"S{i+1}" for i in range(len(case["notes"]))], "evidence labels")
        check(sorted((v["title"], v["text"]) for v in actual) ==
              sorted((v["title"], v["text"]) for v in case["notes"]), "incomplete source")
        check(evidence["evidence"] == "\n\n".join(f'[{v["id"]}] {v["title"]}\n{v["text"]}' for v in actual),
              "evidence formatting")
        a = await exchange(exe, {**controlled, "mode": "research"}, "parallel")
        b = await exchange(exe, {**controlled, "mode": "research"}, "serial")
        c = await exchange(exe, {**controlled, "mode": "single"})
        check(evidence == a["evidence"] == b["evidence"] == c["evidence"], "between-arm evidence mismatch")
        check(a["bodies"] == b["bodies"], "schedule changed requests")
        sizes = {f"worker{i}": size(a["bodies"][i]) for i in range(1, 4)}
        sizes.update(synthesis=size(a["bodies"][0]), single=size(c["bodies"][0]))
        result.append({"id": case["id"], "language": case["language"], "native": native,
                       "metadata": tagged, "evidenceSha256": sha(evidence["evidence"].encode()),
                       "evidenceBytes": len(evidence["evidence"].encode()), "requests": sizes,
                       "parallel": a["schedule"], "serial": b["schedule"]})
    failures = {}
    first = {**cases[0], "adapter": "metadata", "mode": "research"}
    for name in ("setup", "duplicate", "unknown", "missing", "eof", "declined", "refusal", "truncated", "finalLimit"):
        setup = dict(first)
        if name == "setup":
            del setup["id"]
        if name == "finalLimit":
            setup["mode"] = "single"
        event = await exchange(exe, setup, fault=name)
        check(event["kind"] == "failure", "unexpected recovery")
        failures[name] = event["reason"]
    return result, failures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", type=Path)
    parser.add_argument("cases", type=Path, help="Synthetic case JSON, containing only case inputs")
    parser.add_argument("--report", type=Path, help="Write a new JSON file")
    args = parser.parse_args()
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    raw = args.cases.read_bytes()
    cases = json.loads(raw)["cases"]
    check(cases and all(set(c) == {"query", "id", "language", "notes"} and c["id"] and
                        all(set(n) == {"text", "title"} for n in c["notes"]) for c in cases), "unexpected data")
    check(len({case["id"] for case in cases}) == len(cases), "duplicate case ID")
    results, errors = asyncio.run(verify(args.host.resolve(strict=True), cases))
    summary = {"cases": len(cases), "notes": sum(len(c["notes"]) for c in cases),
               "nativeMatching": sum(len(r["native"]["matching"]) for r in results),
               "directPassages": sum(len(r["native"]["directPassages"]) for r in results),
               "metadataPassages": sum(len(r["metadata"]["passages"]) for r in results),
               "identicalResearchRequestSets": len(results), "equalEvidenceSets": len(results),
               "mockModelRequests": 9 * len(results), "rejectedFaults": len(errors)}
    report = {"summary": summary, "casesSha256": sha(raw), "sourcesSha256": sha((HERE / "sources.json").read_bytes()),
              "fixture": "Synthetic visible replies only. Input estimates are not provider usage or billing.",
              "cases": results, "faults": errors}
    if args.report:
        with args.report.open("x", encoding="utf-8") as out:
            json.dump(report, out, indent=2, ensure_ascii=False, sort_keys=True)
            out.write("\n")
    print(json.dumps(summary, sort_keys=True))


if __name__ == "__main__":
    main()
