# SPDX-License-Identifier: MIT
"""Bounded file dictation on this Mac. Keep the stock recognizer's request size."""

from __future__ import annotations

import asyncio
import unicodedata

from .dictation import LOCAL_FILE_BYTES, WINDOW_BYTES, recognize_speech
from .engines import Endpoint
from .pipeline import ServiceFailure

BLOCK = 640  # 20 ms of signed mono PCM16 at 16 kHz
WINDOW = WINDOW_BYTES // BLOCK
PAUSE = 20  # Preserve 400 ms before shortening a gap.
SEARCH = 200  # Search up to four seconds on either side of a target.
FLANK = 4  # Score 80 ms on each side of a possible cut.
QUIET = 160  # Approximately -46 dBFS peak. Only exact zeros can be dropped.


def _shorten_silence(pcm: bytes) -> bytes:
    """Only shorten complete, digital-zero blocks. Retain 400 ms per gap."""
    silent = bytes(BLOCK)
    count = 0
    start = 0
    kept = []
    for index in range(0, len(pcm), BLOCK):
        if pcm[index : index + BLOCK] != silent:
            count = 0
            continue
        count += 1
        if count == PAUSE + 1:
            kept.append(pcm[start:index])
        if count > PAUSE:
            start = index + BLOCK
    if not kept:
        return pcm
    kept.append(pcm[start:])
    return b"".join(kept)


def _windows(pcm: bytes) -> list[bytes]:
    if not pcm or len(pcm) % 2 or len(pcm) > LOCAL_FILE_BYTES:
        raise ServiceFailure()
    if len(pcm) <= WINDOW_BYTES:
        return [pcm]
    # A long pause should neither create a new request nor consume model time.
    pcm = _shorten_silence(pcm)
    if len(pcm) <= WINDOW_BYTES:
        return [pcm]

    blocks = (len(pcm) + BLOCK - 1) // BLOCK
    frames = memoryview(pcm).cast("h")

    def split(target: int, radius: int) -> tuple[int, bool]:
        # Search near the target only. Prefer a 160 ms quiet interval,
        # otherwise minimize its peak. Resolve ties closest to the target.
        half_block = BLOCK // 2
        start, end = target - radius, target + radius
        peaks = []
        for index in range(start - FLANK, end + FLANK):
            samples = frames[index * half_block : (index + 1) * half_block]
            peaks.append(max(-min(samples), max(samples)))
        peak, _, cut = min(
            (max(0, max(peaks[i : i + 2 * FLANK]) - QUIET), abs(index - target), index)
            for i, index in enumerate(range(start, end + 1))
        )
        return cut * BLOCK, peak == 0

    middle = blocks // 2
    radius = min(SEARCH, WINDOW - (blocks - middle))
    cut, quiet = split(middle, radius)
    if radius >= 50 or quiet:
        return [pcm[:cut], pcm[cut:]]
    # Less than one second of freedom on either side can force a cut
    # inside a word. Three spans give the search more room, with the
    # middle span bounded by a third of the clip plus two search radii.
    left, _ = split(blocks // 3, SEARCH)
    right, _ = split(2 * blocks // 3, SEARCH)
    return [pcm[:left], pcm[left:right], pcm[right:]]


async def transcribe_recording(pcm: bytes, endpoint: Endpoint, language: str) -> str:
    """A single application request. Never return a successful prefix on failure."""
    joined = ""
    for window in _windows(pcm):
        if joined:
            # A closed client or expired deadline can retire a pending
            # request between successive inference calls.
            await asyncio.sleep(0)
        text = (await recognize_speech(window, endpoint, language)).strip()
        if not text:
            return ""
        if joined and all(
            unicodedata.east_asian_width(ch) not in ("W", "F") for ch in (joined[-1], text[0])
        ):
            joined += " "
        joined += text
        if len(joined.encode()) > 8192:
            raise ServiceFailure()
    return joined
