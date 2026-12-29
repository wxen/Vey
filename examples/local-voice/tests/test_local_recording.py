# SPDX-License-Identifier: MIT
"""Synthetic file input, Mac decoding and a loopback-only adapter. No recognizer or microphone."""

import asyncio
import os
import secrets
import socket
import subprocess
import sys
import tempfile
import unittest
import wave
from pathlib import Path
from unittest.mock import AsyncMock, patch

from aiohttp import ClientSession, web

os.environ["ORT_DISABLE_TELEMETRY"] = "1"
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from vey_voice.dictation import LOCAL_FILE_BYTES, WINDOW_BYTES, application, decode_m4a
from vey_voice.engines import Endpoint, wav_bytes
from vey_voice.local_recording import BLOCK, _windows, transcribe_recording
from vey_voice.pipeline import ServiceFailure

# Patching the model boundary prevents any requests to this placeholder.
ENDPOINT = Endpoint("http://127.0.0.1:1/inference")
ENGINE = "vey_voice.local_recording.recognize_speech"
SECOND = 16_000 * 2


def solid(size):
    return b"\x01\x04" * (size // 2)


class WindowChecks(unittest.TestCase):
    def test_original_contract(self):
        for n in (2, 100, WINDOW_BYTES - 2, WINDOW_BYTES):
            source = bytes(n)
            parts = _windows(source)
            self.assertEqual(len(parts), 1)
            self.assertIs(parts[0], source)
        for n in (0, 1, WINDOW_BYTES + 1, LOCAL_FILE_BYTES + 2):
            with self.assertRaises(ServiceFailure):
                _windows(bytes(n))
        with self.assertRaises(ServiceFailure):
            wav_bytes(solid(WINDOW_BYTES + 2))

    def test_no_dropped_or_repeated_sample(self):
        for n in (WINDOW_BYTES + 2, 55 * SECOND, 58 * SECOND, LOCAL_FILE_BYTES - 2, LOCAL_FILE_BYTES):
            with self.subTest(byte_count=n):
                # A changing signal, including a final word without a quiet seam.
                signal = bytes(range(256))
                source = (signal * (n // len(signal) + 1))[:n]
                parts = _windows(source)
                self.assertLessEqual(len(parts), 3)
                self.assertGreaterEqual(len(parts), 2)
                self.assertEqual(b"".join(parts), source)
                for part in parts:
                    self.assertFalse(len(part) % 2)
                    self.assertLessEqual(len(part), WINDOW_BYTES)
                    self.assertEqual(len(wav_bytes(part)), 44 + len(part))

    def test_quiet_boundary_and_low_speech(self):
        # The only pause in an otherwise continuous signal is off center.
        start, width = 26 * SECOND, BLOCK * 16
        source = solid(start) + b"\x01\x00" * (width // 2) + solid(29 * SECOND - width)
        first, last = _windows(source)
        self.assertEqual(first + last, source)
        self.assertLessEqual(start + BLOCK * 4, len(first))
        self.assertLessEqual(len(first), start + width - BLOCK * 4)
        soft = b"\x01\x00" * (LOCAL_FILE_BYTES // 2)
        self.assertEqual(b"".join(_windows(soft)), soft)

    def test_only_digital_silence_is_shortened(self):
        a, b, c = solid(SECOND), b"\x01\x00" * 8000, b"\x02\x12" * 8000
        pause = bytes(16 * SECOND)
        short = bytes(20 * BLOCK)
        self.assertEqual(_windows(pause + a + pause + b + pause + c), [short + a + short + b + short + c])


class RecognitionChecks(unittest.IsolatedAsyncioTestCase):
    async def test_short_window_passes_through(self):
        pcm = bytes(WINDOW_BYTES)
        with patch(ENGINE, new=AsyncMock(return_value="original")) as recognize:
            self.assertEqual(await transcribe_recording(pcm, ENDPOINT, "ja"), "original")
            recognize.assert_awaited_once_with(pcm, ENDPOINT, "ja")

    async def test_ordered_segments(self):
        pcm = solid(55 * SECOND)
        for chunks, joined in [
            (["keep", "this."], "keep this."),
            (["前半", "后半"], "前半后半"),
            (["来週", "です。"], "来週です。"),
        ]:
            with patch(ENGINE, new=AsyncMock(side_effect=chunks)) as recognize:
                self.assertEqual(await transcribe_recording(pcm, ENDPOINT, "auto"), joined)
                self.assertEqual(len(recognize.await_args_list), 2)
                self.assertEqual(b"".join(c.args[0] for c in recognize.await_args_list), pcm)
                for call in recognize.await_args_list:
                    self.assertEqual(call.args[1:], (ENDPOINT, "auto"))

    async def test_stop_on_failure(self):
        pcm = solid(LOCAL_FILE_BYTES)
        for fault in (ServiceFailure(), TimeoutError(), asyncio.CancelledError()):
            with patch(ENGINE, new=AsyncMock(side_effect=["first", fault, "extra"])) as recognize:
                with self.assertRaises(type(fault)):
                    await transcribe_recording(pcm, ENDPOINT, "zh")
                self.assertEqual(recognize.await_count, 2)
        with patch(ENGINE, new=AsyncMock(side_effect=["first", "", "extra"])) as recognize:
            self.assertEqual(await transcribe_recording(pcm, ENDPOINT, "en"), "")
            self.assertEqual(recognize.await_count, 2)
        with patch(ENGINE, new=AsyncMock(side_effect=["あ" * 2800, "extra"])) as recognize:
            with self.assertRaises(ServiceFailure):
                await transcribe_recording(pcm, ENDPOINT, "ja")
            self.assertEqual(recognize.await_count, 1)

    async def test_cancellation_before_next_window(self):
        async def finish_first(*_args):
            asyncio.current_task().cancel()
            return "unpublished"

        with patch(ENGINE, new=AsyncMock(side_effect=finish_first)) as engine:
            task = asyncio.create_task(transcribe_recording(solid(55 * SECOND), ENDPOINT, "en"))
            with self.assertRaises(asyncio.CancelledError):
                await task
            self.assertEqual(engine.await_count, 1)

    async def test_no_partial_response(self):
        key = secrets.token_urlsafe(32)
        sock = socket.socket()
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]

        async def on_clip(data):
            return await transcribe_recording(data, ENDPOINT, "en")

        app = application(key, on_clip, Path(sys.executable), local_port=port)
        runner = web.AppRunner(app, access_log=None, handler_cancellation=True)
        await runner.setup()
        try:
            await web.SockSite(runner, sock).start()
            url = f"http://127.0.0.1:{port}/v1/listen?model=whisper-local&detect_language=true&smart_format=true"
            headers = {"Authorization": "Token " + key, "Content-Type": "audio/mp4"}
            async with ClientSession(trust_env=False) as client:
                for final, expected in (("", 422), (ServiceFailure(), 502), (TimeoutError(), 502), ("last", 200)):
                    with (
                        patch(
                            "vey_voice.dictation.decode_m4a", new=AsyncMock(return_value=solid(55 * SECOND))
                        ) as decoder,
                        patch(ENGINE, new=AsyncMock(side_effect=["prefix", final])) as engine,
                    ):
                        async with client.post(url, data=bytes(24), headers=headers, allow_redirects=False) as reply:
                            self.assertEqual(reply.status, expected)
                            if expected == 200:
                                body = await reply.json()
                                self.assertEqual(
                                    body["results"]["channels"][0]["alternatives"], [{"transcript": "prefix last"}]
                                )
                            else:
                                self.assertNotIn("prefix", await reply.text())
                        self.assertEqual(engine.await_count, 2)
                        self.assertTrue(decoder.await_args.kwargs["local_file"])
        finally:
            await runner.cleanup()
            sock.close()


@unittest.skipUnless(sys.platform == "darwin", "requires Core Audio")
class DecoderChecks(unittest.IsolatedAsyncioTestCase):
    @classmethod
    def setUpClass(cls):
        folder = tempfile.TemporaryDirectory()
        cls.addClassCleanup(folder.cleanup)
        work = Path(folder.name)
        cls.decoder = work / "decode-m4a"
        subprocess.run(
            ["xcrun", "clang++", "-std=c++17", "-Wall", "-Wextra", "-Werror", "-O2",
             "-framework", "AudioToolbox", ROOT / "native/decode-m4a.cpp", "-o", cls.decoder],
            check=True,
            timeout=60,
        )
        cls.clips = {}
        for count in (30_000, 30_020, 55_000, 60_000, 60_020):
            wav = work / "input.wav"
            aac = work / "clip.m4a"
            with wave.open(str(wav), "wb") as writer:
                writer.setparams((1, 2, 24_000, 0, "NONE", "not compressed"))
                writer.writeframes(bytes(count * 48))
            subprocess.run(
                ["/usr/bin/afconvert", "-f", "m4af", "-d", "aac@24000", "-c", "1", "-b", "48000", wav, aac],
                check=True,
                timeout=15,
            )
            cls.clips[count] = aac.read_bytes()
            aac.unlink()

    async def test_local_only_extension(self):
        for ms, data in self.clips.items():
            for local_file in [False, True]:
                with self.subTest(ms=ms, local=local_file):
                    if ms > (60_000 if local_file else 30_000):
                        with self.assertRaises(ServiceFailure):
                            await decode_m4a(data, self.decoder, local_file=local_file)
                    else:
                        decoded = await decode_m4a(data, self.decoder, local_file=local_file)
                        self.assertEqual(len(decoded), ms * 32)
                        self.assertFalse(any(decoded))


if __name__ == "__main__":
    unittest.main()
