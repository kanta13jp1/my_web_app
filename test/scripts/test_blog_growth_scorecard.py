import importlib.util
from datetime import date, datetime, timezone
from pathlib import Path
import unittest

SPEC = importlib.util.spec_from_file_location(
    "blog_growth_scorecard",
    Path(__file__).resolve().parents[2] / "scripts" / "blog_growth_scorecard.py",
)
mod = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(mod)


def row(**kw):
    base = {k: 0 for k in mod.WEIGHTS}
    base.update(kw)
    return base


class ScoreTest(unittest.TestCase):
    def test_weights_sum_to_one_and_sales_is_heaviest(self):
        self.assertAlmostEqual(sum(mod.WEIGHTS.values()), 1.0)
        sales = mod.WEIGHTS["sales_jpy"] + mod.WEIGHTS["paid_conversions"]
        self.assertTrue(all(sales > w for k, w in mod.WEIGHTS.items()
                            if k not in ("sales_jpy", "paid_conversions")))

    def test_positive_total_does_not_hide_flat_indicators(self):
        card = mod.score(row(page_views=7), row(page_views=3))
        self.assertGreater(card["score"], 0)
        self.assertFalse(card["achieved"])
        self.assertEqual(card["weakest"], "sales_jpy")

    def test_required_metrics_increase_while_paid_conversions_stay_flat(self):
        card = mod.score(row(**dict.fromkeys(mod.REQUIRED_GROWTH_METRICS, 1)), row())
        self.assertTrue(card["achieved"])
        self.assertIsNone(card["next_action"])

    def test_flat_day_is_not_achieved_and_picks_heaviest_metric(self):
        card = mod.score(row(), row())
        self.assertFalse(card["achieved"])
        self.assertEqual(card["weakest"], "sales_jpy")
        self.assertEqual(card["next_action"]["kind"], "approval")

    def test_drop_in_page_views_outweighs_small_gain(self):
        card = mod.score(row(page_views=50, impressions=210),
                         row(page_views=100, impressions=200))
        self.assertFalse(card["achieved"])
        self.assertEqual(card["weakest"], "page_views")
        self.assertEqual(card["next_action"]["action"], "rewrite_title")

    def test_growth_rate_uses_floor_of_one(self):
        self.assertEqual(mod.growth_rate(3, 0), 3.0)
        self.assertEqual(mod.growth_rate(0, 4), -1.0)


class CandidateTest(unittest.TestCase):
    posts = [
        {"post_id": "a", "title": "A", "views": 2, "likes": 0, "comments": 0, "impressions": 40},
        {"post_id": "b", "title": "B", "views": 30, "likes": 0, "comments": 0, "impressions": 35},
        {"post_id": "c", "title": "C", "views": 10, "likes": 5, "comments": 1, "impressions": 12},
    ]

    def test_rewrite_title_targets_low_click_through(self):
        picked = mod.pick_candidates(self.posts, "rewrite_title", limit=1)
        self.assertEqual(picked[0]["post_id"], "a")

    def test_rewrite_body_targets_read_but_unreacted(self):
        picked = mod.pick_candidates(self.posts, "rewrite_body", limit=1)
        self.assertEqual(picked[0]["post_id"], "b")

    def test_new_post_has_no_candidates(self):
        self.assertEqual(mod.pick_candidates(self.posts, "new_post"), [])


class BuildTest(unittest.TestCase):
    def test_build_scorecard_compares_with_previous_jst_day(self):
        calls = []

        def fetch(name, params):
            calls.append((name, params))
            if name == "blog_growth_daily":
                return [row(page_views=5)] if params["p_day"] == "2026-11-30" else [row(page_views=8)]
            return [{"post_id": "x", "title": "X", "views": 5, "impressions": 50}]

        card = mod.build_scorecard(fetch, date(2026, 11, 30))
        self.assertEqual(card["compared_with"], "2026-11-29")
        self.assertFalse(card["achieved"])
        self.assertIn(("blog_growth_daily", {"p_day": "2026-11-29"}), calls)
        md = mod.to_markdown(card)
        self.assertIn("未達", md)
        self.assertIn("ページビュー", md)

    def test_missing_daily_row_does_not_schedule_an_action(self):
        with self.assertRaisesRegex(ValueError, "Incomplete blog growth metrics"):
            mod.build_scorecard(lambda *_: [], date(2026, 11, 30))

    def test_jst_today_rolls_over_at_15_utc(self):
        self.assertEqual(mod.jst_today(datetime(2026, 11, 29, 15, 0, tzinfo=timezone.utc)),
                         date(2026, 11, 30))


if __name__ == "__main__":
    unittest.main()
