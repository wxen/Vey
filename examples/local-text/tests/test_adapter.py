# SPDX-License-Identifier: MIT
"""Local contract tests against an isolated Unix socket. No model, account or microphone."""
from __future__ import annotations

import asyncio
import json
import os
import secrets
import socket
import stat
import sys
import tempfile
import unittest
from pathlib import Path

from aiohttp import ClientSession, UnixConnector, web

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from server import MODEL_ID, TOKEN_LIMIT, application, engine_args, packet, secure_token


def sample(text="fixture", **options):
    return {"model": MODEL_ID, "messages": [{"role": "user", "content": text}], **options}


def pack(value):
    return packet(json.dumps(value, allow_nan=True).encode())


class Settings(unittest.TestCase):
    def test_token(self):
        with tempfile.TemporaryDirectory() as raw:
            directory = Path(raw)
            access = directory / "private" / "key"
            key = secure_token(access)
            self.assertEqual(key, secure_token(access))
            self.assertEqual(len(key), 43)
            self.assertEqual(stat.S_IMODE(access.stat().st_mode), 0o600)
            self.assertEqual(stat.S_IMODE(access.parent.stat().st_mode), 0o700)
            linked = directory / "linked"
            linked.symlink_to(access)
            with self.assertRaises(OSError):
                secure_token(linked)
            os.link(access, directory / "extra")
            with self.assertRaises(PermissionError):
                secure_token(access)
            (directory / "extra").unlink()
            access.chmod(0o644)
            with self.assertRaises(PermissionError):
                secure_token(access)
            access.chmod(0o600)
            access.parent.chmod(0o755)
            with self.assertRaises(PermissionError):
                secure_token(access)

    def test_engine_flags(self):
        for cpu in (True, False):
            args = engine_args(Path("native"), Path("test"), Path("/tmp/scratch.sock"), cpu)
            self.assertEqual(args[args.index("--host") + 1], "/tmp/scratch.sock")
            self.assertEqual(args[args.index("--parallel") + 1], "1")
            self.assertEqual(args[args.index("--reasoning") + 1], "off")
            self.assertTrue({"--offline", "--no-ui", "--no-cache-prompt", "--no-slots"} <= set(args))
            self.assertFalse({"--agent", "--mcp", "--tools", "--port", "--api-key", "--metrics"} & set(args))

    def test_limits(self):
        for a, b, wanted in ((8192, 180, 180), (55, 128, 55), (8192, 65536, TOKEN_LIMIT)):
            rendered = pack(sample(max_tokens=a, max_completion_tokens=b))
            self.assertEqual(rendered["max_tokens"], wanted)
            self.assertNotIn("max_completion_tokens", rendered)
            self.assertFalse(rendered["cache_prompt"])
        for value in (-1, 0, 1.3, False, "20"):
            with self.assertRaises(ValueError):
                pack(sample(max_tokens=value))
        for raw in (b"", b"[]", b'{"key":"x","key":"y"}', b"\xff"):
            with self.assertRaises(ValueError):
                packet(raw)

    def test_text_only(self):
        for change in (
            {"model": "other"}, {"messages": []}, {"stream": 1}, {"seed": 3.5}, {"temperature": float("nan")},
            {"messages": [{"role": "user", "content": [{"type": "image_url", "image_url": {}}]}]},
            {"messages": [{"role": "user", "content": "a\x00b"}]}, {"store": True},
            {"chat_template": "external"}, {"tools": [{"type": "web_search"}]}, {"n": 4},
            {"stream_options": {"include_usage": 1}}, {"cache_prompt": True}, {"model_path": "other"},
        ):
            with self.assertRaises(ValueError):
                pack(sample() | change)

    def test_function_definition(self):
        tools = [{"type": "function", "function": {"name": "calculate", "parameters": {"type": "object"}}}]
        built = pack(sample(tools=tools, stream=True, stream_options={"include_usage": True}))
        self.assertEqual(built["tools"], tools)
        self.assertTrue(built["stream"])


class Local(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.key = secrets.token_urlsafe(32)
        self.auth = {"Authorization": "Bearer " + self.key}
        self.requests = []
        self.working = asyncio.Event()
        self.release = asyncio.Event()
        self.cancelled = asyncio.Event()
        self.directory = tempfile.TemporaryDirectory(prefix="vey-check-", dir="/tmp")
        path = str(Path(self.directory.name) / "test.sock")
        self.addCleanup(self.directory.cleanup)
        upstream = web.Application()
        upstream.router.add_post("/v1/chat/completions", self.serve)
        upstream_runner = web.AppRunner(upstream, access_log=None, handler_cancellation=True, shutdown_timeout=1)
        await upstream_runner.setup()
        self.addAsyncCleanup(upstream_runner.cleanup)
        await web.UnixSite(upstream_runner, path).start()
        private = ClientSession(connector=UnixConnector(path=path, limit=1), trust_env=False)
        self.addAsyncCleanup(private.close)
        sock = socket.socket()
        self.addCleanup(sock.close)
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        self.root = f"http://127.0.0.1:{port}"
        self.url = self.root + "/v1/chat/completions"
        adapter = application(port, self.key, private)
        runner = web.AppRunner(adapter, access_log=None, handler_cancellation=True, shutdown_timeout=1)
        await runner.setup()
        self.addAsyncCleanup(runner.cleanup)
        await web.SockSite(runner, sock).start()
        self.http = ClientSession(trust_env=False)
        self.addAsyncCleanup(self.http.close)

    async def serve(self, request):
        self.assertNotIn("Authorization", request.headers)
        value = await request.json()
        self.requests.append(value)
        mode = value["messages"][0]["content"]
        if mode == "error":
            return web.json_response({"secret": "must-not-leave"}, status=503)
        if mode == "redirect":
            raise web.HTTPFound("/hidden")
        if mode == "wait":
            self.working.set()
            await self.release.wait()
        if value.get("stream"):
            result = web.StreamResponse(headers={"Content-Type": "text/event-stream"})
            await result.prepare(request)
            await result.write(b"data: first\n\n")
            if mode == "cancel":
                try:
                    await self.release.wait()
                except asyncio.CancelledError:
                    self.cancelled.set()
                    raise
            await result.write(b"data: [DONE]\n\n")
            return result
        return web.json_response({"choices": [{"message": {"content": "ok"}}]})

    async def test_access(self):
        for supplied, status in (
            ({}, 401), ({"Authorization": "Bearer bad"}, 401), (self.auth | {"Origin": "null"}, 403),
            (self.auth | {"Host": "elsewhere.example"}, 403), (self.auth | {"Sec-Fetch-Site": "cross-site"}, 403),
            (self.auth | {"Forwarded": "for=127.0.0.1"}, 403), (self.auth, 200),
        ):
            async with self.http.get(self.root + "/v1/models", headers=supplied) as response:
                self.assertEqual(response.status, status)
                if status == 200:
                    self.assertEqual((await response.json())["data"][0]["id"], MODEL_ID)
                    self.assertEqual(response.headers["Cache-Control"], "no-store")
        for other in ("/slots", "/props", "/completion", "/v1/models?file=test", "/health", "/v1/embeddings"):
            async with self.http.get(self.root + other, headers=self.auth) as response:
                self.assertEqual(response.status, 404)
        self.assertEqual(self.requests, [])

    async def test_response(self):
        async with self.http.post(self.url, headers=self.auth, json=sample()) as answer:
            self.assertEqual(answer.status, 200)
            self.assertEqual((await answer.json())["choices"][0]["message"]["content"], "ok")
            self.assertEqual(answer.headers["Cache-Control"], "no-store")
        async with self.http.post(self.url, headers=self.auth, json=sample(stream=True)) as answer:
            self.assertEqual(answer.content_type, "text/event-stream")
            self.assertEqual(await answer.read(), b"data: first\n\ndata: [DONE]\n\n")
        self.assertEqual(len(self.requests), 2)

    async def test_errors(self):
        for mode, status in (("error", 503), ("redirect", 502)):
            async with self.http.post(self.url, headers=self.auth, json=sample(mode)) as reply:
                self.assertEqual(reply.status, status)
                self.assertNotIn(b"must-not-leave", await reply.read())
                self.assertNotIn("Location", reply.headers)
        async with self.http.post(self.url, headers=self.auth, data=b"not a request") as reply:
            self.assertEqual(reply.status, 415)
        async with self.http.post(self.url, headers=self.auth, json=sample(store=True)) as reply:
            self.assertEqual(reply.status, 400)
        self.assertEqual(len(self.requests), 2)

    async def test_concurrency(self):
        first = asyncio.create_task(self.http.post(self.url, headers=self.auth, json=sample("wait")))
        await asyncio.wait_for(self.working.wait(), 2)
        async with self.http.post(self.url, headers=self.auth, json=sample("second")) as blocked:
            self.assertEqual(blocked.status, 429)
        self.release.set()
        async with await first as response:
            self.assertEqual(response.status, 200)
        self.assertEqual(len(self.requests), 1)

    async def test_cancel(self):
        async with self.http.post(self.url, headers=self.auth, json=sample("cancel", stream=True)) as reply:
            self.assertEqual(await reply.content.readline(), b"data: first\n")
            reply.close()
        await asyncio.wait_for(self.cancelled.wait(), 2)
        async with self.http.post(self.url, headers=self.auth, json=sample()) as next_reply:
            self.assertEqual(next_reply.status, 200)


if __name__ == "__main__":
    unittest.main()
