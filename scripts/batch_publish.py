#!/usr/bin/env python3
"""
Batch publish all unpublished blog drafts to Qiita/dev.to.

Env vars:
- SUPABASE_KEY: Supabase service role key
- MAX_POSTS: max number of posts (default 999)
- DELAY: seconds between posts (default 30)
- DRY_RUN: "true" = list only, "false" = actually publish
- PLATFORMS: "qiita" | "devto" | "qiita,devto"
"""
from __future__ import annotations

import os
import sys
import time
import json
import pathlib
import re


SUPABASE_URL = "https://smmkxxavexumewbfaqpy.supabase.co"
SUPABASE_KEY = os.environ.get("SUPABASE_KEY", "")
MAX_POSTS = int(os.environ.get("MAX_POSTS", "999"))
DELAY = int(os.environ.get("DELAY", "30"))
DRY_RUN = os.environ.get("DRY_RUN", "true").lower() == "true"
PLATFORMS = os.environ.get("PLATFORMS", "qiita")

DRAFTS_FILE = "/tmp/drafts.txt"


# 公開に成功したドラフトのパスを1行ずつ書き出す。印 (published: true) は
# 後続の scripts/blog_mark_published_status.sh が PR 経由で main に入れる。
PUBLISHED_FILE = os.environ.get("PUBLISHED_FILE", "/tmp/published.txt")

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from devto_publish_guard import is_marked_published  # noqa: E402


def is_english_draft(path: pathlib.Path) -> bool:
    name = path.name
    return name.endswith("-en.md") or "-en-" in name


def resolve_platforms(path: pathlib.Path, requested: str) -> str:
    """ドラフトの言語に合う投稿先だけを返す (blog-publish.yml と同じ振り分け)。

    英語ドラフトは dev.to、日本語ドラフトは Qiita。要求に含まれない投稿先は足さない。
    該当がなければ空文字 (= 投稿しない)。
    """
    wanted = {p.strip().lower() for p in requested.split(",") if p.strip()}
    target = "devto" if is_english_draft(path) else "qiita"
    return target if target in wanted else ""


def record_published(path: pathlib.Path, published_file: str | None = None) -> None:
    with open(published_file or PUBLISHED_FILE, "a", encoding="utf-8") as handle:
        handle.write(f"{path.as_posix()}\n")


def extract_title(path: pathlib.Path) -> str:
    text = path.read_text(encoding="utf-8")
    # Try YAML frontmatter title:
    m = re.search(r"^title:\s*['\"]?(.*?)['\"]?\s*$", text, re.MULTILINE)
    if m:
        return m.group(1).strip()
    # Fall back to first # heading
    m = re.search(r"^#\s+(.+)$", text, re.MULTILINE)
    if m:
        return m.group(1).strip()
    return path.stem


def extract_tags(path: pathlib.Path) -> list[str]:
    text = path.read_text(encoding="utf-8")
    m = re.search(r"^tags:\s*(.+)$", text, re.MULTILINE)
    if m:
        raw = m.group(1).strip()
        tags = [t.strip() for t in raw.split(",") if t.strip()]
        return tags[:5]
    return ["Flutter", "Supabase", "buildinpublic"]


def strip_frontmatter(text: str) -> str:
    """Remove YAML frontmatter block from markdown."""
    if text.startswith("---"):
        end = text.find("---", 3)
        if end != -1:
            return text[end + 3:].lstrip("\n")
    return text


def call_auto_publish(title: str, content: str, tags: list[str], platforms: str) -> dict:
    body = {
        "action": "blog.auto_publish",
        "title": title,
        "content": content,
        "platforms": platforms,
        "tags": tags,
    }
    try:
        import requests  # 実投稿時だけ必要 (単体テストでは読み込まない)

        resp = requests.post(
            f"{SUPABASE_URL}/functions/v1/schedule-hub",
            headers={
                "Authorization": f"Bearer {SUPABASE_KEY}",
                "Content-Type": "application/json",
            },
            json=body,
            timeout=60,
        )
        return resp.json()
    except Exception as e:
        return {"error": str(e)}


def main() -> int:
    if not pathlib.Path(DRAFTS_FILE).exists():
        print("❌ /tmp/drafts.txt not found — run list step first", file=sys.stderr)
        return 1

    drafts = [
        pathlib.Path(line.strip())
        for line in pathlib.Path(DRAFTS_FILE).read_text().splitlines()
        if line.strip()
    ]

    print(f"📋 {len(drafts)} unpublished drafts found")
    if DRY_RUN:
        print("🔍 DRY RUN — listing only, not publishing")

    count = 0
    success = 0
    failed = []

    for position, draft_path in enumerate(drafts, start=1):
        if count >= MAX_POSTS:
            print(f"ℹ️ MAX_POSTS ({MAX_POSTS}) reached — stopping")
            break

        print(f"\n{'='*60}")
        # 一覧上の位置を表示する (count はスキップ分を含まない投稿試行数で、MAX_POSTS 判定用)
        print(f"[{position}/{len(drafts)}] {draft_path}")

        if not draft_path.exists():
            print(f"  ⚠️ File not found — skipping")
            failed.append(str(draft_path))
            continue

        # 一覧作成後に印が付いたものや frontmatter 外の誤検出を、本文を読み直して除く
        if is_marked_published(draft_path.read_text(encoding="utf-8")):
            print("  ⏭️ published: true — 公開済みのため再投稿しない")
            continue

        # 言語で投稿先を振り分ける。日本語ドラフトを dev.to へ送らない。
        platforms = resolve_platforms(draft_path, PLATFORMS)
        if not platforms:
            print(f"  ⏭️ 言語に合う投稿先がない (requested={PLATFORMS}) — スキップ")
            continue

        count += 1
        title = extract_title(draft_path)
        tags = extract_tags(draft_path)

        print(f"  Title: {title}")
        print(f"  Tags:  {', '.join(tags)}")
        print(f"  Platform: {platforms}")

        if DRY_RUN:
            print(f"  [DRY RUN] Would publish → {platforms}")
            continue

        if not SUPABASE_KEY:
            print("  ❌ SUPABASE_KEY not set", file=sys.stderr)
            return 1

        # Read and strip frontmatter from content
        raw_content = draft_path.read_text(encoding="utf-8")
        content = strip_frontmatter(raw_content)

        # Call EF
        result = call_auto_publish(title, content, tags, platforms)
        print(f"  Response: {json.dumps(result, ensure_ascii=False)[:200]}")

        results = result.get("results", {})
        any_ok = False
        for platform, pdata in results.items():
            if isinstance(pdata, dict) and pdata.get("ok"):
                url = pdata.get("url", "")
                print(f"  ✅ {platform}: {url}")
                any_ok = True
            elif isinstance(pdata, dict):
                err = pdata.get("error", pdata.get("body", "unknown"))
                print(f"  ❌ {platform}: {err}")

        if any_ok:
            record_published(draft_path)
            success += 1
            print("  📝 published: true の印付け対象に追加")
        else:
            failed.append(str(draft_path))
            print(f"  ⚠️ Publish failed — not marking as published")

        if count < len(drafts):
            print(f"  ⏳ Waiting {DELAY}s...")
            time.sleep(DELAY)

    print(f"\n{'='*60}")
    print(f"✅ Complete: {success}/{count} published")
    if failed:
        print(f"❌ Failed ({len(failed)}):")
        for f in failed:
            print(f"  - {f}")

    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
