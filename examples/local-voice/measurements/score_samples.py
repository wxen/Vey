# SPDX-License-Identifier: MIT
"""Optional evaluation with a separately obtained pinned public speech sample."""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import os
import sys
import time
import unicodedata
import wave
from pathlib import Path

HERE = Path(__file__).resolve().parent
os.environ["ORT_DISABLE_TELEMETRY"] = "1"
sys.path[:0] = [str(HERE.parent), str(HERE.parent / "whisper")]

from pipecat.audio.resamplers.sinc_stream_resampler import SincStreamAudioResampler
from pipecat.audio.vad.silero import SileroVADAnalyzer
from pipecat.audio.vad.vad_analyzer import VADParams
from probe_whisper import local_server
from vey_voice.audio import SpeechGate
from vey_voice.engines import Endpoint, LocalEngines


def units(text, language):
    normalized = unicodedata.normalize("NFKC", text).casefold()
    plain = "".join(c if c.isalnum() else " " for c in normalized)
    return plain.split() if language == "en" else list("".join(plain.split()))


def edits(left, right):
    row = list(range(len(right) + 1))
    for index, a in enumerate(left, 1):
        next_row = [index]
        for pos, b in enumerate(right, 1):
            next_row.append(min(next_row[-1] + 1, row[pos] + 1, row[pos - 1] + (a != b)))
        row = next_row
    return row[-1]


async def segments(pcm, *, previous):
    convert = SincStreamAudioResampler()
    if previous:
        analyzer = SileroVADAnalyzer(
            sample_rate=16000, params=VADParams(start_secs=0.16, stop_secs=0.48)
        )
        gate = SpeechGate(analyzer)
        gate.PRE_ROLL = 9600
    else:
        gate = SpeechGate()
    clips = []
    try:
        for index in range(0, len(pcm), 3200):
            block = await convert.resample(pcm[index : index + 3200], 16000, 24000)
            if block:
                _, clip = await gate.feed(block)
                if clip:
                    clips.append(clip)
        for _ in range(12):
            _, clip = await gate.feed(bytes(4800))
            if clip:
                clips.append(clip)
    finally:
        await convert.reset()
        await gate.close()
    return clips


async def collect(root, group):
    manifest = json.loads((HERE / "manifest.json").read_bytes())["files"]
    for relative, entry in manifest.items():
        if entry["group"] not in ("reference", group):
            continue
        path = root / relative
        if (
            not path.resolve().is_relative_to(root.resolve())
            or path.stat().st_size != entry["bytes"]
            or hashlib.sha256(path.read_bytes()).hexdigest() != entry["sha256"]
        ):
            raise ValueError("Corpus differs from the pinned records")
    clips = []
    for lang, folder in [("en", "en_us"), ("zh", "cmn_hans_cn"), ("ja", "ja_jp")]:
        labels = (root / folder / (folder + ".trans.txt")).read_text(encoding="utf-8")
        text = dict(line.split(" ", 1) for line in labels.splitlines() if line.strip())
        names = [
            p for p, info in manifest.items() if p.startswith(folder + "/") and info["group"] == group
        ]
        for path in sorted(names, key=lambda value: hashlib.sha256(value.encode()).hexdigest()):
            source = root / path
            begin = time.monotonic()
            with wave.open(str(source)) as f:
                if (f.getframerate(), f.getsampwidth(), f.getnchannels()) != (16000, 2, 1):
                    raise ValueError("Expected 16 kHz mono PCM16")
                raw = f.readframes(f.getnframes())
            one = await segments(raw, previous=(group == "exploration"))
            projection_ms = round(1000 * (time.monotonic() - begin), 1)
            forms = {"whole": [raw], "gate": one}
            if group == "holdout":
                forms["previous"] = await segments(raw, previous=True)
            clips.append((lang, source.stem, forms, units(text[source.stem], lang), projection_ms))
    return clips


async def measure(options):
    clips = await collect(options.corpus, options.group)
    data = {"profiles": {}, "trials": []}
    for name in ("tiny", "small"):
        model = options.models / f"ggml-{name}-q5_1.bin"
        with local_server(options.server, model, scoped=True) as server:
            for i, (language, sample, forms, reference, gate_ms) in enumerate(clips):
                peer = Endpoint(server["inference_url"])
                engines = LocalEngines(peer, peer, peer, "unused", "unused", "unused", language=language)
                variants = ["whole", "previous", "gate"] if "previous" in forms else ["whole", "gate"]
                for condition in variants if i % 2 == 0 else reversed(variants):
                    fragments = forms[condition]
                    before = time.monotonic()
                    received = []
                    ok = True
                    for fragment in fragments:
                        try:
                            received.append(await engines.transcribe(fragment))
                        except Exception:  # noqa: BLE001 - never include private provider data in errors
                            ok = False
                            break
                    elapsed = round(1000 * (time.monotonic() - before), 1)
                    hypothesis = units(" ".join(received), language)
                    data["trials"].append(
                        {
                            "profile": name,
                            "case": sample,
                            "lang": language,
                            "source_ms": len(forms["whole"][0]) / 32,
                            "variant": condition,
                            "segments": len(fragments),
                            "sent_ms": sum(map(len, fragments)) / 32,
                            "available": ok,
                            "reference": len(reference),
                            "hypothesis": len(hypothesis) if ok else None,
                            "edits": edits(reference, hypothesis) if ok else None,
                            "elapsed_ms": elapsed,
                            "projection_ms": gate_ms,
                        }
                    )
        data["profiles"][name] = server["report"]
    return data


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--corpus", type=Path, required=True)
    p.add_argument("--server", type=Path, required=True)
    p.add_argument("--models", type=Path, required=True)
    p.add_argument("--group", choices=["exploration", "holdout"], default="holdout")
    settings = p.parse_args()
    print(json.dumps(asyncio.run(measure(settings)), indent=2))
