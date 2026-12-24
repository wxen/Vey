# SPDX-License-Identifier: MIT
"""Serve the production HTTPS adapter with a deterministic transcript callback."""

import asyncio
import hmac
import json
import logging
import os
import sys
from pathlib import Path

from aiohttp import web
from loguru import logger

logger.disable("pipecat")
ROOT = next(p for p in Path(__file__).resolve().parents if (p / "platforms/apple/VeyBridge.h").is_file())
os.environ["ORT_DISABLE_TELEMETRY"] = "1"
sys.path.insert(0, str(ROOT / "examples/local-voice"))
from vey_voice.dictation import application
from vey_voice.server import serve


def report(*event):
    # Only fixed labels, numeric metadata and Boolean test outcomes cross the pipe.
    print(json.dumps(event), flush=True)


def main():
    directory = Path.cwd()
    if not directory.name.startswith("vey-apple-dictation-") or sys.argv[1:] not in (
        ["server"],
        ["mismatch"],
    ):
        raise SystemExit(2)
    token = os.environ["VEY_BRIDGE_TOKEN"]
    leaf = sys.argv[1]

    def mode():
        return (directory / "scenario").read_text(encoding="ascii")

    @web.middleware
    async def observe(request, handler):
        expected = "unsupported-local" if mode() == "bad-model" else "whisper-local"
        path = f"/v1/listen?model={expected}&detect_language=true&smart_format=true"
        listing = request.method == "GET" and request.raw_path == "/v1/models"
        upload = (
            request.method == "POST" and request.raw_path == path and request.content_type == "audio/mp4"
        )
        authorized = hmac.compare_digest(request.headers.get("Authorization", ""), "Token " + token)
        report("request", request.secure, authorized, listing, upload, request.content_length or 0)
        return await handler(request)

    async def prepared(_, response):
        cache_ok = response.status != 200 or response.headers.get("Cache-Control") == "no-store"
        report("response", response.status, cache_ok)

    async def transcribe(pcm):
        report("pcm", len(pcm), pcm == bytes(32_000))
        if mode() == "cancel":
            try:
                await asyncio.Event().wait()
            except asyncio.CancelledError:
                report("cancelled")
                raise
        if mode() == "no-speech":
            return ""
        if mode() == "upstream-failure":
            raise RuntimeError("deliberate fixture failure")
        return "Sample transcription"

    logging.getLogger("aiohttp.server").disabled = True
    app = application(token, transcribe, directory / "decode-m4a")
    app.middlewares.append(observe)
    app.on_response_prepare.append(prepared)
    asyncio.run(
        serve(
            app,
            "127.0.0.1",
            0,
            directory / f"{leaf}.pem",
            directory / f"{leaf}-key.pem",
            cancel_disconnected=True,
        )
    )


if __name__ == "__main__":
    main()
