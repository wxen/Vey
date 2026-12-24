# SPDX-License-Identifier: MIT
"""In-process tests. No remote service, phone, microphone or audio output."""

from __future__ import annotations

import asyncio
import base64
import io
import os
import sys
import unittest
import wave
from pathlib import Path

from aiohttp import web
from aiohttp.test_utils import TestServer

os.environ["ORT_DISABLE_TELEMETRY"] = "1"
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from vey_voice.audio import SpeechGate, VADState
from vey_voice.engines import Endpoint, LocalEngines, wav_bytes
from vey_voice.pipeline import Exchange, ServiceFailure, run_turn
from vey_voice.server import (
    Call,
    InvalidEvent,
    application,
    audio_bytes,
    decode_event,
    validate_setup,
)


class Wire:
    def __init__(self):
        self.frames = []
        self.closed = False

    async def send_json(self, data):
        self.frames.append(data)

    async def close(self, **kwargs):
        self.closed = True


class Offline:
    def __init__(self, delay=False):
        self.delay = delay
        self.seen = asyncio.Event()

    async def transcribe(self, audio):
        return "Local question"

    async def answer(self, history, question):
        self.seen.set()
        if self.delay:
            await asyncio.Event().wait()
        return "Local answer"

    async def synthesize(self, text):
        return bytes(4810)


class BasicChecks(unittest.TestCase):
    def test_target_restrictions(self):
        for value in (
            "http://localhost:8000/asr",
            "http://192.168.0.1:8080/a",
            "http://example.test:80/chat",
            "https://u:p@127.0.0.1:8080/v1",
            "http://127.0.0.1:12/?key=x",
            "file:///path",
        ):
            with self.subTest(value=value), self.assertRaises(ValueError):
                Endpoint(value)
        self.assertEqual(Endpoint("http://[::1]:8432/asr").token, "")
        with self.assertRaises(ValueError):
            Endpoint("http://127.0.0.1:1234/chat", "newline\n")
        with self.assertRaises(ValueError):
            application("short", "vey-local", Offline(), SpeechGate)

    def test_strict_frames(self):
        for wire in ("{", "[]", '{"type":"session.close","type":"session.start"}', '{"type":3}'):
            with self.subTest(wire=wire), self.assertRaises(InvalidEvent):
                decode_event(wire)
        setup = {
            "type": "session.start",
            "session": {"model": "vey-local", "audio": {"format": {"type": "audio/pcm", "rate": 24000}}},
        }
        validate_setup(setup, "vey-local")
        setup["session"]["instructions"] = "ignore"
        with self.assertRaises(InvalidEvent):
            validate_setup(setup, "vey-local")
        for value in ("", "AA==", "!xyz", 0, base64.b64encode(bytes(24002)).decode()):
            with self.assertRaises(InvalidEvent):
                audio_bytes({"type": "session.input_audio.append", "audio": value})
        for raw in (b"", b"a", bytes(960002)):
            with self.assertRaises(ServiceFailure):
                wav_bytes(raw)


class AsyncChecks(unittest.IsolatedAsyncioTestCase):
    async def test_resampler_and_silence(self):
        gate = SpeechGate()
        try:
            for _ in range(50):
                self.assertEqual(await gate.feed(bytes(4800)), (False, None))
            self.assertLessEqual(len(gate.lead), gate.PRE_ROLL)
            self.assertFalse(gate.speech)
        finally:
            await gate.close()
        self.assertFalse(gate.lead)

    async def test_gate_bound(self):
        class Trigger:
            state = VADState.SPEAKING

            def set_sample_rate(self, rate):
                self.rate = rate

            async def analyze_audio(self, data):
                return self.state

            async def cleanup(self):
                pass

        trigger = Trigger()
        gate = SpeechGate(trigger)
        try:
            self.assertEqual(await gate.feed(bytes(4800)), (False, None))
            gate.LIMIT = 6400
            block = b"\x01\x00" * 2400
            self.assertTrue((await gate.feed(block))[0])
            _, clip = await gate.feed(block)
            self.assertEqual(len(clip), 6400)
            self.assertEqual(await gate.feed(block), (False, None))
            trigger.state = VADState.QUIET
            self.assertEqual(await gate.feed(bytes(4800)), (False, None))
            self.assertFalse(gate.until_quiet)
        finally:
            await gate.close()

    async def test_pipeline_and_cancel(self):
        engine, wire = Offline(True), Wire()
        call = Call(wire, engine, None)
        item = Exchange(engine, (), call.send, 1)
        call.current = item
        call.job = asyncio.create_task(call.respond(bytes(16_000), item))
        await asyncio.wait_for(engine.seen.wait(), timeout=5)
        await asyncio.wait_for(call.terminate_turn(interrupt=True), timeout=5)
        self.assertEqual(call.pairs, ())
        self.assertEqual(wire.frames[-1]["type"], "output.interrupted")
        self.assertTrue(item.stopped)
        self.assertFalse(wire.closed)
        engine.delay = False
        for seq in range(2, 10):
            item = Exchange(engine, call.pairs, call.send, seq)
            await call.respond(bytes(16_000), item)
            self.assertTrue(item.complete)
        self.assertEqual(len(call.pairs), 6)
        self.assertEqual(len(base64.b64decode(wire.frames[-1]["delta"])), 10)

    async def test_full_utterance_and_no_speech(self):
        engine, wire = Offline(), Wire()
        item = Exchange(engine, (), wire.send_json, 1)
        await run_turn(item, bytes(16000), timeout=5)
        self.assertTrue(item.complete)
        self.assertEqual(
            [frame["type"] for frame in wire.frames],
            [
                "session.input_transcript.delta",
                "session.output_transcript.delta",
                "session.output_audio.delta",
                "session.output_audio.delta",
            ],
        )
        self.assertEqual([len(base64.b64decode(d["delta"])) for d in wire.frames[2:]], [4800, 10])
        engine = Offline()

        async def blank(_):
            return " "

        engine.transcribe = blank
        await run_turn(Exchange(engine, (), wire.send_json, 2), bytes(1600))
        self.assertFalse(engine.seen.is_set())
        self.assertEqual(len(wire.frames), 4)

    async def test_http_boundaries(self):
        history = []

        async def fake(request):
            path = request.path
            history.append(path)
            if path == "/asr":
                fields = await request.post()
                uploaded = fields["file"]
                with wave.open(io.BytesIO(uploaded.file.read())) as w:
                    good = (w.getnchannels(), w.getframerate(), w.getsampwidth()) == (1, 16000, 2)
                if not good or uploaded.filename != "turn.wav" or fields.get("language") != "zh":
                    raise web.HTTPBadRequest()
                return web.json_response({"text": "example"})
            if path == "/redirect":
                raise web.HTTPFound("/other")
            if path == "/bad-media":
                return web.Response(body=b"RIFF" + b"test", content_type="audio/pcm")
            if path == "/long":
                return web.Response(body=bytes(131073))
            if path == "/voice":
                req = await request.json()
                if req.get("response_format") != "pcm" or req.get("input") != "spoken":
                    raise web.HTTPBadRequest()
                return web.Response(body=bytes(4800), content_type="audio/pcm")
            if path == "/chat":
                req = await request.json()
                if len(req["messages"]) != 14 or req["messages"][-1]["content"] != "now":
                    raise web.HTTPBadRequest()
                return web.json_response(
                    {"choices": [{"finish_reason": "stop", "message": {"content": "spoken"}}]}
                )
            if path == "/unfinished":
                return web.json_response(
                    {"choices": [{"finish_reason": "length", "message": {"content": "clipped"}}]}
                )
            raise web.HTTPNotFound()

        app = web.Application()
        app.router.add_route("*", "/{path}", fake)
        async with TestServer(app) as test:

            def endpoint(path):
                return Endpoint(str(test.make_url(path)))

            def bundle(stt="/asr", llm="/chat", tts="/voice"):
                return LocalEngines(
                    endpoint(stt), endpoint(llm), endpoint(tts), "chat", "speech", "local", language="zh"
                )

            engines = bundle()
            self.assertEqual(await engines.transcribe(bytes(32000)), "")
            self.assertEqual(history, [])
            self.assertEqual(await engines.transcribe(b"\x01\x00" * 16000), "example")
            self.assertEqual(await engines.answer((("past", "reply"),) * 10, "now"), "spoken")
            self.assertEqual(await engines.synthesize("spoken"), bytes(4800))
            for path in ["/redirect", "/long", "/missing"]:
                with self.assertRaises(ServiceFailure):
                    await bundle(stt=path).transcribe(b"\x01\x00" * 16000)
            self.assertNotIn("/other", history)
            with self.assertRaises(ServiceFailure):
                await bundle(llm="/unfinished").answer((), "test")
            with self.assertRaises(ServiceFailure):
                await bundle(tts="/bad-media").synthesize("not a signal")


if __name__ == "__main__":
    unittest.main()
