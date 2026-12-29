#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Exercise the offline projection boundary before compiling Apple targets."""
from pathlib import Path
import runpy
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
APPLE = HERE.parents[1] / "platforms/apple"
isolate = runpy.run_path(str(HERE / "run.py"))["isolate"]
MUTABLE = "        var request = try Native.request(packet, for: route)"
IMMUTABLE = MUTABLE.replace("var request", "let request")
TIMEOUT = "        if let seconds = sustainedSeconds { request.timeoutInterval = seconds }"
READY = "        timing.requestReadyMS = timing.now()"


class Projection(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.actual = (APPLE / "Agent/ChatTransport.swift").read_text(encoding="utf-8")
        start = cls.actual.index(MUTABLE)
        end = cls.actual.index(READY, start)
        cls.prefix = cls.actual[:start]
        cls.tail = cls.actual[start:end]
        cls.suffix = cls.actual[end:]

    def project(self, source):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            apple = root / "platforms/apple"
            (apple / "Agent").mkdir(parents=True)
            (apple / "Network").mkdir()
            (apple / "Network/Wire.swift").write_bytes((APPLE / "Network/Wire.swift").read_bytes())
            (apple / "Agent/ChatTransport.swift").write_text(source, encoding="utf-8")
            isolate(root, root)
            return (root / "Offline.swift").read_text(encoding="utf-8")

    def test_receipt_is_local_and_request_is_unchanged(self):
        projection = self.project(self.actual)
        self.assertIn("var answer = Answer()", projection)
        self.assertIn("answer.closedWithResults =", projection)
        self.assertIn(self.tail + "        return request", projection)
        self.assertNotIn(READY, projection)
        self.assertEqual(projection.count("Native.request("), 1)

    def test_earlier_snapshots(self):
        for tail in (IMMUTABLE, MUTABLE + "\n" + TIMEOUT):
            with self.subTest(tail=tail):
                body = self.project(self.prefix + tail + "\n" + self.suffix)
                self.assertIn(tail + "\n        return request", body)
                self.assertNotIn("var answer =", body)

    def test_unexpected_operations_are_rejected(self):
        for change in (
            self.tail + "        request.timeoutInterval = 0\n",
            self.tail.replace("answer.closedWithResults =", "answer.other ="),
            MUTABLE + "\n" + self.tail,
            "        await something()\n" + self.tail,
            "        Wire.stream()\n" + self.tail,
            "        URLSession.shared\n" + self.tail,
        ):
            with self.subTest(change=change), self.assertRaisesRegex(RuntimeError, "unexpected request builder"):
                self.project(self.prefix + change + self.suffix)


if __name__ == "__main__":
    unittest.main()
