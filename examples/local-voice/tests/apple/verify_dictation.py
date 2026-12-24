#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Test recorded dictation with the production HTTP handler and Core Audio decoder."""

import argparse
import asyncio
import json
import os
import re
import secrets
import socket
import subprocess
import sys
import tempfile
import wave
from contextlib import asynccontextmanager
from pathlib import Path

from aiohttp import web
from aiohttp.test_utils import TestServer

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from certs import create
from verify import ROOT, Failure, check, environment, terminate

BRIDGE = ROOT / "examples/local-voice"


def make_files(work: Path) -> None:
    # One second of mono signed PCM16, then encode exactly as 24 kHz mono AAC.
    with wave.open(str(work / "silence.wav"), "wb") as output:
        output.setparams((1, 2, 24_000, 24_000, "NONE", "not compressed"))
        output.writeframes(bytes(48_000))
    subprocess.run(
        [
            "/usr/bin/afconvert",
            "-f",
            "m4af",
            "-d",
            "aac@24000",
            "-c",
            "1",
            "-b",
            "48000",
            "silence.wav",
            "silence.m4a",
        ],
        cwd=work,
        env=environment(work),
        stdin=subprocess.DEVNULL,
        check=True,
        timeout=15,
    )
    signature = bytes([0, 0, 0, 12]) + b"ftypM4A "
    (work / "malformed.m4a").write_bytes(signature)
    (work / "invalid.m4a").write_bytes(bytes(12))
    with (work / "oversized.m4a").open("wb") as large:
        large.write(signature)
        large.truncate(2 * 1024 * 1024 + 1)


class Peer:
    def __init__(self, process, port: int, token: str, work: Path):
        self.process = process
        self.port = port
        self.token = token
        self.work = work
        self.size = (work / "silence.m4a").stat().st_size

    async def event(self, *expected):
        record = await asyncio.wait_for(self.process.stdout.readline(), 5)
        if not record or json.loads(record) != list(expected):
            raise Failure(f"unexpected {expected[0]} observation")

    async def request(self, mode):
        listing = mode in ("models", "models-rejected")
        authorized = mode not in ("models-rejected", "bad-token", "missing-token")
        size = {"bad-container": 12, "too-large": 2 * 1024 * 1024 + 1}.get(mode, self.size)
        await self.event("request", True, authorized, listing, not listing, 0 if listing else size)

    def select(self, mode):
        (self.work / "scenario").write_text(mode, encoding="ascii")

    async def single(self, mode):
        self.select(mode)
        token = secrets.token_urlsafe(32) if mode == "models-rejected" else self.token
        await check(self.work / "interop", self.work, token, self.port, mode)
        # Local rejections must produce no server event. Any unexpected event
        # will fail the next ordered check or the empty-pipe check at shutdown.
        if mode not in ("bad-root", "bad-host", "invalid-file"):
            await self.request(mode)
            if mode in ("roundtrip", "after-cancel", "no-speech", "upstream-failure"):
                await self.event("pcm", 32_000, True)
            expected = {
                "models-rejected": 401,
                "bad-token": 401,
                "missing-token": 401,
                "bad-model": 400,
                "bad-container": 502,
                "too-large": 413,
                "no-speech": 422,
                "upstream-failure": 502,
            }.get(mode, 200)
            await self.event("response", expected, True)
        print(f"dictation   PASS {mode}", flush=True)

    async def cancel(self):
        self.select("cancel")
        client = asyncio.create_task(
            check(self.work / "interop", self.work, self.token, self.port, "cancel")
        )
        try:
            await self.request("cancel")
            await self.event("pcm", 32_000, True)
            await check(self.work / "interop", self.work, self.token, self.port, "busy")
            await self.request("busy")
            await self.event("response", 429, True)
            (self.work / "stop-request").touch(exist_ok=False)
            await client
            await self.event("cancelled")
        finally:
            if not client.done():
                await asyncio.gather(client, return_exceptions=True)
        print(
            "dictation   PASS 429, client cancellation and server-side recognition cancellation",
            flush=True,
        )


@asynccontextmanager
async def listen(work: Path, token: str, leaf="server"):
    proc = await asyncio.create_subprocess_exec(
        sys.executable,
        "-IB",
        str(HERE / "dictation_fixture.py"),
        leaf,
        cwd=work,
        env=environment(work) | {"VEY_BRIDGE_TOKEN": token},
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    try:
        line = await asyncio.wait_for(proc.stdout.readline(), 20)
        ready = re.fullmatch(rb"READY 127\.0\.0\.1 (\d{1,5})\r?\n", line)
        if not ready:
            raise Failure("production HTTPS fixture failed to start")
        yield Peer(proc, int(ready[1]), token, work)
    finally:
        await terminate(proc)
    if proc.returncode != 0 or await proc.stdout.read():
        raise Failure("fixture returned an unexpected event or did not exit cleanly")


async def service_entrypoint(work: Path) -> None:
    # Guard the real command-line path with a disposable upstream. Digital
    # silence must return HTTP 422 without a single HTTP request to Whisper.
    received = 0

    async def unexpected(_):
        nonlocal received
        received += 1
        raise web.HTTPBadGateway()

    sentinel = web.Application()
    sentinel.router.add_route("*", "/{path:.*}", unexpected)
    async with TestServer(sentinel, host="127.0.0.1") as endpoint:
        token = secrets.token_urlsafe(32)
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            port = listener.getsockname()[1]
        proc = await asyncio.create_subprocess_exec(
            sys.executable,
            "-B",
            "-m",
            "vey_voice",
            "--dictation-only",
            "--host",
            "127.0.0.1",
            "--port",
            str(port),
            "--cert",
            str(work / "server.pem"),
            "--key",
            str(work / "server-key.pem"),
            "--decoder",
            str(work / "decode-m4a"),
            env=environment(work)
            | {"VEY_BRIDGE_TOKEN": token, "VEY_WHISPER_URL": str(endpoint.make_url("/inference"))},
            cwd=BRIDGE,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        try:
            line = await asyncio.wait_for(proc.stdout.readline(), 20)
            ready = re.fullmatch(rb"READY 127\.0\.0\.1 (\d{1,5})\r?\n", line)
            if not ready or int(ready[1]) != port:
                raise Failure("recorded dictation did not start on its assigned loopback port")
            await check(work / "interop", work, token, port, "models")
            await check(work / "interop", work, token, port, "no-speech")
        finally:
            await terminate(proc)
        if proc.returncode != 0 or received:
            raise Failure("recorded dictation failed to isolate silence or exit cleanly")
    print("dictation   PASS CLI silence was withheld from the local recognizer", flush=True)


async def suite(work: Path) -> None:
    create(work, environment(work))
    make_files(work)
    token = secrets.token_urlsafe(32)
    async with listen(work, token) as peer:
        for mode in (
            "bad-root",
            "models",
            "models-rejected",
            "bad-token",
            "missing-token",
            "bad-model",
            "invalid-file",
            "bad-container",
            "too-large",
            "roundtrip",
            "no-speech",
            "upstream-failure",
        ):
            await peer.single(mode)
        await peer.cancel()
        await peer.single("after-cancel")
    async with listen(work, token, "mismatch") as peer:
        await peer.single("bad-host")
    await service_entrypoint(work)


def main() -> int:
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ios", action="store_true")
    options = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="vey-apple-dictation-") as name:
        work = Path(name)
        command = ["/bin/bash", str(HERE / "build.sh"), name]
        subprocess.run([*command, "macos", "dictation"], check=True, env=environment(work))
        if options.ios:
            subprocess.run([*command, "ios", "dictation"], check=True, env=environment(work))
            print("Dictation iOS device and simulator target type checks passed.", flush=True)
        subprocess.run(
            [
                "xcrun",
                "clang++",
                "-std=c++17",
                "-O2",
                "-Wall",
                "-Wextra",
                "-Werror",
                "-mmacosx-version-min=14.0",
                "-framework",
                "AudioToolbox",
                str(BRIDGE / "native/decode-m4a.cpp"),
                "-o",
                str(work / "decode-m4a"),
            ],
            check=True,
            env=environment(work),
        )
        try:
            asyncio.run(suite(work))
        except Failure as error:
            print(str(error), file=sys.stderr)
            return 1
    print("All dictation checks passed. Temporary materials removed.", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
