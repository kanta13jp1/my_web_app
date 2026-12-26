import base64
from datetime import datetime, timezone
import importlib.util
from pathlib import Path
import unittest

SCRIPTS = Path(__file__).resolve().parents[2] / "scripts"
SPEC = importlib.util.spec_from_file_location("blog_growth_apply", SCRIPTS / "blog_growth_apply.py")
mod = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(mod)

NOW = datetime(2026, 12, 2, 3, 0, tzinfo=timezone.utc)  # JST 12:00
TODAY = "2026-12-02"
BODY = "## 結論\n\n" + "家計の固定費を毎月3分で確認する手順を、実際の画面に沿って説明します。" * 12


def b64(text):
    return base64.b64encode(text.encode()).decode()


def daily(**kw):
    row = {k: 0 for k in mod.scorecard.WEIGHTS}
    row.update(kw)
    return row


class FakeClient:
    def __init__(self):
        self.patched = []
        self.inserted = []
        self.logged = []

    def _request_json(self, method, path, body=None, prefer=None):
        if path.startswith("/rest/v1/blog_growth_actions") and method == "POST":
            self.logged.append(body)
            return []
        if path.startswith("/rest/v1/blog_posts?select=id,title,draft_path"):
            return []
        raise AssertionError(path)

    def insert_posted_app_article(self, record):
        self.inserted.append(record)
        return {"id": "new-1", "title": record["title"], "draft_path": record["draft_path"]}

    def promote_draft_to_posted(self, post_id, fields):
        self.patched.append((post_id, fields))
        return {"id": post_id}

    def fetch_dedup_candidates(self, slug_key):
        return []


class FakeStore(mod.Store):
    def __init__(self, actions=None, posts=None):
        super().__init__(FakeClient())
        self.actions = actions or []
        self.posts = posts or {}

    def actions_since(self, since):
        return self.actions

    def get_post(self, post_id):
        return self.posts.get(post_id)


def fetcher(today_row, yesterday_row, posts=None):
    def fetch(name, params):
        if name == "blog_growth_daily":
            return [today_row if params["p_day"] == TODAY else yesterday_row]
        return posts or []
    return fetch


POSTS = [
    {"post_id": "p1", "title": "固定費の見直し", "views": 3, "impressions": 80, "likes": 0, "comments": 0},
    {"post_id": "p2", "title": "月次残高の確認", "views": 40, "impressions": 90, "likes": 0, "comments": 0},
]


class PlanTest(unittest.TestCase):
    def test_achieved_day_has_no_next_action(self):
        plan = mod.build_plan(fetcher(daily(impressions=1, page_views=1, likes=1, comments=1, sales_jpy=1), daily()), FakeStore(), now=NOW)
        self.assertTrue(plan["achieved"])
        self.assertIsNone(plan["next_action"])

    def test_flat_day_starts_with_code_pr_then_falls_back_when_used(self):
        store = FakeStore()
        plan = mod.build_plan(fetcher(daily(), daily()), store, now=NOW)
        self.assertEqual(plan["next_action"], "code_pr")
        self.assertTrue(plan["requires_approval"])
        store.actions = [{"day_jst": TODAY, "kind": "code_pr", "post_id": None}]
        plan = mod.build_plan(fetcher(daily(), daily()), store, now=NOW)
        self.assertNotEqual(plan["next_action"], "code_pr")
        self.assertFalse(plan["requires_approval"])

    def test_cooling_posts_are_not_candidates(self):
        store = FakeStore(actions=[{"day_jst": "2026-11-30", "kind": "rewrite_title", "post_id": "p1"}])
        fetch = fetcher(daily(page_views=10), daily(page_views=100), POSTS)
        plan = mod.build_plan(fetch, store, now=NOW)
        self.assertEqual(plan["next_action"], "rewrite_title")
        self.assertEqual([c["post_id"] for c in plan["candidates"]], ["p2"])


class StartDayTest(unittest.TestCase):
    def test_no_action_before_loop_start(self):
        early = datetime(2026, 11, 29, 14, 0, tzinfo=timezone.utc)  # JST 11/29 23:00
        def fetch(name, params):
            return [daily()] if name == "blog_growth_daily" else []
        plan = mod.build_plan(fetch, FakeStore(), now=early)
        self.assertEqual(plan["waiting_until"], "2026-11-30")
        self.assertIsNone(plan["next_action"])
        out = mod.apply_action(fetch, FakeStore(), action="code_pr", now=early,
                               pr_url="https://github.com/kanta13jp1/my_web_app/pull/1", reason="r")
        self.assertEqual(out["skipped"], "loop_starts:2026-11-30")


class ApplyTest(unittest.TestCase):
    pv_drop = staticmethod(lambda: fetcher(
        daily(page_views=10), daily(page_views=100), POSTS))

    def test_refuses_on_achieved_day(self):
        store = FakeStore()
        out = mod.apply_action(fetcher(daily(impressions=1, page_views=1, likes=1, comments=1, sales_jpy=1), daily()), store,
                               action="new_post", now=NOW, content_b64=b64(BODY), reason="r")
        self.assertEqual(out["skipped"], "already_achieved")
        self.assertEqual(store.client.inserted, [])

    def test_refuses_action_that_is_not_next(self):
        store = FakeStore()
        out = mod.apply_action(self.pv_drop(), store, action="new_post", now=NOW,
                               content_b64=b64("# 新しい記事\n\n" + BODY), reason="r")
        self.assertFalse(out["ok"])
        self.assertTrue(out["skipped"].startswith("not_next_action"))

    def test_rewrite_title_saves_before_and_logs(self):
        store = FakeStore(posts={"p2": {"id": "p2", "title": "旧タイトル", "status": "posted",
                                        "content": BODY, "content_preview": "旧要約"}})
        out = mod.apply_action(self.pv_drop(), store, action="rewrite_title", now=NOW,
                               post_id="p2", title="月次残高を3分で確かめる手順", preview="新しい要約",
                               reason="表示90に対し閲覧40")
        self.assertTrue(out["applied"])
        pid, fields = store.client.patched[0]
        self.assertEqual(fields["title"], "月次残高を3分で確かめる手順")
        log = store.client.logged[0]
        self.assertEqual(log["kind"], "rewrite_title")
        self.assertEqual(log["detail"]["before"]["title"], "旧タイトル")

    def test_rewrite_respects_72h_cooldown(self):
        store = FakeStore(actions=[{"day_jst": "2026-12-01", "kind": "rewrite_body", "post_id": "p2"}],
                          posts={"p2": {"id": "p2", "title": "t", "status": "posted", "content": BODY}})
        out = mod.apply_action(self.pv_drop(), store, action="rewrite_title", now=NOW,
                               post_id="p2", title="月次残高を3分で確かめる手順", reason="r")
        self.assertEqual(out["skipped"], "cooldown_72h")
        self.assertEqual(store.client.patched, [])

    def test_rewrite_body_cannot_shrink_article(self):
        fetch = fetcher(daily(), daily(likes=5), POSTS)
        store = FakeStore(posts={"p2": {"id": "p2", "title": "月次残高", "status": "posted",
                                        "content": BODY * 2}})
        out = mod.apply_action(fetch, store, action="rewrite_body", now=NOW, post_id="p2",
                               content_b64=b64(BODY), reason="r")
        self.assertTrue(out["skipped"].startswith("body_shrunk"))
        self.assertEqual(store.client.patched, [])

    def test_new_post_publishes_and_respects_daily_limit(self):
        fetch = fetcher(daily(), daily(impressions=50))
        store = FakeStore()
        out = mod.apply_action(fetch, store, action="new_post", now=NOW,
                               content_b64=b64("# 固定費を3分で点検する\n\n" + BODY), reason="表示が前日比で減少")
        self.assertTrue(out["applied"])
        self.assertEqual(store.client.inserted[0]["notes"], "blog-growth-loop")
        store.actions = [{"day_jst": TODAY, "kind": "new_post"}] * 3
        out = mod.apply_action(fetch, store, action="new_post", now=NOW,
                               content_b64=b64("# 別の記事タイトル\n\n" + BODY), reason="r")
        self.assertFalse(out["ok"])

    def test_code_pr_only_records_repository_pr_links(self):
        store = FakeStore()
        bad = mod.apply_action(fetcher(daily(), daily()), store, action="code_pr", now=NOW,
                               pr_url="https://example.com/pull/1", reason="r")
        self.assertEqual(bad["skipped"], "invalid_pr_url")
        good = mod.apply_action(fetcher(daily(), daily()), store, action="code_pr", now=NOW,
                                pr_url="https://github.com/kanta13jp1/my_web_app/pull/7000",
                                reason="CTA文言の改善")
        self.assertTrue(good["applied"])
        self.assertEqual(store.client.logged[0]["detail"]["pr_url"],
                         "https://github.com/kanta13jp1/my_web_app/pull/7000")
        self.assertEqual(store.client.patched, [])

    def test_reason_is_required(self):
        out = mod.apply_action(fetcher(daily(), daily()), FakeStore(), action="code_pr", now=NOW,
                               pr_url="https://github.com/kanta13jp1/my_web_app/pull/1")
        self.assertEqual(out["skipped"], "reason_required")


class SkipAnnotationTest(unittest.TestCase):
    def test_guard_rejection_reason_is_annotated(self):
        out = {"ok": False, "applied": False, "action": "rewrite_title",
               "skipped": "not_next_action:code_pr"}
        self.assertEqual(
            mod.skip_annotation(out),
            "::error title=Blog Growth Apply skipped::"
            "action=rewrite_title skipped=not_next_action:code_pr applied=false")

    def test_applied_or_achieved_result_has_no_annotation(self):
        self.assertIsNone(mod.skip_annotation({"ok": True, "applied": True}))
        self.assertIsNone(mod.skip_annotation(
            {"ok": True, "applied": False, "skipped": "already_achieved"}))

    def test_annotation_escapes_workflow_command_metacharacters(self):
        out = {"ok": False, "action": "new_post", "skipped": "quality_gate:100%\nbad"}
        self.assertIn("quality_gate:100%25%0Abad", mod.skip_annotation(out))


class SnapshotTest(unittest.TestCase):
    def test_snapshot_has_post_windows_and_trims_saved_body(self):
        store = FakeStore()
        store.action_log_since = lambda since: [
            {"kind": "rewrite_body", "detail": {"before": {"content": "あ" * 1000}}}]
        snap = mod.build_snapshot(lambda name, params: [{"post_id": str(params["p_days"])}],
                                  store, now=NOW)
        self.assertEqual(sorted(snap["posts"]), ["1", "30", "7"])
        self.assertEqual(snap["posts"]["30"][0]["post_id"], "30")
        self.assertEqual(len(snap["actions"][0]["detail"]["before"]["content"]), 401)


if __name__ == "__main__":
    unittest.main()
