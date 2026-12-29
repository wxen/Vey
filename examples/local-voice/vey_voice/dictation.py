# SPDX-License-Identifier: MIT
"""The recorded-clip subset of Vey's Deepgram-compatible transcription adapter."""

from __future__ import annotations

import asyncio
import hmac
import os
import re
from collections.abc import Awaitable, Callable
from pathlib import Path

from aiohttp import web
from pipecat.audio.vad.silero import SileroVADAnalyzer
from pipecat.audio.vad.vad_analyzer import VADParams, VADState

from .engines import Endpoint, recognize
from .pipeline import ServiceFailure

MAX_BYTES = 2 * 1024 * 1024
MODEL = "whisper-local"
WINDOW_BYTES = 30 * 16_000 * 2
LOCAL_FILE_BYTES = 2 * WINDOW_BYTES


async def decode_m4a(data: bytes, decoder: Path, *, local_file: bool = False) -> bytes:
    if not 12 <= len(data) <= MAX_BYTES or data[4:8] != b"ftyp":
        raise ServiceFailure()
    # Only two anonymous pipes cross this boundary. The decoder never receives
    # an endpoint, token, client file name or user-controlled command argument.
    args = ("--local-file",) if local_file else ()
    limit = LOCAL_FILE_BYTES if local_file else WINDOW_BYTES
    helper = await asyncio.create_subprocess_exec(
        str(decoder),
        *args,
        env={"PATH": os.defpath},
        stdin=asyncio.subprocess.PIPE,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.DEVNULL,
    )
    try:
        async with asyncio.timeout(8):
            pcm, _ = await helper.communicate(data)
        if helper.returncode or not pcm or len(pcm) % 2 or len(pcm) > limit:
            raise ServiceFailure()
        return pcm
    finally:
        if helper.returncode is None:
            try:
                helper.kill()
            except ProcessLookupError:
                pass
            await helper.wait()


async def recognize_speech(pcm: bytes, endpoint: Endpoint, language: str) -> str:
    if not any(pcm):
        return ""
    analyzer = SileroVADAnalyzer(
        sample_rate=16000,
        params=VADParams(start_secs=0.128, stop_secs=0.704, confidence=0.6, min_volume=0.35),
    )
    analyzer.set_sample_rate(16000)
    try:
        for index in range(0, len(pcm), 3200):
            state = await analyzer.analyze_audio(pcm[index : index + 3200])
            if state == VADState.SPEAKING:
                return await recognize(pcm, endpoint, language)
        return ""
    finally:
        await analyzer.cleanup()


def alternatives(text: str, render: Callable[[str], str] | None) -> list[dict[str, str]]:
    """The first item feeds the composer. A changed result keeps the original second."""
    raw = [{"transcript": text}]
    if render is None:
        return raw
    try:
        value = render(text)
        if value != text and value.strip() and "\x00" not in value and len(value.encode()) <= 8192:
            return [{"transcript": value}, *raw]
    except (RuntimeError, ValueError, OSError):
        pass
    return raw


def application(
    token: str,
    transcribe: Callable[[bytes], Awaitable[str]],
    decoder: Path,
    *,
    local_port: int | None = None,
    render: Callable[[str], str] | None = None,
) -> web.Application:
    if render is not None and local_port is None:
        raise ValueError("Display conversion is limited to the same-machine adapter")
    if not re.fullmatch(r"[A-Za-z0-9_-]{32,128}", token):
        raise ValueError("A dedicated random base64url token is required")
    decoder = decoder.expanduser().resolve(strict=True)
    if not decoder.is_file() or not os.access(decoder, os.X_OK):
        raise ValueError("Provide the executable Core Audio decoder")
    slot = asyncio.Lock()

    def authorize(request: web.Request) -> None:
        keys = request.headers.getall("Authorization", [])
        if len(keys) != 1 or not hmac.compare_digest(keys[0].encode(), ("Token " + token).encode()):
            raise web.HTTPUnauthorized()
        if "Origin" in request.headers:
            raise web.HTTPForbidden()
        if local_port is not None:
            # This mode is for a same-machine client. Never rely on a forwarded Host header.
            transport = request.transport
            bound = transport.get_extra_info("sockname") if transport else None
            source = transport.get_extra_info("peername") if transport else None
            if (
                not bound
                or not source
                or bound[:2] != ("127.0.0.1", local_port)
                or source[0] != "127.0.0.1"
                or request.host != f"127.0.0.1:{local_port}"
            ):
                raise web.HTTPForbidden()
        elif not request.secure:
            raise web.HTTPForbidden()

    async def models(request):
        authorize(request)
        if request.query_string:
            raise web.HTTPBadRequest()
        return web.json_response(
            {"stt": [{"canonical_name": MODEL}]}, headers={"Cache-Control": "no-store"}
        )

    async def listen(request):
        authorize(request)
        expected = {"model": MODEL, "detect_language": "true", "smart_format": "true"}
        if (
            len(request.query) != len(expected)
            or dict(request.query) != expected
            or request.content_type not in ("audio/mp4", "audio/x-m4a")
            or request.headers.get("Content-Encoding", "identity") != "identity"
        ):
            raise web.HTTPBadRequest()
        if request.content_length is None or not 12 <= request.content_length <= MAX_BYTES:
            raise web.HTTPRequestEntityTooLarge(
                max_size=MAX_BYTES, actual_size=request.content_length or 0
            )
        if slot.locked():
            raise web.HTTPTooManyRequests()
        async with slot:
            try:
                async with asyncio.timeout(50):
                    payload = await request.read()
                    if len(payload) != request.content_length:
                        raise ServiceFailure()
                    pcm = await decode_m4a(payload, decoder, local_file=local_port is not None)
                    text = (await transcribe(pcm)).strip()
                    if len(text.encode()) > 8192:
                        raise ServiceFailure()
                    if not text:
                        raise web.HTTPUnprocessableEntity()
            except web.HTTPException:
                raise
            except Exception:  # noqa: BLE001 - never include private provider data in errors
                raise web.HTTPBadGateway() from None
            return web.json_response(
                {"results": {"channels": [{"alternatives": alternatives(text, render)}]}},
                headers={"Cache-Control": "no-store"},
            )

    app = web.Application(client_max_size=MAX_BYTES + 1)
    app.router.add_get("/v1/models", models, allow_head=False)
    app.router.add_post("/v1/listen", listen)
    return app
