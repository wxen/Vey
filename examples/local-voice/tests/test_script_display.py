# SPDX-License-Identifier: MIT
"""Exercise local script selection, byte limits and transcript ordering with synthetic strings."""

import asyncio
import ctypes
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
os.environ["ORT_DISABLE_TELEMETRY"] = "1"
sys.path.insert(0, str(ROOT))
from loguru import logger

logger.disable("pipecat")
from vey_voice.dictation import alternatives, application
from vey_voice.script_display import profile


def rejected(action):
    try:
        action()
    except (ValueError, OSError):
        return
    raise AssertionError("Unexpected acceptance")


async def test_adapter(render):
    from unittest.mock import AsyncMock, patch

    from aiohttp import ClientSession, web

    sample = "歡迎您使用這個軟體"
    token = "A" * 40

    async def transcribe(_):
        return sample

    # Reserve a loopback port and pass the same socket to aiohttp.
    import socket

    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.listen()
    rejected(lambda: application(token, transcribe, Path(sys.executable), render=render))
    app = application(token, transcribe, Path(sys.executable), local_port=port, render=render)
    runner = web.AppRunner(app, access_log=None)
    await runner.setup()
    local = f"http://127.0.0.1:{port}/v1/listen"
    params = {"model": "whisper-local", "detect_language": "true", "smart_format": "true"}
    headers = {"Authorization": "Token " + token, "Content-Type": "audio/mp4"}
    try:
        await web.SockSite(runner, sock).start()
        with patch("vey_voice.dictation.decode_m4a", new=AsyncMock(return_value=b"fixture")):
            async with ClientSession(trust_env=False) as client:
                async with client.post(local, params=params, data=b"inert sample", headers=headers) as response:
                    assert response.status == 200 and response.headers["Cache-Control"] == "no-store"
                    result = await response.json()
                    items = result["results"]["channels"][0]["alternatives"]
                    assert items == [{"transcript": render(sample)}, {"transcript": sample}]
                async with client.post(local, params={**params, "language": "zh-Hans"},
                                       data=b"inert sample", headers=headers) as response:
                    assert response.status == 400
                async with client.post(local, params=params, headers={**headers, "Origin": "https://example.org"},
                                       data=b"inert sample") as response:
                    assert response.status == 403
    finally:
        await runner.cleanup()
        sock.close()


def checks():
    raw = "品質與資料"
    only = [{"transcript": raw}]
    for value in ("auto", "en", "ja", "zh", "zh-Hant"):
        assert profile(value, None) == ("zh" if value == "zh-Hant" else value, None)
        rejected(lambda: profile(value, Path("not-used.dylib")))
    rejected(lambda: profile("zh-Hans", None))
    rejected(lambda: profile("unrecognized", None))
    assert alternatives(raw, None) == only
    assert alternatives(raw, lambda s: s) == only
    assert alternatives(raw, lambda _: " ") == only
    assert alternatives(raw, lambda _: "語" * 3000) == only
    assert alternatives(raw, lambda _: "A\x00B") == only
    assert alternatives(raw, lambda _: "质量与资料") == [{"transcript": "质量与资料"}, *only]

    def fails(_):
        raise ValueError("processing failure")

    assert alternatives(raw, fails) == only
    asyncio.run(test_adapter(lambda _: "欢迎您使用这个软体"))
    if sys.platform != "darwin":
        print("Selection, fallback and local response checks passed. Native rendering needs macOS.")
        return
    with tempfile.TemporaryDirectory() as directory:
        lib = Path(directory) / "libVeySimplified.dylib"
        subprocess.run(
            ["xcrun", "clang++", "-dynamiclib", "-std=c++17", "-O2", "-fobjc-arc", "-fvisibility=hidden",
             "-Wall", "-Wextra", "-Werror", "-framework", "Foundation",
             ROOT / "native/simplified.mm", "-o", lib],
            check=True,
        )
        lib.chmod(0o755)
        lang, render = profile("zh-Hans", lib)
        assert lang == "zh" and render is not None
        assert render(raw) == "品质与资料"
        assert render("🌙 預約 A×21，體驗與藝術") == "🌙 预约 A×21，体验与艺术"
        assert render("Data 12 / test") == "Data 12 / test"
        assert render("a" * 8192) == "a" * 8192
        assert render("學" * 3000) == "學" * 3000
        assert render("學\x00文") == "學\x00文"
        call = ctypes.CDLL(str(lib)).vey_simplified_utf8
        call.argtypes = [ctypes.c_char_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_char), ctypes.c_size_t]
        call.restype = ctypes.c_size_t
        out = ctypes.create_string_buffer(16)
        for data, length, capacity in [(b"x", 1, 0), (b"\xff", 1, 16), (b"abc", 3, 2),
                                       (b"A\x00B", 3, 16), (None, 1, 16), (b"x", 9000, 16)]:
            assert call(data, length, out, capacity) == 0
        assert out.raw == bytes(16)
        asyncio.run(test_adapter(render))
        lib.chmod(0o775)
        rejected(lambda: profile("zh-Hans", lib))
    print("Native zh-Hans, controls, failure fallback, byte caps, authorization and raw alternatives passed")


if __name__ == "__main__":
    checks()
