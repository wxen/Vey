# SPDX-License-Identifier: MIT
"""Bounded 24 kHz client input, 16 kHz local recognition, foreground speech turns."""

from __future__ import annotations

from pipecat.audio.resamplers.sinc_stream_resampler import SincStreamAudioResampler
from pipecat.audio.vad.silero import SileroVADAnalyzer
from pipecat.audio.vad.vad_analyzer import VADParams, VADState


class SpeechGate:
    PRE_ROLL = 32_000 * 56 // 100
    LIMIT = 32_000 * 30

    def __init__(self, analyzer=None):
        self.analyzer = (
            analyzer
            if analyzer is not None
            else SileroVADAnalyzer(
                sample_rate=16000,
                params=VADParams(start_secs=0.128, stop_secs=0.704, confidence=0.60, min_volume=0.35),
            )
        )
        self.analyzer.set_sample_rate(16000)
        self.rate = SincStreamAudioResampler()
        self.lead = bytearray()
        self.speech = bytearray()
        self.until_quiet = False

    async def feed(self, pcm24: bytes) -> tuple[bool, bytes | None]:
        samples = await self.rate.resample(pcm24, 24000, 16000)
        if not samples:
            return False, None
        state = await self.analyzer.analyze_audio(samples)
        if self.until_quiet:
            if state == VADState.QUIET:
                self.until_quiet = False
            return False, None

        if not self.speech:
            if state != VADState.SPEAKING:
                self.lead.extend(samples)
                del self.lead[: -self.PRE_ROLL]
                return False, None
            self.speech.extend(self.lead)
            self.speech.extend(samples)
            self.lead.clear()
            # An analyzer cannot promote digital silence into a paid request.
            if not any(self.speech):
                self.speech.clear()
                return False, None
            return True, None

        self.speech.extend(samples)
        if len(self.speech) >= self.LIMIT or state == VADState.QUIET:
            clip = bytes(self.speech[: self.LIMIT])
            self.speech.clear()
            self.until_quiet = state != VADState.QUIET
            return False, clip if any(clip) else None
        return False, None

    async def close(self):
        self.lead.clear()
        self.speech.clear()
        await self.analyzer.cleanup()
        await self.rate.reset()
