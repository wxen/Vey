# SPDX-License-Identifier: MIT
"""Probe a private whisper.cpp v1.9.6 instance with exactly one second of digital silence.

Requires Python 3.10+, a POSIX host with lsof and ps, and one of the pinned
multilingual Q5_1 models. No microphone, voice recordings, provider or proxy.
The context manager can also scope a separate integration test.
"""

import argparse
import contextlib
import hashlib
import http.client
import io
import json
import os
import re
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import wave
from pathlib import Path

TINY_SHA256 = "818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7"
TINY_BYTES = 32_152_673
SMALL_SHA256 = "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb"
SMALL_BYTES = 190_085_487
MODEL_REVISION = "5359861c739e955e79d9a303bcbc70fb988958b1"
MODEL_PINS = {
    TINY_BYTES: ("ggml-tiny-q5_1.bin", TINY_SHA256),
    SMALL_BYTES: ("ggml-small-q5_1.bin", SMALL_SHA256),
}
HOST = "127.0.0.1"
MAX_WIRE = 1_048_576
MAX_RESPONSE = 65_536
MAX_RAW = 30 * 16_000 * 2
TOKEN_FIELDS = {
    "response_format": "json",
    "language": "auto",
    "translate": "false",
    "temperature": "0",
    "temperature_inc": "0",
    "no_timestamps": "true",
    "token_timestamps": "false",
}


def require(check, what):
    if not check:
        raise RuntimeError(what)


def verify_model(model):
    require(model.is_file(), "model_file")
    pin = MODEL_PINS.get(model.stat().st_size)
    require(pin is not None, "model_size")
    name, expected = pin
    digest = hashlib.sha256()
    with model.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    require(digest.hexdigest() == expected, "model_digest")
    return name


def verify_tiny(model):
    require(verify_model(model) == "ggml-tiny-q5_1.bin", "model_profile")


def silence_wav():
    raw = bytes(16_000 * 2)
    buf = io.BytesIO()
    with wave.open(buf, "wb") as audio:
        audio.setparams((1, 2, 16_000, 0, "NONE", "not compressed"))
        audio.writeframes(raw)
    result = buf.getvalue()
    require(len(result) == 32_044 and result[44:] == raw, "silence_fixture")
    return result


def multipart(wav):
    require(0 < len(wav) <= MAX_RAW + 44, "clip_size")
    boundary = "vey" + secrets.token_hex(20)
    chunks = []
    for name, field in TOKEN_FIELDS.items():
        chunks.append(
            (f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{field}\r\n').encode(
                "ascii"
            )
        )
    chunks.extend(
        [
            (
                f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="turn.wav"\r\n'
                "Content-Type: audio/wav\r\n\r\n"
            ).encode("ascii"),
            wav,
            f"\r\n--{boundary}--\r\n".encode("ascii"),
        ]
    )
    body = b"".join(chunks)
    require(len(body) <= MAX_WIRE, "wire_size")
    return body, f"multipart/form-data; boundary={boundary}"


def exchange(port, endpoint, body=None, mime=None):
    # The caller never supplies a URL. This transport ignores proxy settings and redirects.
    conn = http.client.HTTPConnection(HOST, port, timeout=1 if body is None else 30)
    try:
        headers = {"Accept": "application/json", "Connection": "close"}
        if body is not None:
            headers.update({"Content-Type": mime, "Content-Length": str(len(body))})
        conn.request("GET" if body is None else "POST", endpoint, body, headers)
        reply = conn.getresponse()
        require(reply.status == 200, "unexpected_status")
        require(reply.headers.get_content_type() == "application/json", "response_type")
        raw = reply.read(MAX_RESPONSE + 1)
        require(len(raw) <= MAX_RESPONSE, "response_size")
        obj = json.loads(raw.decode("utf-8", errors="strict"))
        require(isinstance(obj, dict) and "error" not in obj, "response_schema")
        return obj, len(raw)
    finally:
        conn.close()


def listener(pid, lsof):
    # Query exclusively the child process's listening TCP sockets.
    result = subprocess.run(
        [lsof, "-nP", "-a", "-p", str(pid), "-iTCP", "-sTCP:LISTEN", "-Fn"],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
        timeout=2,
        check=False,
    )
    names = [s[1:] for s in result.stdout.splitlines() if s.startswith("n")]
    if not names:
        return None
    require(result.returncode == 0 and len(names) == 1, "listener_count")
    match = re.fullmatch(r"127\.0\.0\.1:(\d+)", names[0])
    require(match is not None, "listener_scope")
    port = int(match.group(1))
    require(0 < port <= 65535, "listener_port")
    return port


def rss_kib(pid):
    value = subprocess.check_output(
        ["ps", "-p", str(pid), "-o", "rss="], text=True, timeout=2, stderr=subprocess.DEVNULL
    )
    return int(value.strip())


def stop(process, report):
    if process.returncode is not None:
        report["exit_status"] = process.returncode
        return
    os.kill(process.pid, signal.SIGTERM)
    deadline = time.monotonic() + 3
    while True:
        pid, status, usage = os.wait4(process.pid, os.WNOHANG)
        if pid:
            break
        if time.monotonic() > deadline:
            os.kill(process.pid, signal.SIGKILL)
            pid, status, usage = os.wait4(process.pid, 0)
            break
        time.sleep(0.02)
    process.returncode = os.waitstatus_to_exitcode(status)
    report["exit_status"] = process.returncode
    report["server_peak_rss_bytes"] = usage.ru_maxrss * (1 if sys.platform == "darwin" else 1024)
    report["server_total_cpu_ms"] = round(1_000 * (usage.ru_utime + usage.ru_stime), 1)


@contextlib.contextmanager
def local_server(binary, model, *, scoped=True, directory=None):
    """Yield connection details for the current child only. Do not log these details."""
    binary, model = Path(binary).resolve(strict=True), Path(model).resolve(strict=True)
    model_name = verify_model(model)
    lsof = shutil.which("lsof") or ("/usr/sbin/lsof" if Path("/usr/sbin/lsof").is_file() else None)
    require(lsof is not None and hasattr(os, "wait4"), "needs_posix_lsof")
    report = {
        "server_version": "v1.9.6",
        "model": model_name,
        "model_verified": True,
        "scoped_prefix": scoped,
    }
    with tempfile.TemporaryDirectory(dir=directory, prefix="vey-whisper-") as folder:
        root = Path(folder).resolve()
        public = root / "empty"
        public.mkdir(mode=0o700)
        prefix = "/" + secrets.token_hex(16) if scoped else ""
        command = [
            str(binary),
            "--host",
            HOST,
            "--port",
            "0",
            "--public",
            str(public),
            "--model",
            str(model),
            "--language",
            "auto",
            "--threads",
            "2",
            "--processors",
            "1",
            "--best-of",
            "1",
            "--beam-size",
            "1",
            "--no-gpu",
            "--no-timestamps",
        ]
        if prefix:
            command.extend(["--request-path", prefix])
        started = time.monotonic()
        environment = {
            "PATH": os.defpath,
            "HOME": str(root),
            "TMPDIR": str(root),
            "VECLIB_MAXIMUM_THREADS": "2",
            "LC_ALL": "C",
        }
        child = subprocess.Popen(
            command,
            cwd=root,
            env=environment,
            start_new_session=True,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        try:
            while True:
                require(child.poll() is None, "child_exited")
                require(time.monotonic() - started < 20, "readiness_timeout")
                port = listener(child.pid, lsof)
                if port:
                    try:
                        health, _ = exchange(port, prefix + "/health")
                    except (ConnectionError, TimeoutError):
                        pass
                    else:
                        require(health.get("status") == "ok", "health")
                        break
                time.sleep(0.03)
            report.update(
                {
                    "ready_ms": round(1_000 * (time.monotonic() - started), 1),
                    "verified_loopback_only": True,
                    "health_status": "ok",
                    "ready_rss_kib": rss_kib(child.pid),
                }
            )
            yield {
                "port": port,
                "prefix": prefix,
                "pid": child.pid,
                "inference_url": f"http://{HOST}:{port}{prefix}/inference",
                "report": report,
            }
        finally:
            stop(child, report)
    require(report.get("exit_status") == 0, "child_shutdown")


def run(binary, model, scoped=True):
    with local_server(binary, model, scoped=scoped) as server:
        wav = silence_wav()
        body, mime = multipart(wav)
        started = time.monotonic()
        result, size = exchange(server["port"], server["prefix"] + "/inference", body, mime)
        elapsed = time.monotonic() - started
        require(isinstance(result.get("text"), str), "text_field")
        # A server may hallucinate a transcript for silence. Never forward or print it.
        text = result["text"].strip()
        report = server["report"]
        report.update(
            {
                "http_status": 200,
                "response_mime": "application/json",
                "has_text_string": True,
                "input_samples": 16_000,
                "all_zero_samples": True,
                "wav_bytes": len(wav),
                "multipart_bytes": len(body),
                "response_bytes": size,
                "stripped_text_characters": len(text),
                "text_blank": not bool(text),
                "forwarded": False,
                "request_ms": round(1_000 * elapsed, 1),
                "after_request_rss_kib": rss_kib(server["pid"]),
            }
        )
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--server", required=True, type=Path)
    parser.add_argument("--model", required=True, type=Path)
    parser.add_argument(
        "--plain-path",
        action="store_true",
        help="Use the default /inference path in an isolated test environment.",
    )
    args = parser.parse_args()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
    try:
        print(json.dumps(run(args.server, args.model, not args.plain_path), indent=2, sort_keys=True))
    except Exception as exc:  # noqa: BLE001 - return only a redacted diagnostic
        label = str(exc) if type(exc) is RuntimeError else type(exc).__name__
        print(f"whisper-server test failed ({label})", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
