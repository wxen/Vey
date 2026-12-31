#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run the release command and independent checker in a disposable client tree."""
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
FILES = (
    "project.yml", "Vey.xcodeproj/project.pbxproj", "platforms/android/AndroidManifest.xml",
    "platforms/windows/AppxManifest.xml", "platforms/windows/Vey.manifest",
    "platforms/windows/build.py", "platforms/windows/Vey.rc", "platforms/shared/ui/app.js",
)


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        checkout = tempfile.TemporaryDirectory(prefix="vey-version-")
        self.addCleanup(checkout.cleanup)
        self.root = Path(checkout.name).resolve()
        for name in FILES + ("scripts/check_versions.py", "scripts/set_version.py"):
            path = self.root / name
            path.parent.mkdir(exist_ok=True, parents=True)
            shutil.copy2(ROOT / name, path)
        manifest = (self.root / FILES[0]).read_text(encoding="utf-8")
        self.version = re.search(r'MARKETING_VERSION:\s*"([\d.]+)"', manifest)[1]
        self.build = re.search(r'CURRENT_PROJECT_VERSION:\s*"(\d+)"', manifest)[1]
        self.next = str(int(self.build) + 1)
        major, minor, number = self.version.split(".")
        self.patch = f"{major}.{minor}.{int(number) + 1}"

    def snapshot(self):
        return {p.relative_to(self.root).as_posix(): (p.read_bytes(), p.stat().st_mode, p.stat().st_mtime_ns)
                for p in self.root.rglob("*") if p.is_file()}

    def command(self, *args, check=False, success=True):
        script = "scripts/check_versions.py" if check else "scripts/set_version.py"
        result = subprocess.run([sys.executable, "-IB", self.root / script, *args],
                                cwd=self.root, capture_output=True, text=True, encoding="utf-8")
        self.assertEqual(result.returncode == 0, success, result.stderr + result.stdout)
        self.assertNotIn("Traceback", result.stderr)
        return result.stdout

    def rejected(self, *args):
        before = self.snapshot()
        self.command(*args, success=False)
        self.assertEqual(before, self.snapshot())
        self.assertEqual(list(self.root.glob(".set-version-*")), [])

    def test_preview_and_noop(self):
        before = self.snapshot()
        args = ("--version", self.patch, "--build", self.next)
        preview = self.command(*args)
        self.assertIn("Dry run", preview)
        for name in FILES:
            self.assertIn(name, preview)
        self.rejected(*args, "--w")
        self.command("--build", self.build, "--write")
        self.assertEqual(before, self.snapshot())

    def test_build_only(self):
        before = self.snapshot()
        self.command("--build", self.next, "--write")
        changed = {name for name, value in self.snapshot().items() if before[name] != value}
        self.assertEqual(changed, set(FILES[:3]))
        self.assertIn(f"Vey {self.version} ({self.next})", self.command(check=True))

    def test_patch_and_release_preserve_unrelated_bytes(self):
        for name in FILES:
            path = self.root / name
            marker = f"unrelated {self.version} {self.build} {self.version}.0 1,2,3,0 12345"
            comment = f"<!-- {marker} -->" if name.endswith((".xml", ".manifest")) else (
                "# " if name.endswith((".py", ".yml")) else "// ") + marker
            data = path.read_bytes().replace(b"\r\n", b"\n") + comment.encode() + b"\n"
            path.write_bytes(data.replace(b"\n", b"\r\n"))
        before = self.snapshot()
        self.command("--version", self.patch, "--build", self.build, "--write")
        self.assertIn(f"Vey {self.patch} ({self.build})", self.command(check=True))
        self.command("--version", "2.10.12", "--build", "3456", "--write")
        self.assertIn("Vey 2.10.12 (3456) matched 10 release checks.", self.command(check=True))
        for name, (data, mode, _) in self.snapshot().items():
            if name in FILES:
                original, old_mode, _ = before[name]
                self.assertEqual(data.splitlines()[-1], original.splitlines()[-1])
                self.assertEqual(data.count(b"\r\n"), original.count(b"\r\n"))
                self.assertEqual(mode, old_mode)
                self.assertNotEqual(data, original)

    def test_invalid_input(self):
        for bad in ("1.2", "01.2.3", "0.2.3", "1.0.00", "1.2.3-beta", "1.65536.0", "65536.0.0", "1.0.65536"):
            self.rejected("--version", bad, "--build", self.next, "--write")
        for bad in ("0", "-1", "020", "1.0", "2100000001", "１２"):
            self.rejected("--build", bad, "--write")
        self.command("--version", "65535.65535.65535", "--build", "2100000000", "--write")
        self.command(check=True)

    def test_reject_inconsistent_missing_or_ambiguous_source(self):
        for index, key in ((0, "MARKETING_VERSION"), (1, "CURRENT_PROJECT_VERSION"),
                           (3, "<Identity "), (5, "VERSION ="), (6, "PRODUCTVERSION"), (7, '"Vey ')):
            path = self.root / FILES[index]
            original = path.read_bytes()
            line = next(row for row in original.splitlines(keepends=True) if key.encode() in row)
            for replacement in (b"", line + line):
                path.write_bytes(original.replace(line, replacement, 1))
                self.rejected("--version", self.patch, "--build", self.next, "--write")
            path.write_bytes(original)
        # Even a build-only command must preflight the last, version-only file.
        path = self.root / FILES[-1]
        path.write_bytes(path.read_bytes().replace(self.version.encode(), b"9.8.7"))
        self.rejected("--build", self.next, "--write")
        path.unlink()
        self.rejected("--version", self.patch, "--build", self.next, "--write")

    def test_interrupted_replacement_rolls_back(self):
        tool = runpy.run_path(str(self.root / "scripts/set_version.py"))
        _, _, originals, changes = tool["plan"](self.root, self.patch, self.next)
        before = self.snapshot()
        replace = os.replace

        def fail_last(src, dest):
            if dest == self.root / FILES[-1]:
                raise OSError("injected replacement failure")
            replace(src, dest)

        with patch("os.replace", side_effect=fail_last), self.assertRaisesRegex(OSError, "injected"):
            tool["apply"](self.root, originals, changes)
        self.assertEqual({p: v[:2] for p, v in before.items()}, {p: v[:2] for p, v in self.snapshot().items()})
        self.assertEqual(list(self.root.glob(".set-version-*")), [])
        self.command(check=True)

    def test_duplicate_owners_and_stale_plan(self):
        path = self.root / FILES[1]
        original = path.read_bytes()
        line = next(row for row in original.splitlines(keepends=True) if b"MARKETING_VERSION =" in row)
        # The independent checker compares sets. These two fields agree but both belong to Debug.
        path.write_bytes(original.replace(line, b"").replace(
            b"CURRENT_PROJECT_VERSION =", line + line + b"CURRENT_PROJECT_VERSION =", 1))
        self.command(check=True)
        self.rejected("--version", self.patch, "--build", self.next, "--write")
        path.write_bytes(original)

        # The source still has one matching string, but it is not the package's identity.
        manifest = self.root / FILES[3]
        original = manifest.read_bytes()
        marker = f'Version="{self.version}.0"'.encode()
        manifest.write_bytes(original.replace(marker, b'Version="9.9.9.0"', 1)
                             + b'\n<!-- <Identity ' + marker + b'/> -->\n')
        self.rejected("--version", self.patch, "--build", self.next, "--write")
        manifest.write_bytes(original)

        tool = runpy.run_path(str(self.root / "scripts/set_version.py"))
        _, _, originals, changes = tool["plan"](self.root, None, self.next)
        manifest.write_bytes(original + b"\n<!-- concurrent edit -->\n")
        before = self.snapshot()
        with self.assertRaisesRegex(ValueError, "changed during preparation"):
            tool["apply"](self.root, originals, changes)
        self.assertEqual(self.snapshot(), before)


if __name__ == "__main__":
    unittest.main()
