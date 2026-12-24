#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Foreground loopback adapter to one operator-controlled, isolated llama.cpp server."""

from __future__ import annotations

import argparse
import asyncio
import contextlib
import hashlib
import hmac
import json
import logging
import math
import os
import re
import secrets
import signal
import socket
import stat
import sys
import tempfile
from pathlib import Path

from aiohttp import ClientError, ClientSession, ClientTimeout, DummyCookieJar, UnixConnector, web

MODEL_ID = "vey-local"
INPUT_LIMIT = 512 * 1024
OUTPUT_LIMIT = 2 * 1024 * 1024
TOKEN_LIMIT = 2048
MODEL_DIGEST = "9465e63a22add5354d9bb4b99e90117043c7124007664907259bd16d043bb031"
HEADERS = {"Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"}


def check(condition: bool) -> None:
    if not condition:
        raise ValueError("Unsupported local request")


def secure_token(file: Path) -> str:
    """One local credential, generated once and never passed to the engine."""
    file = file.expanduser().absolute()
    file.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    directory = file.parent.lstat()
    if not stat.S_ISDIR(directory.st_mode) or directory.st_uid != os.getuid() or directory.st_mode & 0o077:
        raise PermissionError("Use a private local folder")
    try:
        fd = os.open(file, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    except FileExistsError:
        pass
    else:
        with os.fdopen(fd, "w", encoding="ascii") as stream:
            stream.write(secrets.token_urlsafe(32) + "\n")
    with os.fdopen(os.open(file, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as stream:
        item = os.fstat(stream.fileno())
        if (
            not stat.S_ISREG(item.st_mode)
            or item.st_uid != os.getuid()
            or item.st_mode & 0o077
            or item.st_nlink != 1
            or item.st_size > 130
        ):
            raise PermissionError("Use a private local file")
        key = stream.read(131).decode("ascii").strip()
    if not re.fullmatch(r"[0-9A-Za-z_-]{32,128}", key):
        raise ValueError("Invalid local credential")
    return key


def members(pairs):
    obj = dict(pairs)
    check(len(pairs) == len(obj))
    return obj


def validate_tree(item, depth=0):
    check(depth <= 20)
    if isinstance(item, str):
        check("\0" not in item)
        item.encode("utf-8")
    elif isinstance(item, list):
        check(len(item) <= 512)
        for element in item:
            validate_tree(element, depth + 1)
    elif isinstance(item, dict):
        check(len(item) <= 512)
        for key, value in item.items():
            validate_tree(key, depth + 1)
            validate_tree(value, depth + 1)
    elif isinstance(item, float):
        check(math.isfinite(item))


def packet(raw: bytes) -> dict:
    """Build only the text-completion subset. The operator chooses the process, model and limits."""
    check(0 < len(raw) <= INPUT_LIMIT)
    body = json.loads(raw.decode("utf-8"), object_pairs_hook=members)
    check(type(body) is dict and body.get("model") == MODEL_ID)
    check(set(body) <= {
        "model", "messages", "stream", "tools", "tool_choice", "parallel_tool_calls", "stream_options",
        "temperature", "top_p", "top_k", "max_tokens", "max_completion_tokens", "seed",
        "frequency_penalty", "presence_penalty", "store",
    })
    check(body.get("store", False) is False)
    body.pop("store", None)
    validate_tree(body)
    check(type(body.get("stream", False)) is bool)
    check(type(body.get("parallel_tool_calls", False)) is bool)
    if "stream_options" in body:
        opt = body["stream_options"]
        check(type(opt) is dict and set(opt) == {"include_usage"} and type(opt["include_usage"]) is bool)
    messages = body.get("messages")
    check(isinstance(messages, list) and 1 <= len(messages) <= 192)
    for message in messages:
        check(type(message) is dict and set(message) <= {
            "role", "content", "name", "tool_calls", "tool_call_id",
        })
        role = message.get("role")
        check(role in ("system", "developer", "user", "assistant", "tool"))
        check(type(message.get("content")) is str or (
            role == "assistant" and message.get("content") is None and message.get("tool_calls")))
        if "tool_calls" in message:
            calls = message["tool_calls"]
            check(role == "assistant" and type(calls) is list and 1 <= len(calls) <= 24)
            for call in calls:
                check(isinstance(call, dict) and call.get("type") == "function")
                fun = call.get("function")
                check(type(fun) is dict and type(fun.get("name")) is str and type(fun.get("arguments")) is str)
    if "tools" in body:
        tools = body["tools"]
        check(isinstance(tools, list) and len(tools) <= 32)
        for tool in tools:
            check(type(tool) is dict and tool.get("type") == "function")
            definition = tool.get("function")
            check(type(definition) is dict and isinstance(definition.get("name"), str))
            check(isinstance(definition.get("parameters", {}), dict))
    check(body.get("tool_choice", "auto") in ("auto", "none"))
    for key, limits in {
        "temperature": (0, 2), "top_p": (0, 1), "top_k": (0, 1000),
        "presence_penalty": (-2, 2), "frequency_penalty": (-2, 2), "seed": (-1, 4294967295),
    }.items():
        if key in body:
            value = body[key]
            check(type(value) in (int, float) and limits[0] <= value <= limits[1])
            if key in ("top_k", "seed"):
                check(type(value) is int)
    # A compatible gateway profile can carry a host-supplied legacy limit
    # alongside a default completion cap. Honor both, never raise either.
    limits = [TOKEN_LIMIT]
    for parameter in ("max_tokens", "max_completion_tokens"):
        if parameter in body:
            requested = body.pop(parameter)
            check(type(requested) is int and requested > 0)
            limits.append(requested)
    body["max_tokens"] = min(limits)
    body["cache_prompt"] = False
    return body


def application(port: int, key: str, client: ClientSession) -> web.Application:
    check(1024 <= port <= 65535 and re.fullmatch(r"[0-9A-Za-z_-]{32,128}", key) is not None)
    busy = asyncio.Lock()
    authority = f"127.0.0.1:{port}"
    expected = ("Bearer " + key).encode("ascii")

    @web.middleware
    async def authorize(request, handler):
        transport = request.transport
        peer = transport.get_extra_info("peername") if transport else None
        address = transport.get_extra_info("sockname") if transport else None
        if (
            not address or address[:2] != ("127.0.0.1", port)
            or not peer or peer[0] != "127.0.0.1"
            or request.headers.getall("Host", []) != [authority]
            or any(x in request.headers for x in ("Origin", "Forwarded", "X-Forwarded-For", "Sec-Fetch-Site"))
        ):
            raise web.HTTPForbidden(headers=HEADERS)
        auth = request.headers.getall("Authorization", [])
        if len(auth) != 1 or not hmac.compare_digest(auth[0].encode(), expected):
            raise web.HTTPUnauthorized(headers=HEADERS)
        if request.raw_path not in ("/v1/models", "/v1/chat/completions"):
            raise web.HTTPNotFound(headers=HEADERS)
        return await handler(request)

    async def models(request):
        return web.json_response(
            {"object": "list", "data": [{"id": MODEL_ID, "object": "model", "owned_by": "local"}]},
            headers=HEADERS,
        )

    async def complete(request):
        if request.content_type != "application/json" or request.headers.get("Content-Encoding", "identity") != "identity":
            raise web.HTTPUnsupportedMediaType(headers=HEADERS)
        length = request.content_length
        if length is None or length < 1 or length > INPUT_LIMIT:
            raise web.HTTPRequestEntityTooLarge(max_size=INPUT_LIMIT, actual_size=length or 0, headers=HEADERS)
        if busy.locked():
            raise web.HTTPTooManyRequests(headers=HEADERS)
        async with busy:
            try:
                async with asyncio.timeout(10):
                    raw = await request.read()
                check(len(raw) == length)
                body = packet(raw)
            except (ValueError, TypeError, UnicodeError, OverflowError, RecursionError):
                raise web.HTTPBadRequest(text="Unsupported text request", headers=HEADERS) from None
            except TimeoutError:
                raise web.HTTPRequestTimeout(headers=HEADERS) from None
            response = None
            try:
                async with client.post(
                    "http://localhost/v1/chat/completions",
                    json=body, allow_redirects=False,
                ) as answer:
                    if answer.status != 200:
                        status = answer.status if answer.status in (400, 413, 422, 429, 503) else 502
                        return web.json_response(
                            {"error": {"message": "The local model could not complete the request."}},
                            status=status, headers=HEADERS,
                        )
                    expected_type = "text/event-stream" if body.get("stream") else "application/json"
                    if answer.content_type != expected_type:
                        raise web.HTTPBadGateway(headers=HEADERS)
                    response = web.StreamResponse(status=200, headers=HEADERS)
                    response.content_type = expected_type
                    await response.prepare(request)
                    total = 0
                    async for part in answer.content.iter_chunked(16384):
                        total += len(part)
                        if total > OUTPUT_LIMIT:
                            raise OSError("Response limit")
                        await response.write(part)
                    await response.write_eof()
                    return response
            except (TimeoutError, OSError, ClientError):
                if response is not None and response.prepared:
                    # Truncated streams must not be mistaken for successful completions.
                    if request.transport:
                        request.transport.close()
                    return response
                raise web.HTTPBadGateway(headers=HEADERS) from None

    app = web.Application(client_max_size=INPUT_LIMIT, middlewares=[authorize],
                          handler_args={"auto_decompress": False, "max_line_size": 4096, "max_field_size": 4096})
    app.router.add_get("/v1/models", models, allow_head=False)
    app.router.add_post("/v1/chat/completions", complete)
    return app


def engine_args(executable: Path, model: Path, sock: Path, cpu: bool) -> list[str]:
    args = [
        str(executable), "--model", str(model), "--alias", MODEL_ID,
        "--host", str(sock), "--offline", "--log-disable", "--no-ui", "--no-slots",
        "--no-mmproj", "--no-context-shift", "--no-cache-prompt",
        "--no-cache-idle-slots", "--cache-ram", "0", "--fit", "off",
        "--threads", "3", "--threads-batch", "3", "--threads-http", "2",
        "--parallel", "1", "--ctx-size", "8192", "--batch-size", "128", "--ubatch-size", "64",
        "--no-warmup", "--no-repack", "--ctx-checkpoints", "0",
        "--cache-type-k", "q8_0", "--cache-type-v", "q8_0", "--flash-attn", "on",
        "--n-predict", str(TOKEN_LIMIT), "--reasoning", "off", "--jinja",
        "--temp", "0.7", "--top-p", "0.8", "--top-k", "20",
    ]
    if cpu:
        args.extend(["--device", "none", "--n-gpu-layers", "0", "--no-kv-offload"])
    else:
        args.extend(["--n-gpu-layers", "99"])
    return args


@contextlib.asynccontextmanager
async def engine(executable: Path, model: Path, cpu: bool, stop: asyncio.Event):
    with tempfile.TemporaryDirectory(prefix="vey-text-", dir="/tmp") as folder:
        work = Path(folder)
        sock = work / "model.sock"
        command = engine_args(executable, model, sock, cpu)
        child = await asyncio.create_subprocess_exec(
            *command, cwd=work, stdin=asyncio.subprocess.DEVNULL,
            stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL,
            start_new_session=True, env={
                "HOME": folder, "TMPDIR": folder, "CFFIXED_USER_HOME": folder,
                "PATH": os.defpath, "LANG": "en_US.UTF-8",
            },
        )
        try:
            timeout = ClientTimeout(total=155, connect=4, sock_read=95)
            async with ClientSession(
                connector=UnixConnector(path=str(sock), limit=1), trust_env=False,
                cookie_jar=DummyCookieJar(), auto_decompress=False, timeout=timeout,
            ) as client:
                async with asyncio.timeout(60):
                    while True:
                        if stop.is_set():
                            raise asyncio.CancelledError()
                        if child.returncode is not None:
                            raise RuntimeError("Local engine exited")
                        if sock.exists() and stat.S_ISSOCK(sock.lstat().st_mode):
                            try:
                                async with client.get(
                                    "http://localhost/health", allow_redirects=False,
                                    timeout=ClientTimeout(total=2),
                                ) as response:
                                    if response.status == 200 and (await response.json()).get("status") == "ok":
                                        break
                            except (OSError, TimeoutError, ClientError):
                                pass
                        await asyncio.sleep(0.12)
                yield child, client
        finally:
            if child.returncode is None:
                with contextlib.suppress(ProcessLookupError):
                    child.terminate()
                try:
                    await asyncio.wait_for(child.wait(), timeout=4)
                except TimeoutError:
                    with contextlib.suppress(ProcessLookupError):
                        child.kill()
                    await child.wait()


async def main_task(options):
    # Reserve the one local port before loading any weights. A second launcher
    # must not temporarily double the memory footprint of the first one.
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
        listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        listener.bind(("127.0.0.1", options.port))
        listener.setblocking(False)
        await serve(options, listener)


async def serve(options, listener):
    keyfile = options.token_file.expanduser().absolute()
    server = options.server.expanduser().resolve(strict=True)
    model = options.model.expanduser().resolve(strict=True)
    for path in (server, model):
        if not path.is_file() or path.stat().st_mode & 0o022 or path.stat().st_uid not in (0, os.getuid()):
            raise PermissionError("Model and binary must have trusted owners and permissions")
    if not os.access(server, os.X_OK) or model.stat().st_size != 639446688:
        raise ValueError("Unexpected model or binary")
    with model.open("rb") as source:
        if hashlib.file_digest(source, "sha256").hexdigest() != MODEL_DIGEST:
            raise ValueError("Unexpected model digest")
    token = secure_token(keyfile)
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        loop.add_signal_handler(sig, stop.set)
    async with engine(server, model, options.cpu, stop) as (child, client):
        if stop.is_set():
            return
        app = application(options.port, token, client)
        runner = web.AppRunner(app, access_log=None, handler_cancellation=True, shutdown_timeout=2)
        try:
            await runner.setup()
            await web.SockSite(runner, listener).start()
            print(f"READY http://127.0.0.1:{options.port}/v1   OpenAI Chat Completions / {MODEL_ID}", flush=True)
            print("Key file:", keyfile, flush=True)
            print("Press Control-C to stop both processes.", flush=True)
            stopped = asyncio.create_task(stop.wait())
            ended = asyncio.create_task(child.wait())
            try:
                await asyncio.wait((stopped, ended), return_when=asyncio.FIRST_COMPLETED)
                if not stop.is_set():
                    raise RuntimeError("Local model stopped")
            finally:
                stopped.cancel()
                ended.cancel()
                await asyncio.gather(stopped, ended, return_exceptions=True)
        finally:
            await runner.cleanup()


def main():
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("--server", type=Path, required=True)
    options.add_argument("--model", type=Path, required=True)
    options.add_argument("--token-file", type=Path, default=Path.home() / ".config/vey-text/access.key")
    options.add_argument("--cpu", action="store_true")
    options.add_argument("--port", type=int, default=19648)
    args = options.parse_args()
    if sys.platform != "darwin" or not 1024 <= args.port <= 65535:
        options.error("Use macOS and a nonprivileged local port")
    os.umask(0o077)
    logging.getLogger("aiohttp.server").disabled = True
    try:
        asyncio.run(main_task(args))
    except (KeyboardInterrupt, asyncio.CancelledError):
        pass
    except (OSError, ValueError, RuntimeError, TimeoutError, ClientError):
        options.exit(1, "Check your engine build, model digest, key folder, memory and local port. Try --cpu.\n")


if __name__ == "__main__":
    main()
