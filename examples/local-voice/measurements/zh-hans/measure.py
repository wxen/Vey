#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Measure paired output on existing, separately supplied FLEURS test files."""
import argparse
import asyncio
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

for name in ("ORT_DISABLE_TELEMETRY", "HF_HUB_DISABLE_TELEMETRY", "DO_NOT_TRACK", "HF_HUB_OFFLINE"):
    os.environ[name] = "1"
os.environ["OTEL_SDK_DISABLED"] = "true"

HERE = Path(__file__).resolve().parent
ROOT = next(p for p in HERE.parents if (p / "examples/local-voice/measurements/score_samples.py").is_file())
MEASUREMENTS = ROOT / "examples/local-voice/measurements"
sys.path[:0] = [str(HERE), str(MEASUREMENTS)]


def local_only(event, args):
    if event in ("socket.connect", "socket.bind") and isinstance(args[1], tuple):
        if args[1][0] != "127.0.0.1":
            raise RuntimeError("loopback only")
    if event == "socket.getaddrinfo" and args[0] not in ("127.0.0.1", b"127.0.0.1"):
        raise RuntimeError("numeric addresses only")


sys.addaudithook(local_only)
from loguru import logger

logger.disable("pipecat")
from align import aligned
from score_samples import collect, edits, units
from probe_whisper import local_server
from vey_voice.engines import Endpoint, recognize

SERVER_SHA256 = "344349ddc482722204e67b0c93ce8bde0380279b6c466ff9f82838d9a7fe90e3"
MODEL_PINS = {
    "tiny": "818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7",
    "small": "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb",
}


def require(value, label):
    if not value:
        raise RuntimeError(label)


def verified_file(candidate, expected):
    require(candidate.is_file() and not candidate.is_symlink(), "expected a regular file")
    with candidate.open("rb") as file:
        require(hashlib.file_digest(file, "sha256").hexdigest() == expected, "component hash")
    return candidate.resolve()


@contextmanager
def converter():
    proc = subprocess.Popen(
        ["/usr/bin/sandbox-exec", "-p", "(version 1)(allow default)(deny network*)",
         str(Path(os.environ["TMPDIR"]) / "convert")],
        cwd=HERE, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
    )
    try:
        def transform(text):
            proc.stdin.write(json.dumps(text, ensure_ascii=False).encode() + b"\n")
            proc.stdin.flush()
            response = json.loads(proc.stdout.readline())
            return response["value"], response["durationNS"]
        yield transform
    finally:
        proc.stdin.close()
        status = proc.wait(timeout=6)
        proc.stdout.close()
        require(status == 0, "conversion failed")


async def test_groups(options):
    manifest = json.loads((MEASUREMENTS / "manifest.json").read_bytes())["files"]
    groups = []
    for group, source in (("holdout", options.holdout), ("exploration", options.exploration)):
        for path, meta in manifest.items():
            if meta["group"] in ("reference", group):
                file = source / path
                require(not file.is_symlink() and file.resolve().is_relative_to(source.resolve()),
                        "unexpected fixture location")
        # collect() also verifies every size and SHA-256 before reading speech.
        clips = await collect(source.resolve(), group)
        selected = [(i, item) for i, item in enumerate(clips) if item[0] == "zh"]
        require(len(selected) == (8 if group == "holdout" else 12), "language count")
        require(sum(len(x[1][3]) for x in selected) == (317 if group == "holdout" else 457),
                "reference unit count")
        groups.append((group, selected))
    return groups


async def score(endpoint, parts, reference, simplify):
    start = time.monotonic()
    original = " ".join([await recognize(piece, endpoint, "zh") for piece in parts])
    raw_ms = round(1000 * (time.monotonic() - start), 2)
    converted, transform_ns = simplify(original)
    raw = units(original, "zh")
    rendered = units(converted, "zh")
    baseline = edits(reference, raw)
    alternative = edits(reference, rendered)
    return dict(
        segments=len(parts), ref_units=len(reference), raw_units=len(raw), converted_units=len(rendered),
        raw_edits=baseline, converted_edits=alternative, gain=baseline - alternative,
        changed_normalized_edits=edits(raw, rendered), aligned=aligned(raw, rendered, reference, baseline),
        raw_ms=raw_ms, transform_ns=transform_ns,
    )


async def run(options):
    require(re.fullmatch("[a-f0-9]{64}", options.server_sha256), "server digest")
    server = verified_file(options.server, options.server_sha256)
    groups = await test_groups(options)
    output = dict(profiles={}, trials=[])
    with converter() as simplify:
        for profile, sha256 in MODEL_PINS.items():
            model = verified_file(options.models / f"ggml-{profile}-q5_1.bin", sha256)
            with local_server(server, model, scoped=True, directory=Path(os.environ["TMPDIR"])) as host:
                require(host["report"]["verified_loopback_only"], "listener scope")
                endpoint = Endpoint(host["inference_url"])
                for group, rows in groups:
                    for index, (_, case, forms, reference, _) in rows:
                        variants = ["whole", "previous", "gate"] if "previous" in forms else ["whole", "gate"]
                        for variant in variants if index % 2 == 0 else reversed(variants):
                            row = await score(endpoint, forms[variant], reference, simplify)
                            row.update(profile=profile, group=group, variant=variant,
                                       case_digest=hashlib.sha256(case.encode()).hexdigest()[:16])
                            output["trials"].append(row)
                    print(profile, group, "completed", len(rows), "recordings", flush=True)
            report = host["report"]
            require(report["model_verified"] and report["exit_status"] == 0, "loopback shutdown")
            fields = ("verified_loopback_only", "exit_status", "server_peak_rss_bytes", "model_verified", "ready_ms")
            output["profiles"][profile] = {field: report[field] for field in fields}
    require(len(output["trials"]) == 96, "incomplete comparison")
    with options.output.open("x", encoding="utf-8") as file:
        json.dump(output, file, indent=2)
        file.write("\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("server", "models", "holdout", "exploration", "output"):
        parser.add_argument("--" + key, type=Path, required=True)
    parser.add_argument("--server-sha256", default=SERVER_SHA256)
    options = parser.parse_args()
    require(not options.output.exists() and not options.output.is_symlink(), "choose a new output file")
    try:
        asyncio.run(run(options))
    except Exception as problem:
        # Provider exceptions or decoder output could expose a transcript or a local route.
        print("Measurement stopped", type(problem).__name__, file=sys.stderr)
        sys.exit(1)
