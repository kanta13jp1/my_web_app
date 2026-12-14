#!/usr/bin/env python3
"""Unit tests for the pure functions in asset_snapshot_export.py.

The classification table and cycle math are ports of the Dart
AssetLiabilityPlanningService logic; these tests pin the ported values so a
refactor cannot silently drift from the app.
"""
import sys
import unittest
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import asset_snapshot_export as export


class RoundYenTest(unittest.TestCase):
    def test_half_rounds_away_from_zero(self):
        self.assertEqual(export.round_yen(2.5), 3)
        self.assertEqual(export.round_yen(-2.5), -3)

    def test_plain_values(self):
        self.assertEqual(export.round_yen(2.4), 2)
        self.assertEqual(export.round_yen(-2.4), -2)
        self.assertEqual(export.round_yen(100.0), 100)


class NormalizeTest(unittest.TestCase):
    def test_strips_spaces_and_lowercases(self):
        self.assertEqual(export.normalize("AI 勉強会"), "ai勉強会")
        self.assertEqual(export.normalize("ＡＢ　C"), "ａｂc")


class AccountIdTest(unittest.TestCase):
    def test_known_accounts(self):
        cases = {
            "アコムショッピング": "acom_shopping",
            "アコムカードローン": "acom_card_loan",
            "モビット": "mobit",
            "じぶん銀行": "jibun_bank",
            "じぶんローン": "jibun_bank_card_loan",
            "三井住友銀行大塚支店CL口座": "smbc_card_loan",
            "横浜銀行": "yokohama_bank",
            "auPAYカード": "aupay_card",
            "PayPayカード": "paypay_card",
            "ファミペイ": "famipay_card",
            "三井住友銀行大塚支店": "smbc_otsuka_branch",
            "au": "au",
        }
        for name, expected in cases.items():
            with self.subTest(name=name):
                self.assertEqual(export.account_id_for_name(name), expected)


class ClassifyLiabilityTest(unittest.TestCase):
    def test_acom_shopping(self):
        c = export.classify_liability("アコムショッピング", -100000)
        self.assertEqual(c["payment_day"], 26)
        self.assertAlmostEqual(c["annual_rate"], 0.146)
        self.assertAlmostEqual(c["minimum_payment_rate"], 0.03)
        self.assertEqual(c["minimum_payment_floor"], 3000)

    def test_mobit_is_consumer_finance(self):
        c = export.classify_liability("モビット", -100000)
        self.assertEqual(c["payment_day"], 15)
        self.assertAlmostEqual(c["minimum_payment_rate"], 0.04)
        self.assertEqual(c["minimum_payment_floor"], 4000)

    def test_jibun_loan_is_bank_loan(self):
        c = export.classify_liability("じぶんローン", -100000)
        self.assertEqual(c["payment_day"], 27)
        self.assertAlmostEqual(c["annual_rate"], 0.145)

    def test_au_is_full_payment_and_included_in_card(self):
        c = export.classify_liability("au", -27395)
        self.assertEqual(c["payment_day"], 25)
        self.assertTrue(c["full_payment_estimate"])
        self.assertTrue(c["included_in_card"])
        self.assertFalse(export.is_borrowing("au", c))

    def test_au_device_installment_is_included_without_own_schedule(self):
        c = export.classify_liability("au機器代金（分割）", -133626)
        self.assertEqual(c["payment_day"], 25)
        self.assertTrue(c["included_in_card"])
        self.assertAlmostEqual(c["annual_rate"], 0)
        self.assertAlmostEqual(c["minimum_payment_rate"], 0)
        self.assertEqual(c["minimum_payment_floor"], 0)
        self.assertFalse(export.is_borrowing("au機器代金（分割）", c))

    def test_generic_card_has_no_fixed_day(self):
        c = export.classify_liability("ファミマカード", -100000)
        self.assertIsNone(c["payment_day"])
        self.assertTrue(export.is_borrowing("ファミマカード", c))


class CycleTest(unittest.TestCase):
    def test_bounds_mid_cycle(self):
        start, end = export.cycle_bounds(date(2026, 12, 4))
        self.assertEqual(start, date(2026, 11, 25))
        self.assertEqual(end, date(2026, 12, 24))

    def test_bounds_on_salary_day(self):
        start, end = export.cycle_bounds(date(2026, 12, 25))
        self.assertEqual(start, date(2026, 12, 25))
        self.assertEqual(end, date(2027, 1, 24))

    def test_bounds_january(self):
        start, end = export.cycle_bounds(date(2027, 1, 1))
        self.assertEqual(start, date(2026, 12, 25))
        self.assertEqual(end, date(2027, 1, 24))

    def test_payment_date_in_cycle(self):
        start = date(2026, 11, 25)
        self.assertEqual(export.cycle_payment_date(start, 26), date(2026, 11, 26))
        self.assertEqual(export.cycle_payment_date(start, 1), date(2026, 12, 1))
        self.assertEqual(export.cycle_payment_date(start, 24), date(2026, 12, 24))

    def test_payment_date_clamps_to_month_end(self):
        # 30日は2月末日 (28日) に丸められ、2027-02-28 は日曜のため
        # 翌営業日の 2027-03-01 へ繰り延べられる。
        start = date(2027, 2, 25)
        self.assertEqual(export.cycle_payment_date(start, 30), date(2027, 3, 1))

    def test_payment_date_rolls_forward_over_weekend(self):
        # 27日払いは 2026-12-27 が日曜のため翌営業日 12-28 になる。
        start = date(2026, 12, 25)
        self.assertEqual(export.cycle_payment_date(start, 27), date(2026, 12, 28))

    def test_payment_date_rolls_forward_over_holiday(self):
        # 11日払いは 2026-01-11 が日曜、01-12 が祝日 (成人の日) のため
        # 2026-01-13 になる。
        start = date(2025, 12, 25)
        self.assertEqual(export.cycle_payment_date(start, 11), date(2026, 1, 13))


class LookupTest(unittest.TestCase):
    def test_lookup_by_id_then_name(self):
        mapping = {"mobit": 61032, "ファミマカード": 7500}
        self.assertEqual(export.lookup(mapping, "mobit", "モビット"), 61032)
        self.assertEqual(export.lookup(mapping, "unknown", "ファミマカード"), 7500)
        self.assertIsNone(export.lookup(mapping, "x", "なし"))

    def test_lookup_non_dict(self):
        self.assertIsNone(export.lookup(None, "a", "b"))
        self.assertIsNone(export.lookup([1, 2], "a", "b"))


if __name__ == "__main__":
    unittest.main()
