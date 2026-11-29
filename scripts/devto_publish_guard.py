#!/usr/bin/env python3
"""dev.to へ英語ドラフトを送る前のローカル重複ガード。

`blog_mark_published_status.sh` は dev.to 公開に成功した英語ドラフト (`*-en.md`) の
frontmatter を `published: true` にする。2026-11-27〜28 に、この印が付いた5月の
ドラフトが workflow_dispatch で明示指定され、別 ID で再公開された。

終了コード:
  0 = 公開してよい (published: true ではない)
  1 = 公開済みのため止める
  2 = ドラフトを読めない

dev.to 上の既存記事 (非公開を含む) との照合は schedule-hub の
devto_duplicate_guard.ts が POST 直前に行う。本スクリプトは API キーを使わない一次防御。
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

_FRONTMATTER = re.compile(r"\A﻿?---[ \t]*\r?\n(.*?)\r?\n---[ \t]*(?:\r?\n|\Z)", re.S)
_PUBLISHED = re.compile(r"^published:\s*['\"]?(true|false)['\"]?\s*(?:#.*)?$", re.M | re.I)


def is_marked_published(text: str) -> bool:
    """frontmatter の published が true なら True。frontmatter が無い場合は本文先頭行も見ない。"""
    match = _FRONTMATTER.match(text)
    if not match:
        return False
    flag = _PUBLISHED.search(match.group(1))
    return bool(flag and flag.group(1).lower() == "true")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--draft", required=True, help="英語ドラフトのパス")
    args = parser.parse_args(argv)

    path = Path(args.draft)
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as exc:
        print(f"::error::ドラフトを読めません: {path} ({exc})", file=sys.stderr)
        return 2

    if is_marked_published(text):
        print(f"🛑 {path} は published: true (dev.to 公開済み) のため再公開しません")
        return 1
    print(f"✅ {path} は未公開 — dev.to 側の重複照合へ進みます")
    return 0


if __name__ == "__main__":
    sys.exit(main())
