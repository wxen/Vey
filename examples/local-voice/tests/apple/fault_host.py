# SPDX-License-Identifier: MIT
"""Offline protocol peer for fault injection. Never runs the voice pipeline."""

import asyncio
import base64
import hmac
import json
import logging
import ssl
from contextlib import asynccontextmanager
from pathlib import Path

from aiohttp import WSMsgType, web

EXPECTED = {
    "type": "session.start",
    "session": {
        "model": "vey-local",
        "audio": {"format": {"type": "audio/pcm", "rate": 24000}, "output": {"voice": "marin"}},
        "delegation": {"type": "client"},
    },
}


def silence(amount: int) -> str:
    return base64.b64encode(bytes(amount)).decode("ascii")


class Peer:
    def __init__(self, token: str):
        self.token = token
        self.scenario = ""
        self.outcomes = asyncio.Queue()
        self.connections = 0

    async def handle(self, request):
        self.connections += 1
        if request.raw_path != "/v1/live/sessions" or not hmac.compare_digest(
            request.headers.get("Authorization", ""), "Bearer " + self.token
        ):
            return web.Response(status=401)
        socket = web.WebSocketResponse(
            heartbeat=None, max_msg_size=64 * 1024, compress=False, timeout=1.5
        )
        await socket.prepare(request)
        mode = self.scenario
        result = "error"
        try:
            result = await asyncio.wait_for(self.run(mode, socket), timeout=9)
        except (TimeoutError, ValueError, RuntimeError, OSError, AssertionError):
            # Never display request headers, certificates or payloads.
            result = "error"
        finally:
            await self.outcomes.put((mode, result))
            await socket.close()
        return socket

    async def frame(self, socket):
        message = await socket.receive()
        if message.type != WSMsgType.TEXT:
            return None
        if self.token in message.data:
            raise ValueError("credentials in a frame")
        return json.loads(message.data)

    async def run(self, mode, socket):
        hello = await self.frame(socket)
        if mode == "bad-model":
            if hello["session"]["model"] != "wrong":
                return "wrong-model"
            await socket.send_json({"type": "error", "error": {"code": "unsupported_model"}})
            return "ok"
        if hello != EXPECTED:
            return "wrong-start"
        if mode in ("late-start", "cancel-setup"):
            if await self.frame(socket) is not None:
                return "premature-audio"
            return "ok"
        if mode == "early-close":
            await socket.send_json({"type": "session.closed"})
            return "ok"
        if mode == "overflow":
            for _ in range(16):
                await socket.send_json({"type": "session.pending"})
            return "ok"
        await socket.send_json({"type": "session.started"})
        if mode == "close-handshake":
            if await self.frame(socket) != {"type": "session.close"}:
                return "missing-application-close"
            await socket.send_json({"type": "session.closed"})
            return "ok"
        count = {"roundtrip": 25, "no-ack": 25, "partial-stop": 8}.get(mode, 1)
        for _ in range(count):
            frame = await self.frame(socket)
            if frame != {"type": "session.input_audio.append", "audio": silence(960)}:
                return "wrong-audio"
        if mode in ("roundtrip", "no-ack"):
            await socket.send_json(
                {"type": "session.input_transcript.delta", "delta": "Sample question"}
            )
            await socket.send_json({"type": "session.output_transcript.delta", "delta": "Sample answer"})
            await socket.send_json({"type": "session.output_audio.delta", "delta": silence(4800)})
        if mode in ("roundtrip", "partial-stop", "no-ack"):
            if await self.frame(socket) != {"type": "session.close"}:
                return "missing-application-close"
            if mode != "no-ack":
                await socket.send_json({"type": "session.closed"})
            return "ok"
        if mode == "server-close":
            for source, identifier, content, kind in [
                ("input", "q1", "Re", "interim"),
                ("input", "q1", "Ready", "final"),
                ("output", "a1", "Hello ", "final"),
                ("output", "a1", "there", "final"),
            ]:
                await socket.send_json(
                    {
                        "type": f"session.{source}_transcript.delta",
                        "transcript_id": identifier,
                        "delta": content,
                        "transcription_type": kind,
                    }
                )
            await socket.send_json({"type": "session.output_audio.delta", "delta": silence(960)})
            await socket.send_json({"type": "output.interrupted"})
            await socket.send_json({"type": "session.closed"})
        elif mode in ("bad-base64", "odd-pcm"):
            await socket.send_json(
                {
                    "type": "session.output_audio.delta",
                    "delta": "bad!" if mode == "bad-base64" else silence(1),
                }
            )
        elif mode == "in-call-error":
            await socket.send_json({"type": "error", "error": {"code": "fixture"}})
        elif mode == "bad-json":
            await socket.send_str("{")
        else:
            return "unknown-mode"
        # The production client treats a close event as best effort after a
        # provider failure. No additional payload is accepted.
        final = await self.frame(socket)
        if mode == "server-close" and final is not None:
            return "repeated-close"
        return "ok" if final in (None, {"type": "session.close"}) else "unexpected-after-close"


@asynccontextmanager
async def listen(work: Path, token: str, leaf: str = "server"):
    peer = Peer(token)
    server = web.Application()
    server.router.add_get("/v1/live/sessions", peer.handle)
    logger = logging.getLogger("silent-fixture")
    logger.propagate = False
    logger.addHandler(logging.NullHandler())
    runner = web.AppRunner(server, access_log=None, logger=logger, shutdown_timeout=1.0)
    await runner.setup()
    try:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(work / f"{leaf}.pem", work / f"{leaf}-key.pem")
        await web.TCPSite(runner, "127.0.0.1", 0, ssl_context=context).start()
        [(host, port)] = runner.addresses
        if host != "127.0.0.1":
            raise RuntimeError("not loopback")
        yield peer, port
    finally:
        await runner.cleanup()
