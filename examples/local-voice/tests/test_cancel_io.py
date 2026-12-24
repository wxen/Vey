# SPDX-License-Identifier: MIT
"""Verify in-flight cancellation over a disposable HTTP loopback server."""

import asyncio
import os
import sys
import unittest
from pathlib import Path

from aiohttp import web
from aiohttp.test_utils import TestServer

os.environ["ORT_DISABLE_TELEMETRY"] = "1"
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from vey_voice.engines import Endpoint, LocalEngines, json_post
from vey_voice.pipeline import Exchange, ServiceFailure, run_turn
from vey_voice.server import Call


class Sink:
    def __init__(self):
        self.closed = False
        self.events = []

    async def send_json(self, event):
        self.events.append(event["type"])

    async def close(self, **kwargs):
        self.closed = True


class Cancellation(unittest.IsolatedAsyncioTestCase):
    async def blocked_http(self, stage):
        entered = asyncio.Event()
        closed = asyncio.Event()

        async def slow(request):
            await request.read()
            if request.path != "/" + stage:
                return web.json_response(
                    {"choices": [{"finish_reason": "stop", "message": {"content": "Reply"}}]}
                )
            entered.set()
            try:
                await asyncio.Event().wait()
            except asyncio.CancelledError:
                closed.set()
                raise

        app = web.Application()
        app.router.add_post("/{stage}", slow)
        async with TestServer(app, host="127.0.0.1") as host:

            def url(name):
                return Endpoint(str(host.make_url("/" + name)))

            class Engines(LocalEngines):
                async def transcribe(self, pcm):
                    # The production recognizer correctly skips digital silence.
                    # A synthetic request exercises the same HTTP cancellation.
                    if stage == "recognition":
                        await json_post(self.recognition, timeout=10, data={})
                    return "Question"

            services = Engines(url("recognition"), url("chat"), url("speech"), "chat", "speech", "local")
            sink = Sink()
            call = Call(sink, services, None)
            turn = Exchange(services, (), call.send, 1)
            call.current = turn
            call.job = asyncio.create_task(call.respond(bytes(16_000), turn))
            async with asyncio.timeout(4):
                await entered.wait()
                await call.terminate_turn(interrupt=True)
                await closed.wait()
            self.assertTrue(turn.stopped)
            self.assertFalse(turn.complete)
            self.assertFalse(turn.pending)
            self.assertFalse(sink.closed)
            self.assertEqual(call.pairs, ())
            self.assertEqual(sink.events[-1], "output.interrupted")
            self.assertNotIn("session.output_audio.delta", sink.events)

    async def test_interrupt_recognition(self):
        await self.blocked_http("recognition")

    async def test_interrupt_chat(self):
        await self.blocked_http("chat")

    async def test_interrupt_speech(self):
        await self.blocked_http("speech")

    async def test_provider_cancellation_remains_a_failure(self):
        class Engines:
            async def transcribe(self, pcm):
                raise asyncio.CancelledError()

        sink = Sink()
        turn = Exchange(Engines(), (), sink.send_json, 1)
        with self.assertRaises(ServiceFailure):
            await run_turn(turn, bytes(16_000), timeout=3)
        self.assertFalse(turn.pending)
        self.assertTrue(turn.failed)
        self.assertFalse(sink.events)


if __name__ == "__main__":
    unittest.main()
