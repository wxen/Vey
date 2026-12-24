# SPDX-License-Identifier: MIT
"""Score visible answers to synthetic single-message lookup tasks. Only numeric loopback."""
from __future__ import annotations

import argparse
import http.client
import json
import re
import sys
import time

TEXT = {
    "en": ("Room", "access code", "The booking is in room HARBOR. Return its four-digit access code, digits only."),
    "zh": ("房间", "编号", "预订房间的名称是 HARBOR。只答对应的四位编号，不加其他文字。"),
    "ja": ("部屋", "番号", "予約した部屋の名前は HARBOR です。対応する4桁の番号だけ答えてください。"),
}


def samples():
    for size in (24, 115, 315):
        for lang, (room, label, question) in TEXT.items():
            for location in (0, size // 2, size - 1):
                rows = []
                for i in range(size):
                    value = str(1000 + (i * 911 + size * 47) % 9000)
                    name = f"R{i+1000}" if i != location else "HARBOR"
                    if i == location:
                        expected = value
                    rows.append(f"{room} {name} | {label} {value}")
                yield lang, size, location, "\n".join(rows) + "\n\n" + question, expected


def validate(port, key):
    assert port in (19648, 19745) and re.fullmatch(r"[a-zA-Z0-9_-]{43}", key)
    for language, length, location, question, answer in samples():
        body = json.dumps({
            "messages": [{"role": "user", "content": question}],
            "model": "vey-local", "max_tokens": 32, "stream": False, "temperature": 0,
        }, ensure_ascii=False).encode()
        connection = http.client.HTTPConnection("127.0.0.1", port, timeout=90)
        status = 0
        complete = exact = contains = marker = False
        received = prompt = 0
        start = time.monotonic()
        try:
            connection.request("POST", "/v1/chat/completions", body, {
                "Authorization": "Bearer " + key, "Content-Type": "application/json",
            })
            response = connection.getresponse()
            status = response.status
            value = response.read()
            if status == 200:
                result = json.loads(value)
                choice = result["choices"][0]
                text = choice["message"]["content"].strip()
                assert key not in text
                complete = choice["finish_reason"] == "stop"
                marker = "<think>" in text or "</think>" in text
                exact = text == answer
                contains = answer in text
                prompt = result.get("usage", {}).get("prompt_tokens", 0)
                received = len(text)
        finally:
            connection.close()
        print(json.dumps({
            "language": language, "records": length, "position": location, "http": status,
            "exact": exact, "targetPresent": contains, "complete": complete, "markup": marker,
            "ms": round((time.monotonic() - start) * 1000), "promptTokens": prompt, "characters": received,
        }, sort_keys=True), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=19648, choices=[19648, 19745])
    args = parser.parse_args()
    if sys.stdin.isatty():
        parser.error("Pipe only the local test token into this test process")
    validate(args.port, sys.stdin.read(130).strip())
