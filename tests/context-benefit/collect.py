#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run a frozen local history comparison through the Vey companion's Unix socket."""
import argparse
import asyncio
import datetime as dt
import hashlib
import importlib.util
import itertools
import json
import os
from pathlib import Path
import sys
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SERVER_SHA = 'fb93b58b89d382bb5cba142f69ffa9c216be99c132bac2e4f71239c0d1fefbd5'
ARMS = list(itertools.permutations("SRW"))


def ensure(ok, detail):
    if not ok:
        raise ValueError(detail)


def digest(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def lock(design):
    for line in (design / "SHA256SUMS").read_text().splitlines():
        checksum, name = line.split(maxsplit=1)
        ensure(Path(name).name == name and digest(design / name) == checksum, name)


def companion():
    spec = importlib.util.spec_from_file_location("vey_local", ROOT / "examples/local-text/server.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def ordered(folder, module):
    cases = json.loads((HERE / "design/cases.json").read_bytes())["cases"]
    packet = json.loads((folder / "projections.json").read_bytes())
    index = {(row["id"], row["arm"]): row for row in packet}
    ensure(len(cases) == 18 and len(packet) == len(index) == 54, "case count")
    result = []
    for i, case in enumerate(cases):
        key = case["id"]
        for slot, arm in enumerate(ARMS[i % 6]):
            item = index[key, arm]
            ensure(item["approvals"] in (0, 1) and (arm == "R" or not item["approvals"]), "approvals")
            body = item["body"]
            source = json.dumps(body, sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode()
            request = module.packet(source)
            ensure(request["model"] == "vey-local" and request["max_tokens"] == 128 and
                   request["temperature"] == 0 and request["cache_prompt"] is False and
                   request["stream"] is False and not request.get("tools"), "controls")
            ensure(case["messages"][-1]["content"] in request["messages"][-1]["content"], "active question")
            result.append((dict(id=key, arm=arm, position=slot, approval=item["approvals"],
                                sha256=hashlib.sha256(source).hexdigest(), request_bytes=len(source)),
                           request))
    return result


async def run(args):
    module = companion()
    folder = args.folder.resolve(strict=True)
    design = HERE / "design"
    lock(design)
    ensure(digest(args.model) == module.MODEL_DIGEST, "different model")
    ensure(digest(args.engine) == SERVER_SHA and os.access(args.engine, os.X_OK), "different engine")
    pending = ordered(folder, module)
    if not args.run:
        print("Verified", len(pending), "projections, including triplet order and equal output caps.")
        return
    stamp = lambda: dt.datetime.now(dt.timezone.utc).isoformat()
    receipt = dict(started=stamp(), cpu=not args.metal, model=digest(args.model), engine=digest(args.engine),
                   manifest=digest(design / "SHA256SUMS"), plan=digest(HERE / "plan.md"),
                   projections=digest(folder / "projections.json"), driver=digest(Path(__file__)))
    with (folder / "run.json").open("x") as out:
        json.dump(receipt, out, indent=2)
    stop = asyncio.Event()
    async with module.engine(args.engine.resolve(), args.model.resolve(), not args.metal, stop) as (proc, client):
        with (folder / "observed.ndjson").open("x", encoding="utf-8") as writer:
            for i, (item, request) in enumerate(pending):
                row = {**item, "completed": False}
                start = time.monotonic()
                try:
                    async with client.post("http://localhost/v1/chat/completions", json=request,
                                           allow_redirects=False) as response:
                        row["status"] = response.status
                        if response.status == 200:
                            data = await response.json()
                            choice = data["choices"][0]
                            text = choice["message"].get("content") or ""
                            usage = data["usage"]
                            row.update(prompt=usage["prompt_tokens"], reply=usage["completion_tokens"],
                                       finish=choice["finish_reason"])
                            if choice["finish_reason"] == "stop" and isinstance(text, str) and text.strip() and not any(
                                    x in text.lower() for x in ("<think>", "</think>")):
                                row.update(completed=True, answer=text.strip())
                except Exception as failure:
                    row["error"] = type(failure).__name__
                row["ms"] = round(1000 * (time.monotonic() - start))
                writer.write(json.dumps(row, ensure_ascii=False) + "\n")
                writer.flush()
                print(i + 1, row["id"], row["arm"], row["completed"], row["ms"], flush=True)
                ensure(proc.returncode is None, "engine exit")
    receipt["ended"] = stamp()
    receipt["observations"] = digest(folder / "observed.ndjson")
    (folder / "complete.json").write_text(json.dumps(receipt, indent=2) + "\n")


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--engine", type=Path, required=True)
    parser.add_argument("--run", action="store_true")
    parser.add_argument("--metal", action="store_true")
    asyncio.run(run(parser.parse_args()))
