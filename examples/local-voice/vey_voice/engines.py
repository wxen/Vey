# SPDX-License-Identifier: MIT
"""Adapters for operator-run speech, chat and synthesis on the same machine."""

from __future__ import annotations

import io
import ipaddress
import json
import wave
from dataclasses import dataclass, field
from urllib.parse import urlsplit

from aiohttp import ClientSession, ClientTimeout, FormData

from .pipeline import History, ServiceFailure


@dataclass(frozen=True, repr=False)
class Endpoint:
    url: str
    token: str = field(default="", repr=False)

    def __post_init__(self):
        u = urlsplit(self.url)
        if (
            u.scheme not in ("http", "https")
            or u.username is not None
            or u.password is not None
            or u.query
            or u.fragment
            or u.port is None
            or u.port < 1
            or not u.hostname
            or not ipaddress.ip_address(u.hostname).is_loopback
            or not u.path.startswith("/")
            or "\\" in self.url
            or any(c.isspace() for c in self.url)
            or (self.token and not all(33 <= ord(c) <= 126 for c in self.token))
        ):
            raise ValueError("Each upstream must be a loopback IP URL with an explicit port and path")


def wav_bytes(pcm: bytes) -> bytes:
    if not pcm or len(pcm) % 2 or len(pcm) > 960_000:
        raise ServiceFailure()
    stream = io.BytesIO()
    with wave.open(stream, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(16000)
        wav.writeframes(pcm)
    return stream.getvalue()


async def bounded_post(endpoint: Endpoint, limit: int, *, timeout: int, **kwargs) -> tuple[str, bytes]:
    headers = {"Accept-Encoding": "identity"}
    if endpoint.token:
        headers["Authorization"] = "Bearer " + endpoint.token
    # A fresh session deliberately discards cookies between stages and between calls.
    async with (
        ClientSession(
            timeout=ClientTimeout(total=timeout, connect=4),
            trust_env=False,
            auto_decompress=False,
            headers=headers,
        ) as client,
        client.post(endpoint.url, allow_redirects=False, **kwargs) as reply,
    ):
        if reply.status != 200 or (reply.content_length or 0) > limit:
            raise ServiceFailure()
        if reply.headers.get("Content-Encoding", "identity").lower() != "identity":
            raise ServiceFailure()
        result = bytearray()
        async for part in reply.content.iter_chunked(16384):
            if len(part) > limit - len(result):
                raise ServiceFailure()
            result.extend(part)
        return reply.content_type, bytes(result)


async def json_post(endpoint: Endpoint, *, timeout: int, **kwargs) -> dict:
    media, raw = await bounded_post(endpoint, 128 * 1024, timeout=timeout, **kwargs)
    if media != "application/json":
        raise ServiceFailure()
    reply = json.loads(raw)
    if not isinstance(reply, dict) or reply.get("error"):
        raise ServiceFailure()
    return reply


async def recognize(pcm16: bytes, endpoint: Endpoint, language: str) -> str:
    if not any(pcm16):
        return ""
    form = FormData()
    form.add_field("file", wav_bytes(pcm16), content_type="audio/wav", filename="turn.wav")
    fields = {
        "language": language,
        "response_format": "json",
        "translate": "false",
        "temperature": "0",
        "temperature_inc": "0",
        "no_timestamps": "true",
        "token_timestamps": "false",
    }
    for name, value in fields.items():
        form.add_field(name, value)
    result = await json_post(endpoint, timeout=35, data=form)
    if not isinstance(result.get("text"), str):
        raise ServiceFailure()
    return result["text"].strip()


@dataclass(frozen=True, repr=False)
class LocalEngines:
    recognition: Endpoint
    chat: Endpoint
    speech: Endpoint
    model: str
    speech_model: str
    voice: str
    language: str = "auto"

    def __post_init__(self):
        if self.language not in ("auto", "zh", "en", "ja") or any(
            not value.strip() or len(value) > 192
            for value in (self.model, self.speech_model, self.voice)
        ):
            raise ValueError("Provide valid local model and voice names and a supported language")

    async def transcribe(self, pcm16: bytes) -> str:
        return await recognize(pcm16, self.recognition, self.language)

    async def answer(self, history: History, question: str) -> str:
        prompt = (
            "Answer the user's spoken question directly, in their language. "
            "Prefer two or three natural sentences. If a necessary detail is missing, "
            "give any useful conditional answer and ask one focused question."
        )
        messages = [{"role": "system", "content": prompt}]
        for previous, reply in history[-6:]:
            messages.extend(
                [{"role": "user", "content": previous}, {"role": "assistant", "content": reply}]
            )
        messages.append({"role": "user", "content": question})
        response = await json_post(
            self.chat,
            timeout=45,
            json={"model": self.model, "messages": messages, "max_tokens": 384, "stream": False},
        )
        answers = response.get("choices")
        if not isinstance(answers, list) or not answers or not isinstance(answers[0], dict):
            raise ServiceFailure()
        message = answers[0].get("message")
        if (
            not isinstance(message, dict)
            or answers[0].get("finish_reason") != "stop"
            or message.get("tool_calls")
            or message.get("refusal")
            or not isinstance(message.get("content"), str)
        ):
            raise ServiceFailure()
        return message["content"]

    async def synthesize(self, reply: str) -> bytes:
        media, raw = await bounded_post(
            self.speech,
            45 * 48000,
            timeout=30,
            json={
                "model": self.speech_model,
                "voice": self.voice,
                "input": reply,
                "response_format": "pcm",
            },
        )
        if (
            media not in ("audio/pcm", "application/octet-stream", "audio/x-pcm")
            or not raw
            or raw.startswith((b"RIFF", b"ID3", b"OggS", b"fLaC"))
            or len(raw) % 2
        ):
            raise ServiceFailure()
        return raw
