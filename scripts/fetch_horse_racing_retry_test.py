#!/usr/bin/env python3
"""fetch_horse_racing の一過性ネットワーク障害リトライの単体テスト。

2026-12-26 14:14 JST の Horse Racing Auto Update 失敗 (run 51901553630)
を受け、supabase_rest / tools_hub_call が URLError で即死せず
再試行・縮退することを固定する。
"""
import io
import json
import os
import sys
import unittest
import urllib.error
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
os.environ.setdefault("SUPABASE_SERVICE_KEY", "test-key")
import fetch_horse_racing as fhr  # noqa: E402


class _Resp:
    def __init__(self, payload):
        self._body = json.dumps(payload).encode("utf-8")

    def read(self):
        return self._body

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class SupabaseRestRetryTest(unittest.TestCase):
    def test_get_retries_on_urlerror_then_succeeds(self):
        calls = []

        def fake_urlopen(req, timeout=0):
            calls.append(req.get_method())
            if len(calls) < 3:
                raise urllib.error.URLError("connection reset")
            return _Resp([{"id": 1}])

        with mock.patch.object(fhr.urllib.request, "urlopen", fake_urlopen), \
                mock.patch.object(fhr.time, "sleep", lambda s: None):
            result = fhr.supabase_rest("GET", "horse_races")
        self.assertEqual(result, [{"id": 1}])
        self.assertEqual(len(calls), 3)

    def test_get_returns_none_after_retries_exhausted(self):
        def fake_urlopen(req, timeout=0):
            raise urllib.error.URLError("dns failure")

        with mock.patch.object(fhr.urllib.request, "urlopen", fake_urlopen), \
                mock.patch.object(fhr.time, "sleep", lambda s: None):
            self.assertIsNone(fhr.supabase_rest("GET", "horse_races"))

    def test_post_is_not_retried(self):
        calls = []

        def fake_urlopen(req, timeout=0):
            calls.append(1)
            raise urllib.error.URLError("connection reset")

        with mock.patch.object(fhr.urllib.request, "urlopen", fake_urlopen), \
                mock.patch.object(fhr.time, "sleep", lambda s: None):
            self.assertIsNone(fhr.supabase_rest("POST", "horse_races", {"a": 1}))
        self.assertEqual(len(calls), 1)

    def test_http_500_retried_http_400_not(self):
        def make_error(code):
            return urllib.error.HTTPError(
                "https://example.invalid", code, "err", None,
                io.BytesIO(b"boom"))

        calls = []

        def fake_500(req, timeout=0):
            calls.append(1)
            if len(calls) < 2:
                raise make_error(503)
            return _Resp([])

        with mock.patch.object(fhr.urllib.request, "urlopen", fake_500), \
                mock.patch.object(fhr.time, "sleep", lambda s: None):
            self.assertEqual(fhr.supabase_rest("GET", "horse_races"), [])
        self.assertEqual(len(calls), 2)

        calls.clear()

        def fake_400(req, timeout=0):
            calls.append(1)
            raise make_error(400)

        with mock.patch.object(fhr.urllib.request, "urlopen", fake_400), \
                mock.patch.object(fhr.time, "sleep", lambda s: None):
            self.assertIsNone(fhr.supabase_rest("GET", "horse_races"))
        self.assertEqual(len(calls), 1)


class ToolsHubRetryTest(unittest.TestCase):
    def test_retries_once_on_urlerror(self):
        calls = []

        def fake_urlopen(req, timeout=0):
            calls.append(1)
            if len(calls) < 2:
                raise urllib.error.URLError("reset")
            return _Resp({"ok": True})

        with mock.patch.object(fhr.urllib.request, "urlopen", fake_urlopen), \
                mock.patch.object(fhr.time, "sleep", lambda s: None):
            self.assertEqual(fhr.tools_hub_call("horseracing.today"), {"ok": True})
        self.assertEqual(len(calls), 2)

    def test_returns_empty_after_retry_exhausted(self):
        def fake_urlopen(req, timeout=0):
            raise TimeoutError("timed out")

        with mock.patch.object(fhr.urllib.request, "urlopen", fake_urlopen), \
                mock.patch.object(fhr.time, "sleep", lambda s: None):
            self.assertEqual(fhr.tools_hub_call("horseracing.today"), {})


if __name__ == "__main__":
    unittest.main()
