#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Foreground-only Mac transcription service. No cloud, model chat or TTS dependency."""

from __future__ import annotations

import argparse
import asyncio
import logging
import os
import re
import secrets
import signal
import stat
import sys
from pathlib import Path

from aiohttp import web
from loguru import logger

logger.disable("pipecat")
HERE = Path(__file__).resolve().parent
os.environ["ORT_DISABLE_TELEMETRY"] = "1"
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "whisper"))

from probe_whisper import local_server
from vey_voice.dictation import application
from vey_voice.engines import Endpoint
from vey_voice.local_recording import transcribe_recording
from vey_voice.script_display import profile


def read_or_create(path: Path) -> str:
    """Require an owner-only folder. Refuse existing symlinks or permissive files."""
    path = path.expanduser().absolute()
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    folder = path.parent.lstat()
    if not stat.S_ISDIR(folder.st_mode) or folder.st_uid != os.getuid() or folder.st_mode & 0o077:
        raise PermissionError("Choose a private folder")
    try:
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    except FileExistsError:
        pass
    else:
        with os.fdopen(fd, "w", encoding="ascii") as stream:
            stream.write(secrets.token_urlsafe(32) + "\n")
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as stream:
        meta = os.fstat(stream.fileno())
        if (
            not stat.S_ISREG(meta.st_mode)
            or meta.st_uid != os.getuid()
            or meta.st_mode & 0o077
            or meta.st_nlink != 1
            or meta.st_size > 130
        ):
            raise PermissionError("Use an owner-only file")
        value = stream.read(131).decode("ascii").strip()
    if not re.fullmatch(r"[A-Za-z0-9_-]{32,128}", value):
        raise ValueError("Invalid local token")
    return value


async def run(options, token):
    language, render = profile(options.language, options.script_converter)
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        loop.add_signal_handler(sig, stop.set)
    with local_server(options.server, options.model, scoped=True) as child:
        recognition = Endpoint(child["inference_url"])

        async def on_clip(pcm):
            return await transcribe_recording(pcm, recognition, language)

        app = application(token, on_clip, options.decoder, local_port=options.port, render=render)
        runner = web.AppRunner(app, access_log=None, handler_cancellation=True, shutdown_timeout=3)
        await runner.setup()
        try:
            await web.TCPSite(runner, "127.0.0.1", options.port).start()
            print(f"READY http://127.0.0.1:{options.port}  Deepgram / whisper-local", flush=True)
            print("Key file:", options.token_file.expanduser(), flush=True)
            print("Press Control-C to stop both processes.", flush=True)
            await stop.wait()
        finally:
            await runner.cleanup()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--server", type=Path, required=True)
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--decoder", type=Path, required=True)
    parser.add_argument(
        "--language", default="auto", choices=["auto", "zh", "zh-Hans", "zh-Hant", "en", "ja"]
    )
    parser.add_argument("--script-converter", type=Path, help="Locally built zh-Hans library")
    parser.add_argument("--port", type=int, default=19647)
    parser.add_argument("--token-file", type=Path, default=Path.home() / ".config/vey-voice/access.key")
    options = parser.parse_args()
    if sys.platform != "darwin" or not 1024 <= options.port <= 65535:
        parser.error("This launcher requires macOS and a nonprivileged local port")
    if (options.language == "zh-Hans") != (options.script_converter is not None):
        parser.error("Use --language zh-Hans together with --script-converter")
    os.umask(0o077)
    logging.getLogger("aiohttp.server").disabled = True
    try:
        asyncio.run(run(options, read_or_create(options.token_file)))
    except KeyboardInterrupt:
        pass
    except (OSError, ValueError, RuntimeError):
        parser.exit(
            1, "Check the port, local model, decoder, recognizer and private key-file permissions.\n"
        )


if __name__ == "__main__":
    main()
