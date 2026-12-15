#!/usr/bin/env python3
"""health_alerts のテスト (Issue #6950)。

受け入れ条件「異常を模擬した場合にアラートが飛ぶこと」を、模擬スナップ
ショットで検証する: 2 回連続失敗・同時複数失敗・デプロイ失敗・Sentry
5 倍増・フォールバック不能な外部依存障害のいずれでも alert=True になる。
"""
from __future__ import annotations

import unittest

from health_alerts import evaluate_health


def health(firebase_ok=True, tickets_ok=True, ef_failed=()):
    infra = {
        "firebase": {"code": "200" if firebase_ok else "500", "ok": firebase_ok},
        "get-home-dashboard": {"code": "200", "ok": True},
        "guitar-recording-studio": {"code": "200", "ok": True},
        "health-check": {"code": "200", "ok": True},
    }
    for name in ef_failed:
        infra[name] = {"code": "500", "ok": False}
    return {
        "fetched_at": "2026-12-15T00:00:00Z",
        "tickets": {
            "http_code": "200" if tickets_ok else "503",
            "count": 0,
            "ok": tickets_ok,
            "data": {"tickets": []},
        },
        "infra": infra,
    }


def infra_status(all_ok=True):
    return {
        "firebase": {"code": "200", "ok": True},
        "supabase": {"all_ok": all_ok, "results": ""},
        "fetched_at": "2026-12-15T00:00:00Z",
        "note": "",
    }


class EvaluateHealthTest(unittest.TestCase):
    def test_all_ok_no_alert(self):
        result = evaluate_health(health(), infra_status(), health(), infra_status())
        self.assertEqual(result["overall"], "ok")
        self.assertFalse(result["alert"])
        self.assertEqual(result["alert_reasons"], [])

    def test_single_failure_is_warning_without_alert(self):
        result = evaluate_health(
            health(firebase_ok=False), infra_status(), health(), infra_status()
        )
        self.assertEqual(result["items"]["H1"]["level"], "warning")
        self.assertEqual(result["overall"], "warning")
        self.assertFalse(result["alert"])

    def test_consecutive_failure_is_critical_and_alerts(self):
        # 異常の模擬: Firebase が 2 回連続で失敗したらアラートが飛ぶ。
        result = evaluate_health(
            health(firebase_ok=False),
            infra_status(),
            health(firebase_ok=False),
            infra_status(),
        )
        self.assertEqual(result["items"]["H1"]["level"], "critical")
        self.assertTrue(result["alert"])

    def test_two_simultaneous_ef_failures_are_critical(self):
        result = evaluate_health(
            health(ef_failed=("get-home-dashboard", "health-check")),
            infra_status(),
            health(),
            infra_status(),
        )
        self.assertEqual(result["items"]["H2"]["level"], "critical")
        self.assertTrue(result["alert"])

    def test_same_ef_consecutive_failure_is_critical(self):
        failed = health(ef_failed=("health-check",))
        result = evaluate_health(failed, infra_status(), failed, infra_status())
        self.assertEqual(result["items"]["H2"]["level"], "critical")

    def test_supabase_and_tickets_consecutive_failures(self):
        result = evaluate_health(
            health(tickets_ok=False),
            infra_status(all_ok=False),
            health(tickets_ok=False),
            infra_status(all_ok=False),
        )
        self.assertEqual(result["items"]["H3"]["level"], "critical")
        self.assertEqual(result["items"]["H4"]["level"], "critical")
        self.assertTrue(result["alert"])

    def test_deploy_failure_is_critical(self):
        result = evaluate_health(
            health(),
            infra_status(),
            extras={"deploy_prod_status": "failure"},
        )
        self.assertEqual(result["items"]["H6"]["level"], "critical")
        self.assertTrue(result["alert"])

    def test_sentry_spike_thresholds(self):
        base = (health(), infra_status())
        warning = evaluate_health(
            *base,
            extras={"sentry": {"new_issues": 4, "prev_new_issues": 2}},
        )
        self.assertEqual(warning["items"]["H5"]["level"], "warning")
        critical = evaluate_health(
            *base,
            extras={"sentry": {"error_events": 50, "prev_error_events": 10}},
        )
        self.assertEqual(critical["items"]["H5"]["level"], "critical")
        fatal = evaluate_health(*base, extras={"sentry": {"fatal_new": True}})
        self.assertEqual(fatal["items"]["H5"]["level"], "critical")

    def test_external_dependency_levels(self):
        base = (health(), infra_status())
        warning = evaluate_health(
            *base,
            extras={
                "external_deps": [
                    {"name": "Notion", "down": True, "fallback_available": True}
                ]
            },
        )
        self.assertEqual(warning["items"]["H7"]["level"], "warning")
        critical = evaluate_health(
            *base,
            extras={
                "external_deps": [
                    {"name": "Stripe", "down": True, "fallback_available": False}
                ]
            },
        )
        self.assertEqual(critical["items"]["H7"]["level"], "critical")
        self.assertTrue(critical["alert"])

    def test_missing_extras_are_unknown_not_alert(self):
        result = evaluate_health(health(), infra_status())
        for key in ("H5", "H6", "H7"):
            self.assertEqual(result["items"][key]["level"], "unknown")
        self.assertEqual(result["overall"], "ok")
        self.assertFalse(result["alert"])


if __name__ == "__main__":
    unittest.main()
