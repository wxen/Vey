# SPDX-License-Identifier: MIT
"""Exercise the Android and Windows incremental object cache with a local C++ compiler."""
from pathlib import Path
import importlib.util
import os
import subprocess
import tempfile
import unittest
from unittest import mock

SCRIPT = Path(__file__).resolve().parents[1] / "build_support.py"
COMPILER = os.getenv("CXX", "c++")


class NativeInputs(unittest.TestCase):
    def test_shared_history(self):
        spec = importlib.util.spec_from_file_location("vey_test_build_support", SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory(prefix="vey build check ") as folder:
            root = Path(folder)
            module.ROOT = root
            module.SHARED = root / "platforms/shared"
            module.SDK_ROOT = root / "vendor"
            engine = module.SHARED / "native/engine.cpp"
            header = root / "core/include/vey_history_match.hpp"

            def write(path, text):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text, encoding="utf-8")

            write(root / "vendor/nlohmann/json.hpp", "#pragma once\n")
            write(header, "constexpr int match = 31;\n")
            write(engine, '#include "../../../core/include/vey_history_match.hpp"\nint result(){return match;}\n')
            for name, unit in module.SDK_FILES.items():
                write(module.SDK_ROOT / name / "src" / unit, "// SDK stub\n")
            main = root / "check.cpp"
            write(main, '#include <cstdio>\nint result();\nint main(){std::printf("%d", result());}\n')
            for platform, unit in (("android", "bridge"), ("windows/src", "host")):
                with self.subTest(platform=platform):
                    write(header, "constexpr int match = 31;\n")
                    native = root / "platforms" / platform / (unit + ".cpp")
                    write(native, "// Host stub\n")
                    output = native.parent / "objects"

                    def check_build(value, expected):
                        run = subprocess.run
                        with mock.patch.object(module.subprocess, "run", wraps=run) as calls:
                            files = module.compile_core(COMPILER, output, [native], [], 2)
                        rebuilt = [Path(a.args[0][-3]).stem for a in calls.call_args_list if "-c" in a.args[0]]
                        self.assertEqual(sorted(rebuilt), sorted(expected))
                        binary = output / ("check.exe" if os.name == "nt" else "check")
                        run([COMPILER, main, *files, "-o", binary], check=True)
                        self.assertEqual(subprocess.check_output([binary]), str(value).encode())

                    check_build(31, ["engine", unit, "agents", "ai_providers", "tools"])
                    check_build(31, [])
                    # Identical byte count. File timestamps cannot be the cache key.
                    old = header.stat()
                    write(header, "constexpr int match = 32;\n")
                    os.utime(header, ns=(old.st_atime_ns, old.st_mtime_ns))
                    check_build(32, ["engine"])
                    check_build(32, [])


if __name__ == "__main__":
    unittest.main()
