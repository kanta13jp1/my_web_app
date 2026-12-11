from datetime import datetime, timedelta, timezone
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location(
    "blog_metrics_mcp",
    Path(__file__).resolve().parents[2] / "tools" / "blog-metrics-mcp" / "server.py",
)
mod = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(mod)

TODAY = datetime.now(timezone(timedelta(hours=9))).date().isoformat()
SCORECARD = {"day": TODAY, "score": -0.18, "achieved": False,
             "metrics": [{"key": "page_views", "today": 10, "yesterday": 100}]}
PLAN = {"day": TODAY, "next_action": "rewrite_title", "candidates": []}
SNAPSHOT = {
    "posts": {"1": [], "30": [], "7": [
        {"post_id": "a", "title": "A", "views": 2, "impressions": 40, "likes": 1},
        {"post_id": "b", "title": "B", "views": 30, "impressions": 0, "likes": 0},
    ]},
    "actions": [
        {"day_jst": TODAY, "kind": "rewrite_title", "post_id": "a"},
        {"day_jst": "2000-01-01", "kind": "new_post", "post_id": "z"},
    ],
}


class FakeGh:
    def __init__(self, files=None):
        self.calls = []
        self.files = files or {"scorecard": SCORECARD, "plan": PLAN, "snapshot": SNAPSHOT}
        self.dispatched = False

    def __call__(self, args):
        self.calls.append(args)
        if args[:2] == ["run", "list"]:
            if "-e" in args:
                return json.dumps([{"databaseId": 9, "createdAt": datetime.now(timezone.utc).isoformat(),
                                    "status": "completed", "conclusion": "success"}])
            return json.dumps([{"databaseId": 7, "createdAt": "2026-12-01T00:05:00Z"}])
        if args[:2] == ["run", "download"]:
            target = Path(args[args.index("-D") + 1])
            for name, data in self.files.items():
                if data is not None:
                    (target / f"{name}.json").write_text(json.dumps(data), encoding="utf-8")
            return ""
        if args[:2] == ["workflow", "run"]:
            self.dispatched = True
            return ""
        raise AssertionError(args)


def call(source, name, arguments=None):
    reply = mod.handle({"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                        "params": {"name": name, "arguments": arguments or {}}}, source)
    return reply["result"]


class ServerTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.gh = FakeGh()
        self.source = mod.Source(run=self.gh, cache_dir=Path(self.tmp.name), sleep=lambda _: None)

    def tearDown(self):
        self.tmp.cleanup()

    def test_initialize_and_list_read_only_tools(self):
        out = io.StringIO()
        lines = "\n".join(json.dumps(m) for m in [
            {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}},
            {"jsonrpc": "2.0", "method": "notifications/initialized"},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
        ])
        mod.serve(io.StringIO(lines), out, self.source)
        replies = [json.loads(line) for line in out.getvalue().splitlines()]
        self.assertEqual(len(replies), 2)  # 通知には返事をしない
        self.assertEqual(replies[0]["result"]["serverInfo"]["name"], "blog-metrics")
        tools = replies[1]["result"]["tools"]
        self.assertEqual({t["name"] for t in tools},
                         {"blog_scorecard", "blog_plan", "blog_post_metrics", "blog_actions", "blog_refresh"})
        self.assertTrue(all(t["annotations"]["readOnlyHint"] for t in tools))

    def test_scorecard_reads_latest_artifact_once(self):
        first = call(self.source, "blog_scorecard")
        call(self.source, "blog_plan")
        self.assertFalse(first["isError"])
        self.assertEqual(first["structuredContent"]["score"], -0.18)
        self.assertEqual(first["structuredContent"]["source_run_id"], 7)
        downloads = [c for c in self.gh.calls if c[:2] == ["run", "download"]]
        self.assertEqual(len(downloads), 1)  # 同じ実行はキャッシュ

    def test_post_metrics_sorts_and_adds_click_through_rate(self):
        res = call(self.source, "blog_post_metrics", {"days": 7, "sort_by": "views"})["structuredContent"]
        self.assertEqual([p["post_id"] for p in res["posts"]], ["b", "a"])
        self.assertEqual(res["posts"][1]["click_through_rate"], 0.05)
        self.assertIsNone(res["posts"][0]["click_through_rate"])

    def test_actions_filters_by_window(self):
        res = call(self.source, "blog_actions", {"days": 7})["structuredContent"]
        self.assertEqual(res["count"], 1)
        self.assertEqual(res["actions"][0]["post_id"], "a")

    def test_bad_arguments_are_tool_errors_not_crashes(self):
        res = call(self.source, "blog_post_metrics", {"days": 3})
        self.assertTrue(res["isError"])
        res = call(self.source, "blog_scorecard", {"day": "12/1"})
        self.assertTrue(res["isError"])

    def test_refresh_dispatches_workflow_and_reads_new_run(self):
        res = call(self.source, "blog_refresh")["structuredContent"]
        self.assertTrue(self.gh.dispatched)
        self.assertEqual(res["source_run_id"], 9)

    def test_missing_snapshot_explains_how_to_recover(self):
        gh = FakeGh(files={"scorecard": SCORECARD, "plan": PLAN, "snapshot": None})
        source = mod.Source(run=gh, cache_dir=Path(self.tmp.name) / "x")
        res = call(source, "blog_post_metrics")
        self.assertTrue(res["isError"])
        self.assertIn("blog_refresh", res["content"][0]["text"])

    def test_unknown_method_and_tool(self):
        reply = mod.handle({"jsonrpc": "2.0", "id": 3, "method": "resources/list"}, self.source)
        self.assertEqual(reply["error"]["code"], -32601)
        reply = mod.handle({"jsonrpc": "2.0", "id": 4, "method": "tools/call",
                            "params": {"name": "delete_post"}}, self.source)
        self.assertEqual(reply["error"]["code"], -32602)


if __name__ == "__main__":
    unittest.main()
