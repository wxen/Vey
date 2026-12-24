# SPDX-License-Identifier: MIT
"""Loopback-only protocol fixture. Never used by the live application."""

import argparse
import asyncio
import os
import sys
from pathlib import Path

os.environ["ORT_DISABLE_TELEMETRY"] = "1"
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from vey_voice.server import application, serve


class SilentGate:
    def __init__(self):
        self.seen = 0

    async def feed(self, pcm):
        self.seen += len(pcm)
        return False, bytes(16_000) if self.seen - len(pcm) < 24_000 <= self.seen else None

    async def close(self):
        self.seen = 0


class SilentEngines:
    async def transcribe(self, pcm):
        if pcm != bytes(16000):
            raise ValueError()
        return "Sample question"

    async def answer(self, history, question):
        if history or question != "Sample question":
            raise ValueError()
        return "Sample answer"

    async def synthesize(self, text):
        if text != "Sample answer":
            raise ValueError()
        return bytes(4800)


if __name__ == "__main__":
    args = argparse.ArgumentParser()
    args.add_argument("--cert", type=Path, required=True)
    args.add_argument("--key", type=Path, required=True)
    args.add_argument("--port", type=int, default=0)
    p = args.parse_args()
    app = application(os.environ["VEY_BRIDGE_TOKEN"], "vey-local", SilentEngines(), SilentGate)
    asyncio.run(serve(app, "127.0.0.1", p.port, p.cert, p.key))
