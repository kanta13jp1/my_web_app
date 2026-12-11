from __future__ import annotations

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "scripts"))

import batch_publish  # noqa: E402


def write(path: Path, published: str | None, title: str) -> Path:
    flag = f"published: {published}\n" if published is not None else ""
    path.write_text(f'---\ntitle: "{title}"\ntags: a,b\n{flag}---\n\n# {title}\n\nbody\n', encoding="utf-8")
    return path


class ResolvePlatformsTest(unittest.TestCase):
    def test_english_draft_goes_to_devto_only(self) -> None:
        self.assertEqual(batch_publish.resolve_platforms(Path("2026-05-30-x-en.md"), "devto"), "devto")
        self.assertEqual(batch_publish.resolve_platforms(Path("2026-05-30-x-en.md"), "qiita,devto"), "devto")

    def test_japanese_draft_is_never_sent_to_devto(self) -> None:
        # 旧実装は日本語ドラフトを既定の platforms=devto でそのまま dev.to へ送っていた
        self.assertEqual(batch_publish.resolve_platforms(Path("2026-04-11-x.md"), "devto"), "")
        self.assertEqual(batch_publish.resolve_platforms(Path("2026-04-11-x.md"), "qiita,devto"), "qiita")

    def test_english_draft_is_not_sent_to_qiita(self) -> None:
        self.assertEqual(batch_publish.resolve_platforms(Path("a-en.md"), "qiita"), "")


class BatchMainTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.drafts_file = self.dir / "drafts.txt"
        self.published_file = self.dir / "published.txt"
        self.published_file.write_text("", encoding="utf-8")

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def run_main(self, drafts: list[Path], responses: dict[str, dict], max_posts: int = 999):
        self.drafts_file.write_text("\n".join(str(p) for p in drafts) + "\n", encoding="utf-8")
        calls: list[str] = []

        def fake_publish(title, content, tags, platforms):
            calls.append(title)
            return responses[title]

        patches = [
            mock.patch.object(batch_publish, "DRAFTS_FILE", str(self.drafts_file)),
            mock.patch.object(batch_publish, "PUBLISHED_FILE", str(self.published_file)),
            mock.patch.object(batch_publish, "DRY_RUN", False),
            mock.patch.object(batch_publish, "SUPABASE_KEY", "test-key"),
            mock.patch.object(batch_publish, "PLATFORMS", "devto"),
            mock.patch.object(batch_publish, "DELAY", 0),
            mock.patch.object(batch_publish, "MAX_POSTS", max_posts),
            mock.patch.object(batch_publish, "call_auto_publish", side_effect=fake_publish),
        ]
        for p in patches:
            p.start()
        try:
            code = batch_publish.main()
        finally:
            for p in reversed(patches):
                p.stop()
        recorded = [line for line in self.published_file.read_text(encoding="utf-8").splitlines() if line]
        return code, calls, recorded

    def test_success_is_recorded_even_when_another_draft_fails(self) -> None:
        ok = write(self.dir / "ok-en.md", "false", "Ok")
        ng = write(self.dir / "ng-en.md", "false", "Ng")
        code, calls, recorded = self.run_main(
            [ok, ng],
            {
                "Ok": {"results": {"devto": {"ok": True, "url": "https://dev.to/x/ok"}}},
                "Ng": {"results": {"devto": {"ok": False, "error": "devto_duplicate"}}},
            },
        )
        # 失敗があっても終了コード 1 になるだけで、成功分は印付け対象に残る
        self.assertEqual(code, 1)
        self.assertEqual(calls, ["Ok", "Ng"])
        self.assertEqual(recorded, [ok.as_posix()])
        # 本文は書き換えない (印は blog_mark_published_status.sh が main 上で付ける)
        self.assertIn("published: false", ok.read_text(encoding="utf-8"))

    def test_published_and_japanese_drafts_are_skipped_without_using_quota(self) -> None:
        done = write(self.dir / "done-en.md", "true", "Done")
        ja = write(self.dir / "ja.md", "false", "Japanese")
        new = write(self.dir / "new-en.md", None, "New")
        code, calls, recorded = self.run_main(
            [done, ja, new],
            {"New": {"results": {"devto": {"ok": True, "url": "https://dev.to/x/new"}}}},
            max_posts=1,
        )
        self.assertEqual(code, 0)
        self.assertEqual(calls, ["New"])
        self.assertEqual(recorded, [new.as_posix()])

    def test_progress_shows_list_position_even_after_skips(self) -> None:
        # 2026-11-29 の dry run では、スキップが続くと [1/4] が繰り返し表示されていた
        ja1 = write(self.dir / "ja1.md", "false", "Ja1")
        ja2 = write(self.dir / "ja2.md", "false", "Ja2")
        new = write(self.dir / "new-en.md", "false", "New")
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.run_main(
                [ja1, ja2, new],
                {"New": {"results": {"devto": {"ok": True, "url": "https://dev.to/x/new"}}}},
            )
        text = out.getvalue()
        for marker in ("[1/3]", "[2/3]", "[3/3]"):
            self.assertIn(marker, text)
        self.assertEqual(text.count("[1/3]"), 1)
        self.assertIn("Complete: 1/1 published", text)


if __name__ == "__main__":
    unittest.main()
