# SPDX-License-Identifier: MIT
"""Run isolated, local-only boot probes without consulting existing login profiles."""

import asyncio
import json
import os
import runpy
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
APP = HERE.parent
CASES = [
    "vey_voice.__main__",
    "local_dictation.py",
    "measurements/score_samples.py",
    "tests/fixture_host.py",
    "tests/apple/dictation_fixture.py",
    "tests/test_bridge.py",
    "tests/test_cancel_io.py",
    "tests/test_script_display.py",
    "tests/test_local_recording.py",
    "vey_voice",
]


def child(case):
    assert not any(key in os.environ for key in ("CI", "GITHUB_ACTIONS", "TF_BUILD"))
    seen = set()

    class Gate:
        def find_spec(self, fullname, path, target=None):
            if fullname in ("onnxruntime", "pipecat"):
                if os.environ.get("ORT_DISABLE_TELEMETRY") != "1":
                    raise RuntimeError("runtime could load before the package opt-out")
                seen.add(fullname)

    sys.meta_path.insert(0, Gate())

    def guard_network(event, args):
        if event == "socket.connect" and isinstance(args[1], tuple):
            raise RuntimeError("this boot test does not need TCP")

    sys.addaudithook(guard_network)
    sys.path.insert(0, str(APP))
    if case == "vey_voice.__main__":
        runpy.run_module(case, run_name="__audit__")
    elif case == "vey_voice":
        __import__(case)
    else:
        runpy.run_path(str(APP / case), run_name="__audit__")
    if os.environ.get("ORT_DISABLE_TELEMETRY") != "1":
        raise RuntimeError("missing opt-out")
    from importlib.metadata import version

    from vey_voice.audio import SpeechGate

    async def execute():
        gate = SpeechGate()
        try:
            for i in range(12):
                assert await gate.feed(bytes(4800)) == (False, None)
        finally:
            await gate.close()

    asyncio.run(execute())
    assert seen == {"onnxruntime", "pipecat"}
    print("ORT_BOOT_OK", version("onnxruntime"))


def main():
    os.umask(0o077)
    if len(sys.argv) == 2:
        return child(sys.argv[1])
    rows = []
    for case in CASES:
        with tempfile.TemporaryDirectory(prefix="vey-voice-isolated-") as d:
            home = Path(d)
            synthetic = {
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                "LANG": "en_US.UTF-8",
                "HOME": d,
                "CFFIXED_USER_HOME": d,
                "TMPDIR": d,
                "XDG_CACHE_HOME": d,
            }
            if case == "vey_voice":
                synthetic["ORT_DISABLE_TELEMETRY"] = "0"
            p = subprocess.run(
                [sys.executable, "-IB", str(Path(__file__).resolve()), case],
                cwd=d,
                env=synthetic,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                check=False,
                timeout=20,
            )
            if p.returncode or not p.stdout.strip().startswith(b"ORT_BOOT_OK "):
                print(
                    "FAIL",
                    case,
                    "exit",
                    p.returncode,
                    "last error type",
                    p.stderr.splitlines()[-1].split(b":", 1)[0][:30] if p.stderr else "no detail",
                )
                raise SystemExit(1)
            # Only inspect names in the newly created profile. Never read any trace contents.
            residue = [
                entry
                for entry in home.rglob("*")
                if entry.name in (".onnxruntime", "deviceid") or entry.name.startswith("onnxruntime.db")
            ]
            rows.append(
                {
                    "entry": case,
                    "version": p.stdout.strip().split()[1].decode(),
                    "guarded_imports": ["pipecat", "onnxruntime"],
                    "new_telemetry_paths": len(residue),
                }
            )
            print(case, "pass, generated telemetry path count", len(residue), flush=True)
            if residue:
                raise SystemExit(1)
    print(json.dumps(rows, indent=2))


if __name__ == "__main__":
    main()
