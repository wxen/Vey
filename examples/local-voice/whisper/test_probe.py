# SPDX-License-Identifier: MIT
"""Offline contract tests. No listener, executable, audio capture or provider is used."""

import io
import json
import unittest
from email import policy
from email.message import Message
from email.parser import BytesParser
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

import probe_whisper as probe


class WhisperContract(unittest.TestCase):
    def test_maximum_form(self):
        sample = bytes([123]) * (probe.MAX_RAW + 44)
        payload, kind = probe.multipart(sample)
        self.assertEqual(len(payload), 960_990)
        self.assertLess(len(payload), probe.MAX_WIRE)
        mime = BytesParser(policy=policy.default).parsebytes(
            f"Content-Type: {kind}\r\nMIME-Version: 1.0\r\n\r\n".encode("ascii") + payload
        )
        self.assertTrue(mime.is_multipart())
        fields = {p.get_param("name", header="Content-Disposition"): p for p in mime.iter_parts()}
        self.assertEqual(
            set(fields),
            {
                "file",
                "language",
                "translate",
                "temperature",
                "temperature_inc",
                "token_timestamps",
                "no_timestamps",
                "response_format",
            },
        )
        self.assertEqual(fields["file"].get_filename(), "turn.wav")
        self.assertEqual(fields["file"].get_content_type(), "audio/wav")
        self.assertEqual(fields["file"].get_payload(decode=True), sample)
        self.assertEqual(
            {k: v.get_payload(decode=True).decode("ascii") for k, v in fields.items() if k != "file"},
            {
                "response_format": "json",
                "language": "auto",
                "translate": "false",
                "temperature": "0",
                "temperature_inc": "0",
                "no_timestamps": "true",
                "token_timestamps": "false",
            },
        )
        for bad in (b"", sample + b"x"):
            with self.assertRaisesRegex(RuntimeError, "clip_size"):
                probe.multipart(bad)

    def test_model_allowlist(self):
        self.assertEqual(set(probe.MODEL_PINS), {32_152_673, 190_085_487})
        for size in probe.MODEL_PINS:
            fake = SimpleNamespace(
                is_file=lambda: True,
                stat=lambda size=size: SimpleNamespace(st_size=size),
                open=lambda _: io.BytesIO(b"synthetic wrong bytes"),
            )
            with self.assertRaisesRegex(RuntimeError, "model_digest"):
                probe.verify_model(fake)
        wrong = SimpleNamespace(is_file=lambda: True, stat=lambda: SimpleNamespace(st_size=30))
        with self.assertRaisesRegex(RuntimeError, "model_size"):
            probe.verify_model(wrong)

    @patch.object(probe.subprocess, "run")
    def test_only_one_loopback_listener(self, run):
        run.return_value = SimpleNamespace(returncode=0, stdout="p12\nn127.0.0.1:45001\n")
        self.assertEqual(probe.listener(12, "lsof"), 45001)
        self.assertIn("12", run.call_args.args[0])
        run.return_value.stdout = ""
        self.assertIsNone(probe.listener(12, "lsof"))
        for output in (
            "n*:45001",
            "n0.0.0.0:45001",
            "n127.0.0.1:0",
            "n127.0.0.1:99999",
            "n127.0.0.1:45001\nn127.0.0.1:45002",
        ):
            run.return_value.stdout = output
            with self.assertRaises(RuntimeError):
                probe.listener(12, "lsof")

    def transaction(self, status, content_type, payload):
        headers = Message()
        headers["Content-Type"] = content_type
        conn = MagicMock()
        reply = conn.getresponse.return_value
        reply.headers = headers
        reply.status = status
        reply.read.side_effect = io.BytesIO(payload).read
        with patch.object(probe.http.client, "HTTPConnection", return_value=conn) as factory:
            try:
                return probe.exchange(42001, "/inference", b"input", "multipart/form-data")
            finally:
                factory.assert_called_once_with("127.0.0.1", 42001, timeout=30)
                conn.close.assert_called_once()
                self.assertEqual(conn.request.call_args.args[3]["Content-Length"], "5")

    def test_json_response(self):
        body = json.dumps({"text": "合成 • 試験"}).encode()
        response, length = self.transaction(200, "application/json; charset=utf-8", body)
        self.assertEqual(response["text"], "合成 • 試験")
        self.assertEqual(length, len(body))
        for status, kind, body in (
            (302, "application/json", b"{}"),
            (400, "text/plain", b"Invalid request"),
            (200, "text/html", b"not JSON"),
            (200, "application/json", b"[]"),
            (200, "application/json", b'{"error":"fixture"}'),
            (200, "application/json", b" " * (probe.MAX_RESPONSE + 1)),
            (200, "application/json", b"\xff"),
            (200, "application/json", b"{"),
        ):
            with self.assertRaises((RuntimeError, ValueError, UnicodeError)):
                self.transaction(status, kind, body)

    @patch.object(probe.os, "kill")
    @patch.object(probe.os, "wait4")
    def test_child_reaping(self, wait4, kill):
        fake = SimpleNamespace(pid=12345, returncode=None)
        usage = SimpleNamespace(ru_maxrss=2048, ru_stime=0.1, ru_utime=0.2)
        wait4.return_value = (fake.pid, 0, usage)
        report = {}
        probe.stop(fake, report)
        kill.assert_called_once_with(fake.pid, probe.signal.SIGTERM)
        self.assertEqual(report["server_total_cpu_ms"], 300)
        self.assertEqual(report["exit_status"], 0)
        self.assertEqual(fake.returncode, 0)


if __name__ == "__main__":
    unittest.main()
