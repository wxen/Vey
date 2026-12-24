#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Launch offline test-only endpoints and the native Apple interop process."""

import argparse
import asyncio
import os
import re
import secrets
import signal
import subprocess
import sys
import tempfile
from contextlib import asynccontextmanager
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = next(p for p in HERE.parents if (p / "platforms/apple/VeyBridge.h").is_file())
sys.path.insert(0, str(HERE))

from certs import create
from fault_host import listen


class Failure(Exception):
    pass


def environment(work):
    return {
        "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        "LANG": "en_US.UTF-8",
        "HOME": str(work),
        "TMPDIR": str(work),
        "CFFIXED_USER_HOME": str(work),
        "PYTHONDONTWRITEBYTECODE": "1",
        "PYTHONNOUSERSITE": "1",
    }


async def terminate(proc):
    if proc.returncode is None:
        try:
            proc.send_signal(signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            await asyncio.wait_for(proc.wait(), 10)
        except TimeoutError:
            proc.kill()
            await proc.wait()
            raise Failure("fixture did not terminate on request") from None


async def check(executable, work, token, port, mode):
    if not 1024 <= port <= 65535:
        raise Failure("not a dynamic port")
    anchor = "unrelated" if mode == "bad-root" else "root"
    key = secrets.token_urlsafe(32) if mode == "bad-token" else token
    proc = await asyncio.create_subprocess_exec(
        str(executable),
        mode,
        str(port),
        str(work / f"{anchor}.der"),
        cwd=work,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        env=environment(work) | {"VEY_TEST_TOKEN": key},
    )
    try:
        output, _ = await asyncio.wait_for(proc.communicate(), 14)
    except TimeoutError:
        raise Failure(f"{mode} timed out") from None
    finally:
        await terminate(proc)
    label = output.decode("ascii", errors="replace").strip()
    if proc.returncode != 0 or label != f"PASS {mode}":
        safe = re.fullmatch(
            r"FAIL [a-z-]+ line=\d+ code=-?\d+ verified=\d+ rejected=\d+ http=\d+", label
        )
        raise Failure(label if safe else f"{mode} exited with code {proc.returncode}")


async def inject(executable, work):
    token = secrets.token_urlsafe(32)
    async with listen(work, token) as (peer, port):
        for scenario in [
            "bad-root",
            "denied",
            "bad-token",
            "missing-token",
            "bad-model",
            "roundtrip",
            "partial-stop",
            "close-handshake",
            "server-close",
            "cancel-setup",
            "late-start",
            "early-close",
            "overflow",
            "bad-base64",
            "odd-pcm",
            "bad-json",
            "in-call-error",
        ]:
            before = peer.connections
            peer.scenario = scenario
            await check(executable, work, token, port, scenario)
            if scenario in ("bad-root", "denied"):
                if peer.connections != before:
                    raise Failure(f"{scenario} reached HTTP")
            elif scenario in ("bad-token", "missing-token"):
                if peer.connections != before + 1:
                    raise Failure(f"{scenario} missing HTTP rejection")
            else:
                try:
                    identifier, outcome = await asyncio.wait_for(peer.outcomes.get(), 2)
                except TimeoutError:
                    raise Failure(f"{scenario} received no peer verdict") from None
                valid = (
                    ("ok", "transport-close") if scenario in ("roundtrip", "partial-stop") else ("ok",)
                )
                if identifier != scenario or outcome not in valid:
                    raise Failure(f"{scenario} peer verdict {outcome}")
                if outcome == "transport-close":
                    print("fault peer  NOTE transport closed before application close", flush=True)
            print(f"fault peer  PASS {scenario}", flush=True)
    async with listen(work, token, "mismatch") as (peer, port):
        await check(executable, work, token, port, "bad-host")
        if peer.connections:
            raise Failure("invalid hostname reached HTTP")
        print("fault peer  PASS bad-host", flush=True)


@asynccontextmanager
async def hosted(directory, work, token):
    fixture = directory / "tests/fixture_host.py"
    if not fixture.is_file():
        raise Failure("tests/fixture_host.py is required for the bridge suite")
    proc = await asyncio.create_subprocess_exec(
        sys.executable,
        str(fixture),
        "--cert",
        str(work / "server.pem"),
        "--key",
        str(work / "server-key.pem"),
        "--port",
        "0",
        cwd=directory,
        env=environment(work) | {"VEY_BRIDGE_TOKEN": token},
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    try:
        line = await asyncio.wait_for(proc.stdout.readline(), 20)
        ready = re.fullmatch(rb"READY 127\.0\.0\.1 (\d{1,5})\r?\n", line)
        if not ready:
            raise Failure("bridge test host did not advertise a loopback endpoint")
        yield int(ready[1])
        if proc.returncode is not None:
            raise Failure("bridge exited before the shutdown check")
    finally:
        await terminate(proc)
    if proc.returncode != 0:
        raise Failure("fixture failed to shut down cleanly")


async def bridge(executable, work, directory):
    token = secrets.token_urlsafe(32)
    async with hosted(directory, work, token) as port:
        for scenario in [
            "bad-root",
            "bad-token",
            "missing-token",
            "bad-model",
            "roundtrip",
            "partial-stop",
            "close-handshake",
            "busy",
            "tap-roundtrip",
            "unaligned",
        ]:
            await check(executable, work, token, port, scenario)
            print(f"bridge      PASS {scenario}", flush=True)
    print("bridge      PASS clean SIGTERM immediately after output", flush=True)


async def run(options):
    with tempfile.TemporaryDirectory(prefix="vey-apple-loop-") as temporary:
        work = Path(temporary)
        compile_command = ["/bin/bash", str(HERE / "build.sh"), str(work)]
        await asyncio.to_thread(subprocess.run, compile_command, check=True, env=environment(work))
        executable = work / "interop"
        if options.ios:
            await asyncio.to_thread(
                subprocess.run, [*compile_command, "ios"], check=True, env=environment(work)
            )
            print("iOS device and simulator target type checks passed.", flush=True)
        create(work, environment(work))
        if options.suite in ("all", "fault"):
            await inject(executable, work)
        if options.suite in ("all", "bridge"):
            await bridge(executable, work, ROOT / "examples/local-voice")
    print("All requested loopback cases passed. Temporary materials removed.", flush=True)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--suite", choices=["all", "bridge", "fault"], default="all")
    parser.add_argument("--ios", action="store_true")
    options = parser.parse_args()
    try:
        asyncio.run(run(options))
    except Failure as failure:
        print(str(failure), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
