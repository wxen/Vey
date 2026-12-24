# SPDX-License-Identifier: MIT
"""Local Chinese display preference. No model calls, file writes or locale guessing."""

from __future__ import annotations

import ctypes
import os
import sys
from collections.abc import Callable
from pathlib import Path

LIMIT = 8192


def profile(language: str, library: Path | None) -> tuple[str, Callable[[str], str] | None]:
    """Only a user-selected zh-Hans profile may load the Mac converter."""
    if language in ("auto", "en", "ja", "zh", "zh-Hant"):
        if library is not None:
            raise ValueError("The converter is only available with zh-Hans")
        return ("zh" if language == "zh-Hant" else language), None
    if language != "zh-Hans" or library is None or sys.platform != "darwin":
        raise ValueError("Choose zh-Hans and a local macOS script converter together")
    path = library.expanduser().resolve(strict=True)
    if not path.is_file() or path.stat().st_mode & 0o022:
        raise ValueError("Provide a trusted library with no group or world write permission")
    # A full operator-supplied local path is read only at startup. A client
    # request cannot choose a library, a target language or an executable.
    dylib = ctypes.CDLL(os.fspath(path))
    try:
        transform = dylib.vey_simplified_utf8
    except AttributeError:
        raise ValueError("Missing script conversion symbol") from None
    transform.argtypes = [
        ctypes.c_char_p,
        ctypes.c_size_t,
        ctypes.POINTER(ctypes.c_char),
        ctypes.c_size_t,
    ]
    transform.restype = ctypes.c_size_t

    def render(text: str) -> str:
        raw = text.encode("utf-8")
        if not raw or len(raw) > LIMIT or b"\x00" in raw:
            return text
        buffer = ctypes.create_string_buffer(LIMIT)
        size = transform(raw, len(raw), buffer, len(buffer))
        if not 0 < size <= LIMIT:
            return text
        try:
            return buffer.raw[:size].decode("utf-8")
        except UnicodeError:
            return text

    if render("體驗與藝術") != "体验与艺术":
        raise RuntimeError("The requested display transform is unavailable")
    return "zh", render
