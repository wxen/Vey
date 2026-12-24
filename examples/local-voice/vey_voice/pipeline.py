# SPDX-License-Identifier: MIT
"""One isolated Pipecat worker per detected utterance. No audio or transcript files."""

from __future__ import annotations

import asyncio
import base64
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, field
from typing import Protocol

from loguru import logger

# Standard Pipecat debug output can include frame contents.
logger.disable("pipecat")

from pipecat.frames.frames import (
    EndFrame,
    Frame,
    InputAudioRawFrame,
    LLMTextFrame,
    OutputAudioRawFrame,
    TranscriptionFrame,
)
from pipecat.pipeline.pipeline import Pipeline
from pipecat.pipeline.worker import PipelineParams, PipelineWorker
from pipecat.processors.frame_processor import FrameDirection, FrameProcessor
from pipecat.workers.runner import WorkerRunner

Transmit = Callable[[dict], Awaitable[None]]
History = tuple[tuple[str, str], ...]


class Engines(Protocol):
    async def transcribe(self, pcm16: bytes) -> str: ...
    async def answer(self, history: History, question: str) -> str: ...
    async def synthesize(self, reply: str) -> bytes: ...


class ServiceFailure(Exception):
    """Stable, non-sensitive failure. Never propagate upstream texts or local paths."""


@dataclass
class Exchange:
    engines: Engines
    history: History
    send: Transmit
    serial: int
    question: str = ""
    answer: str = ""
    complete: bool = False
    failed: bool = False
    stopped: bool = False
    pending: set[asyncio.Task[Frame | None]] = field(default_factory=set, init=False, repr=False)

    def stop(self) -> None:
        self.stopped = True
        for task in tuple(self.pending):
            task.cancel()

    async def caption(self, who: str, value: str) -> None:
        if not self.stopped:
            await self.send(
                {
                    "type": "session." + who + "_transcript.delta",
                    "transcript_id": f"{self.serial}-{who}",
                    "delta": value,
                    "transcription_type": "final",
                }
            )


class Stage(FrameProcessor):
    def __init__(self, exchange: Exchange) -> None:
        super().__init__()
        self.exchange = exchange

    async def run_stage(self, frame: Frame) -> Frame | None:
        # EndFrame may already be waiting for this stage. Cancel only the
        # ongoing operation so the Pipecat processor can still drain EndFrame.
        task = asyncio.create_task(self.transform(frame))
        self.exchange.pending.add(task)
        try:
            return await task
        except asyncio.CancelledError:
            parent = asyncio.current_task()
            if parent is not None and parent.cancelling():
                raise
            if self.exchange.stopped:
                return None
            raise ServiceFailure() from None
        finally:
            self.exchange.pending.discard(task)

    async def process_frame(self, frame: Frame, direction: FrameDirection) -> None:
        await super().process_frame(frame, direction)
        if direction is FrameDirection.DOWNSTREAM and isinstance(frame, self.input_type):
            if self.exchange.failed or self.exchange.stopped:
                return
            try:
                result = await self.run_stage(frame)
                if result is not None and not self.exchange.stopped:
                    await self.push_frame(result, direction)
            except asyncio.CancelledError:
                raise
            except Exception:  # noqa: BLE001 - never include private provider data in errors
                self.exchange.failed = True
            return
        await self.push_frame(frame, direction)


class Recognize(Stage):
    input_type = InputAudioRawFrame

    async def transform(self, frame: InputAudioRawFrame) -> Frame | None:
        text = (await self.exchange.engines.transcribe(frame.audio)).strip()
        if not text:
            return None
        if len(text.encode()) > 8192:
            raise ServiceFailure()
        self.exchange.question = text
        await self.exchange.caption("input", text)
        return TranscriptionFrame(text=text, user_id="local", timestamp="", finalized=True)


class Respond(Stage):
    input_type = TranscriptionFrame

    async def transform(self, frame: TranscriptionFrame) -> Frame:
        text = (await self.exchange.engines.answer(self.exchange.history, frame.text)).strip()
        if not text or len(text.encode()) > 6000:
            raise ServiceFailure()
        self.exchange.answer = text
        await self.exchange.caption("output", text)
        return LLMTextFrame(text)


class Speak(Stage):
    input_type = LLMTextFrame

    async def transform(self, frame: LLMTextFrame) -> Frame:
        audio = await self.exchange.engines.synthesize(frame.text)
        if not audio or len(audio) % 2 or len(audio) > 48_000 * 45:
            raise ServiceFailure()
        return OutputAudioRawFrame(audio=audio, sample_rate=24000, num_channels=1)


class SendAudio(Stage):
    input_type = OutputAudioRawFrame

    async def transform(self, frame: OutputAudioRawFrame) -> None:
        # Pace at 100 ms. The native player's queue is deliberately short.
        for offset in range(0, len(frame.audio), 4800):
            if self.exchange.stopped:
                return
            block = frame.audio[offset : offset + 4800]
            await self.exchange.send(
                {"type": "session.output_audio.delta", "delta": base64.b64encode(block).decode("ascii")}
            )
            await asyncio.sleep(len(block) / 48_000)
        self.exchange.complete = True


async def run_turn(call: Exchange, pcm: bytes, *, timeout: float = 120) -> None:
    """Run one bounded 16 kHz utterance. Only successful, uninterrupted pairs enter history."""
    if not pcm or len(pcm) % 2 or len(pcm) > 32_000 * 30:
        raise ServiceFailure()
    line = Pipeline([Recognize(call), Respond(call), Speak(call), SendAudio(call)])
    worker = PipelineWorker(
        line,
        params=PipelineParams(
            audio_in_sample_rate=16000,
            audio_out_sample_rate=24000,
            enable_metrics=False,
            enable_usage_metrics=False,
        ),
        enable_rtvi=False,
        enable_turn_tracking=False,
        idle_timeout_secs=None,
        cancel_timeout_secs=2,
    )
    runner = WorkerRunner(handle_sigint=False, handle_sigterm=False)
    await runner.add_workers(worker)
    await worker.queue_frames(
        [InputAudioRawFrame(audio=pcm, sample_rate=16000, num_channels=1), EndFrame()]
    )
    handle = asyncio.create_task(runner.run())
    try:
        async with asyncio.timeout(timeout):
            await asyncio.shield(handle)
        if call.failed or (call.question and not call.complete):
            raise ServiceFailure()
    finally:
        if not handle.done():
            call.stop()
            try:
                async with asyncio.timeout(3):
                    await worker.cancel()
                    await asyncio.shield(handle)
            except Exception:  # noqa: BLE001 - never include private provider data in errors
                handle.cancel()
                await asyncio.gather(handle, return_exceptions=True)
