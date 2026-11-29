from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPT = REPO_ROOT / "scripts" / "blog_mark_published_status.sh"
BASH = shutil.which("bash")


def git(cwd: Path, *args: str) -> str:
    return subprocess.run(
        ["git", *args], cwd=cwd, check=True, capture_output=True, text=True, encoding="utf-8"
    ).stdout


@unittest.skipIf(BASH is None, "bash is required")
class BlogMarkPublishedStatusTest(unittest.TestCase):
    """origin をローカルの bare リポジトリにして、印付けブランチが push されることを確かめる。"""

    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.origin = root / "origin.git"
        self.work = root / "work"
        seed = root / "seed"
        git(root, "init", "-q", "--bare", "-b", "main", str(self.origin))
        git(root, "init", "-q", "-b", "main", str(seed))
        drafts = seed / "docs" / "blog-drafts"
        drafts.mkdir(parents=True)
        (drafts / "a-en.md").write_text('---\ntitle: "A"\npublished: false\n---\nbody\n', encoding="utf-8")
        (drafts / "b-en.md").write_text('---\ntitle: "B"\n---\nbody\n', encoding="utf-8")
        (drafts / "c-en.md").write_text('---\ntitle: "C"\npublished: false\n---\nbody\n', encoding="utf-8")
        git(seed, "add", ".")
        git(seed, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-q", "-m", "seed")
        git(seed, "push", "-q", str(self.origin), "main")
        git(root, "clone", "-q", str(self.origin), str(self.work))

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def run_script(self, **extra: str) -> subprocess.CompletedProcess[str]:
        env = {k: v for k, v in os.environ.items() if k not in {
            "BLOG_PAT", "GH_PAT_BLOG_MERGE", "BYPASS_RULES", "GITHUB_TOKEN", "GH_TOKEN",
            "DRAFT_PATH", "DRAFT_PATH_EN", "DRAFT_PATHS_FILE", "GITHUB_STEP_SUMMARY",
        }}
        env.update({"GITHUB_REPOSITORY": "example/repo", "GITHUB_RUN_ID": "123", **extra})
        return subprocess.run(
            [BASH, str(SCRIPT)], cwd=self.work, env=env, capture_output=True, text=True,
            encoding="utf-8", check=False,
        )

    def pushed_file(self, branch_prefix: str, name: str) -> str:
        heads = git(self.work, "ls-remote", "--heads", "origin", f"{branch_prefix}/*").split()
        refs = [h for h in heads if h.startswith("refs/heads/")]
        self.assertEqual(len(refs), 1, heads)
        return git(self.work, "show", f"{refs[0].replace('refs/heads/', 'origin/')}:docs/blog-drafts/{name}")

    def test_batch_list_marks_only_listed_drafts_on_top_of_origin_main(self) -> None:
        # 旧バッチが作業ツリーを直接書き換えた状態を再現する (持ち越されてはいけない)
        (self.work / "docs/blog-drafts/c-en.md").write_text("dirty\n", encoding="utf-8")
        listed = self.work / "published.txt"
        # 1行目は CRLF、2行目は LF、末尾に空行
        listed.write_bytes(b"docs/blog-drafts/a-en.md\r\ndocs/blog-drafts/b-en.md\n\n")

        result = self.run_script(DRAFT_PATHS_FILE=str(listed), STATUS_BRANCH_PREFIX="blog-batch-publish")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        git(self.work, "fetch", "-q", "origin")

        self.assertIn("published: true", self.pushed_file("blog-batch-publish", "a-en.md"))
        self.assertNotIn("published: false", self.pushed_file("blog-batch-publish", "a-en.md"))
        self.assertIn("published: true", self.pushed_file("blog-batch-publish", "b-en.md"))
        c = self.pushed_file("blog-batch-publish", "c-en.md")
        self.assertIn("published: false", c)
        self.assertNotIn("dirty", c)
        log = git(self.work, "log", "-1", "--format=%s", "HEAD")
        self.assertIn("mark 2 blog drafts published (batch-publish)", log)

    def test_empty_list_is_a_noop(self) -> None:
        listed = self.work / "published.txt"
        listed.write_text("", encoding="utf-8")
        result = self.run_script(DRAFT_PATHS_FILE=str(listed))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(git(self.work, "ls-remote", "--heads", "origin", "blog-publish/*").strip(), "")

    def test_missing_list_file_is_a_noop(self) -> None:
        result = self.run_script(DRAFT_PATHS_FILE=str(self.work / "nope.txt"))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_single_draft_mode_is_unchanged(self) -> None:
        result = self.run_script(DRAFT_PATH="docs/blog-drafts/c-en.md")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        git(self.work, "fetch", "-q", "origin")
        self.assertIn("published: true", self.pushed_file("blog-publish", "c-en.md"))
        log = git(self.work, "log", "-1", "--format=%s", "HEAD")
        self.assertEqual(log.strip(), "docs: mark blog draft published c-en.md")

    def test_single_mode_requires_draft_path(self) -> None:
        result = self.run_script()
        self.assertEqual(result.returncode, 1)
        self.assertIn("DRAFT_PATH is required", result.stdout)


if __name__ == "__main__":
    unittest.main()
