# SPDX-License-Identifier: MIT
"""A single-call TLS service speaking the narrow voice protocol used by Vey."""

from __future__ import annotations

import asyncio
import base64
import binascii
import hmac
import ipaddress
import json
import re
import signal
import ssl
from collections.abc import Callable
from pathlib import Path
from typing import Protocol

from aiohttp import WSMsgType, web

from .pipeline import Engines, Exchange, run_turn


class Gate(Protocol):
    async def feed(self, pcm24: bytes) -> tuple[bool, bytes | None]: ...
    async def close(self) -> None: ...


class InvalidEvent(Exception):
    pass


def decode_event(data: str) -> dict:
    def unique(entries):
        obj = dict(entries)
        if len(entries) != len(obj):
            raise InvalidEvent()
        return obj

    try:
        event = json.loads(data, object_pairs_hook=unique)
    except (ValueError, TypeError, RecursionError):
        raise InvalidEvent() from None
    if not isinstance(event, dict) or not isinstance(event.get("type"), str):
        raise InvalidEvent()
    return event


def validate_setup(event: dict, model: str) -> None:
    if set(event) != {"type", "session"} or event["type"] != "session.start":
        raise InvalidEvent()
    session = event["session"]
    if not isinstance(session, dict) or session.get("model") != model:
        raise InvalidEvent()
    # This profile exposes audio only and never dynamically loads a service, model or tool.
    if set(session) - {"model", "audio", "delegation"}:
        raise InvalidEvent()
    fmt = session.get("audio")
    if not isinstance(fmt, dict) or fmt.get("format") != {"type": "audio/pcm", "rate": 24000}:
        raise InvalidEvent()


def audio_bytes(event: dict) -> bytes:
    if event["type"] != "session.input_audio.append" or set(event) != {"type", "audio"}:
        raise InvalidEvent()
    encoded = event["audio"]
    if not isinstance(encoded, str) or not 4 <= len(encoded) <= 32768:
        raise InvalidEvent()
    try:
        data = base64.b64decode(encoded, validate=True)
    except (binascii.Error, ValueError):
        raise InvalidEvent() from None
    if not data or len(data) % 2 or len(data) > 24000:
        raise InvalidEvent()
    return data


class Call:
    def __init__(self, ws: web.WebSocketResponse, engines: Engines, gate: Gate):
        self.ws, self.engines, self.gate = ws, engines, gate
        self.pairs = ()
        self.job = None
        self.current = None
        self.serial = 0

    async def send(self, payload: dict) -> None:
        if not self.ws.closed:
            async with asyncio.timeout(4):
                await self.ws.send_json(payload)

    async def terminate_turn(self, *, interrupt: bool) -> None:
        if self.current is not None:
            self.current.stop()
        running = self.job is not None and not self.job.done()
        if running:
            self.job.cancel()
            if interrupt:
                await self.send({"type": "output.interrupted"})
        if self.job is not None:
            await asyncio.gather(self.job, return_exceptions=True)
        self.job = self.current = None

    async def respond(self, segment: bytes, exchange: Exchange) -> None:
        try:
            await run_turn(exchange, segment)
            if exchange.complete and not exchange.stopped:
                history = self.pairs + ((exchange.question, exchange.answer),)
                self.pairs = history[-6:]
                while sum(len((q + a).encode()) for q, a in self.pairs) > 32768:
                    self.pairs = self.pairs[1:]
        except asyncio.CancelledError:
            raise
        except Exception:  # noqa: BLE001 - never include private provider data in errors
            if not exchange.stopped and not self.ws.closed:
                try:
                    await self.send({"type": "error", "error": {"code": "local_pipeline_failed"}})
                finally:
                    await self.ws.close(code=1011)

    async def conversation(self, model: str) -> None:
        try:
            opening = await self.ws.receive(timeout=10)
            if opening.type != WSMsgType.TEXT:
                raise InvalidEvent()
            validate_setup(decode_event(opening.data), model)
            await self.send({"type": "session.started"})
            start = asyncio.get_running_loop().time()
            last, allowance = start, 96_000
            while not self.ws.closed:
                message = await self.ws.receive(timeout=25)
                if message.type in (WSMsgType.CLOSE, WSMsgType.CLOSING, WSMsgType.CLOSED):
                    break
                if message.type != WSMsgType.TEXT:
                    raise InvalidEvent()
                event = decode_event(message.data)
                if event["type"] == "session.close":
                    await self.terminate_turn(interrupt=False)
                    await self.send({"type": "session.closed"})
                    break
                pcm = audio_bytes(event)
                now = asyncio.get_running_loop().time()
                allowance = min(96_000, allowance + (now - last) * 52_800) - len(pcm)
                last = now
                if allowance < 0 or now - start > 3600:
                    raise InvalidEvent()
                began, clip = await self.gate.feed(pcm)
                if began or clip:
                    await self.terminate_turn(interrupt=True)
                if clip:
                    self.serial += 1
                    self.current = Exchange(self.engines, self.pairs, self.send, self.serial)
                    self.job = asyncio.create_task(self.respond(clip, self.current))
        finally:
            await self.terminate_turn(interrupt=False)
            self.pairs = ()
            await self.gate.close()


def application(
    token: str, model: str, engines: Engines, create_gate: Callable[[], Gate]
) -> web.Application:
    if re.fullmatch(r"[A-Za-z0-9_-]{32,128}", token) is None:
        raise ValueError("Set VEY_BRIDGE_TOKEN to a dedicated random 32–128 character base64url token")
    if re.fullmatch(r"[A-Za-z0-9_.-]{1,80}", model) is None:
        raise ValueError("Choose a short model alias")
    slot = asyncio.Lock()
    current: web.WebSocketResponse | None = None
    stopping = False
    waiting = False

    def authorize(request: web.Request) -> None:
        auth = request.headers.getall("Authorization", [])
        if len(auth) != 1 or not hmac.compare_digest(auth[0].encode(), ("Bearer " + token).encode()):
            raise web.HTTPUnauthorized()
        if request.query_string or not request.secure or "Origin" in request.headers:
            raise web.HTTPForbidden()

    async def models(request: web.Request) -> web.Response:
        authorize(request)
        return web.json_response(
            {"object": "list", "data": [{"object": "model", "id": model, "owned_by": "local"}]},
            headers={"Cache-Control": "no-store"},
        )

    async def handshake(request: web.Request) -> web.StreamResponse:
        nonlocal current, waiting
        authorize(request)
        # A native client can redial immediately while its previous worker
        # is finishing. Admit at most one waiter and never overlap two calls.
        if waiting:
            raise web.HTTPTooManyRequests()
        waiting = True
        try:
            async with asyncio.timeout(0.5):
                await slot.acquire()
        except TimeoutError:
            raise web.HTTPTooManyRequests() from None
        finally:
            waiting = False
        try:
            if stopping:
                raise web.HTTPServiceUnavailable()
            ws = web.WebSocketResponse(max_msg_size=48 * 1024, heartbeat=18, compress=False, timeout=2)
            await ws.prepare(request)
            current = ws
            try:
                if not stopping:
                    await Call(ws, engines, create_gate()).conversation(model)
            except (ConnectionError, asyncio.CancelledError):
                pass
            except Exception:  # noqa: BLE001 - never include private provider data in errors
                if not ws.closed:
                    await ws.send_json({"type": "error", "error": {"code": "invalid_local_session"}})
            finally:
                await ws.close()
            return ws
        finally:
            current = None
            slot.release()

    async def drain(_: web.Application) -> None:
        nonlocal stopping
        stopping = True
        if current is not None:
            await current.close(code=1001)
        # The handler retains the slot until its Pipecat worker and gate
        # finish cleanup, even when aiohttp lost the TCP connection first.
        async with slot:
            pass

    app = web.Application(client_max_size=48 * 1024)
    app.on_shutdown.append(drain)
    app.router.add_get("/v1/models", models, allow_head=False)
    app.router.add_get("/v1/live/sessions", handshake, allow_head=False)
    return app


def tls_context(cert: Path, key: Path) -> ssl.SSLContext:
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.load_cert_chain(certfile=cert, keyfile=key)
    return ctx


async def serve(
    app: web.Application,
    host: str,
    port: int,
    cert: Path,
    key: Path,
    *,
    cancel_disconnected: bool = False,
) -> None:
    address = ipaddress.ip_address(host)
    if not address.is_loopback and not any(
        address in ipaddress.ip_network(net)
        for net in ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "fc00::/7"]
    ):
        raise ValueError("Use loopback or one explicit private LAN address")
    runner = web.AppRunner(
        app, access_log=None, shutdown_timeout=4, handler_cancellation=cancel_disconnected
    )
    await runner.setup()
    try:
        await web.TCPSite(runner, host, port, ssl_context=tls_context(cert, key)).start()
        stopped = asyncio.Event()
        loop = asyncio.get_running_loop()
        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                loop.add_signal_handler(sig, stopped.set)
            except NotImplementedError:
                pass
        print("READY", host, runner.addresses[0][1], flush=True)
        await stopped.wait()
    finally:
        await runner.cleanup()
