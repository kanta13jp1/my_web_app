#!/usr/bin/env python3
"""公式ブログの指標を返す読み取り専用 MCP サーバー（stdio・標準ライブラリのみ）。

値の出どころは GitHub Actions `blog-growth-scorecard.yml` の成果物（3時間ごと）で、
`gh` CLI の既存ログインで取得する。PC に Supabase の鍵は置かない。
記事や DB を変更する道具は持たない。最新値が要るときは `blog_refresh` が
集計ワークフローを起動して完了を待つ（1分程度）。

登録例（Claude Code）:
  claude mcp add --scope user blog-metrics -- python <このファイルの絶対パス>
"""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
from typing import Any, Callable

SERVER_NAME = "blog-metrics"
SERVER_VERSION = "1.0.0"
PROTOCOL_VERSION = "2025-06-18"
REPO = os.environ.get("BLOG_METRICS_REPO", "kanta13jp1/my_web_app")
WORKFLOW = "blog-growth-scorecard.yml"
ARTIFACT = "blog-growth-scorecard"
JST = timezone(timedelta(hours=9))
DAY_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")

Runner = Callable[[list[str]], str]


def gh_runner(args: list[str]) -> str:
    proc = subprocess.run(["gh", *args], capture_output=True, text=True,
                          encoding="utf-8", timeout=120)
    if proc.returncode != 0:
        raise RuntimeError(f"gh {' '.join(args[:3])} failed: {proc.stderr.strip()[:300]}")
    return proc.stdout


class Source:
    """最新（または指定実行）の集計成果物を取り出す。実行 ID ごとにキャッシュする。"""

    def __init__(self, run: Runner = gh_runner, cache_dir: Path | None = None,
                 sleep: Callable[[float], None] = time.sleep) -> None:
        self.run = run
        self.sleep = sleep
        self.cache_dir = cache_dir or Path(tempfile.gettempdir()) / "blog-metrics-mcp"
        self.last_run: dict[str, Any] | None = None

    def latest_run(self) -> dict[str, Any]:
        out = self.run(["run", "list", "-R", REPO, "-w", WORKFLOW, "-s", "success", "-L", "1",
                        "--json", "databaseId,createdAt,event"])
        runs = json.loads(out or "[]")
        if not runs:
            raise RuntimeError("集計の成功した実行がまだありません。blog_refresh を使ってください。")
        return runs[0]

    def files(self, run: dict[str, Any] | None = None) -> dict[str, Any]:
        run = run or self.latest_run()
        self.last_run = run
        target = self.cache_dir / str(run["databaseId"])
        if not (target / "plan.json").exists():
            if target.exists():
                shutil.rmtree(target)
            target.mkdir(parents=True, exist_ok=True)
            self.run(["run", "download", str(run["databaseId"]), "-R", REPO,
                      "-n", ARTIFACT, "-D", str(target)])
        data: dict[str, Any] = {}
        for name in ("scorecard", "plan", "snapshot"):
            path = target / f"{name}.json"
            data[name] = json.loads(path.read_text(encoding="utf-8")) if path.exists() else None
        return data

    def refresh(self, day: str = "", wait_seconds: int = 300, poll: float = 10.0) -> dict[str, Any]:
        before = datetime.now(timezone.utc) - timedelta(seconds=5)
        args = ["workflow", "run", WORKFLOW, "-R", REPO, "--ref", "main"]
        if day:
            args += ["-f", f"day={day}"]
        self.run(args)
        deadline = time.monotonic() + wait_seconds
        while time.monotonic() < deadline:
            self.sleep(poll)
            runs = json.loads(self.run(["run", "list", "-R", REPO, "-w", WORKFLOW, "-L", "5",
                                        "-e", "workflow_dispatch",
                                        "--json", "databaseId,createdAt,status,conclusion"]) or "[]")
            mine = [r for r in runs if _parse_ts(r["createdAt"]) >= before]
            if mine and mine[0]["status"] == "completed":
                if mine[0]["conclusion"] != "success":
                    raise RuntimeError(f"集計が失敗しました（{mine[0]['conclusion']}）")
                return self.files(mine[0])
        raise RuntimeError("集計が時間内に終わりませんでした。少し待って blog_scorecard を呼んでください。")


def _parse_ts(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def _meta(source: Source) -> dict[str, Any]:
    run = source.last_run or {}
    created = run.get("createdAt")
    age = None
    if created:
        age = round((datetime.now(timezone.utc) - _parse_ts(created)).total_seconds() / 60)
    return {"source_run_id": run.get("databaseId"), "computed_at": created, "age_minutes": age}


# ─── 道具 ──────────────────────────────────────────────────────────
def tool_scorecard(source: Source, args: dict[str, Any]) -> dict[str, Any]:
    day = str(args.get("day") or "").strip()
    if day and not DAY_RE.match(day):
        raise ValueError("day は YYYY-MM-DD（JST）で指定してください")
    data = source.files()
    card = data["scorecard"] or {}
    if day and card.get("day") != day:
        data = source.refresh(day)
        card = data["scorecard"] or {}
    return {**_meta(source), **card}


def tool_plan(source: Source, args: dict[str, Any]) -> dict[str, Any]:
    plan = source.files()["plan"]
    if plan is None:
        raise RuntimeError("この集計には plan.json がありません。blog_refresh を使ってください。")
    return {**_meta(source), **plan}


def tool_post_metrics(source: Source, args: dict[str, Any]) -> dict[str, Any]:
    days = str(args.get("days") or 7)
    if days not in ("1", "7", "30"):
        raise ValueError("days は 1・7・30 のいずれかです")
    sort = str(args.get("sort_by") or "views")
    limit = max(1, min(int(args.get("limit") or 20), 200))
    snap = source.files()["snapshot"]
    if snap is None:
        raise RuntimeError("この集計には記事別の指標がありません。blog_refresh を使ってください。")
    posts = list(snap["posts"].get(days) or [])
    keys = {"views", "impressions", "likes", "comments", "bookmarks", "shares", "cta_clicks"}
    if sort not in keys:
        raise ValueError(f"sort_by は {sorted(keys)} のいずれかです")
    posts.sort(key=lambda p: int(p.get(sort) or 0), reverse=True)
    for p in posts:
        views, imps = int(p.get("views") or 0), int(p.get("impressions") or 0)
        p["click_through_rate"] = round(views / imps, 4) if imps else None
    return {**_meta(source), "days": int(days), "sort_by": sort, "count": len(posts),
            "posts": posts[:limit]}


def tool_actions(source: Source, args: dict[str, Any]) -> dict[str, Any]:
    days = max(1, min(int(args.get("days") or 7), 30))
    snap = source.files()["snapshot"]
    if snap is None:
        raise RuntimeError("この集計には施策履歴がありません。blog_refresh を使ってください。")
    since = (datetime.now(JST) - timedelta(days=days - 1)).date().isoformat()
    rows = [a for a in snap.get("actions") or [] if str(a.get("day_jst") or "") >= since]
    kind = str(args.get("kind") or "").strip()
    if kind:
        rows = [a for a in rows if a.get("kind") == kind]
    return {**_meta(source), "days": days, "count": len(rows), "actions": rows}


def tool_refresh(source: Source, args: dict[str, Any]) -> dict[str, Any]:
    day = str(args.get("day") or "").strip()
    if day and not DAY_RE.match(day):
        raise ValueError("day は YYYY-MM-DD（JST）で指定してください")
    data = source.refresh(day)
    card = data["scorecard"] or {}
    return {**_meta(source), "day": card.get("day"), "score": card.get("score"),
            "achieved": card.get("achieved"), "note": "最新の集計を取り直しました"}


TOOLS: dict[str, dict[str, Any]] = {
    "blog_scorecard": {
        "fn": tool_scorecard,
        "description": "公式ブログの5指標（インプレッション・ページビュー・スキ・コメント・ブログ経由の売上と有料化件数）"
                       "の当日値と前日値、伸び率、重み付き合計スコア、前日超えかどうかを返す。day 省略時は最新集計（今日）。",
        "schema": {"type": "object", "properties": {
            "day": {"type": "string", "description": "JST の日付 YYYY-MM-DD（省略可）"}}},
    },
    "blog_plan": {
        "fn": tool_plan,
        "description": "成長ループの次の一手（新規記事・タイトル修正・本文修正・改善PR）、対象記事の候補、"
                       "本日の施策数と上限、72時間の再修正待ちの記事を返す。",
        "schema": {"type": "object", "properties": {}},
    },
    "blog_post_metrics": {
        "fn": tool_post_metrics,
        "description": "記事ごとの閲覧・インプレッション・クリック率・スキ・コメント・保存・シェア・CTAクリック・主な流入元を返す。",
        "schema": {"type": "object", "properties": {
            "days": {"type": "integer", "enum": [1, 7, 30], "description": "集計期間（日）。既定 7"},
            "sort_by": {"type": "string", "enum": ["views", "impressions", "likes", "comments",
                                                    "bookmarks", "shares", "cta_clicks"]},
            "limit": {"type": "integer", "minimum": 1, "maximum": 200}}},
    },
    "blog_actions": {
        "fn": tool_actions,
        "description": "成長ループが打った施策の履歴（種類・対象記事・理由・修正前後の要約・PR URL）を返す。",
        "schema": {"type": "object", "properties": {
            "days": {"type": "integer", "minimum": 1, "maximum": 30},
            "kind": {"type": "string", "enum": ["new_post", "rewrite_title", "rewrite_body", "code_pr"]}}},
    },
    "blog_refresh": {
        "fn": tool_refresh,
        "description": "集計ワークフローをその場で実行して最新値を取り直す（1分程度）。読み取り専用で、記事やDBは変更しない。",
        "schema": {"type": "object", "properties": {
            "day": {"type": "string", "description": "JST の日付 YYYY-MM-DD（省略時は今日）"}}},
    },
}
READ_ONLY = {"readOnlyHint": True, "destructiveHint": False, "openWorldHint": True}


# ─── JSON-RPC（MCP stdio） ─────────────────────────────────────────
def handle(message: dict[str, Any], source: Source) -> dict[str, Any] | None:
    method = message.get("method")
    msg_id = message.get("id")
    if msg_id is None:  # 通知には返事をしない
        return None
    try:
        if method == "initialize":
            result: Any = {
                "protocolVersion": PROTOCOL_VERSION,
                "capabilities": {"tools": {"listChanged": False}},
                "serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
                "instructions": "my_web_app 公式ブログの指標を返す読み取り専用サーバー。値は最大3時間前の集計で、"
                                "age_minutes で鮮度が分かる。最新値が必要なら blog_refresh。",
            }
        elif method == "ping":
            result = {}
        elif method == "tools/list":
            result = {"tools": [
                {"name": name, "description": t["description"], "inputSchema": t["schema"],
                 "annotations": READ_ONLY}
                for name, t in TOOLS.items()
            ]}
        elif method == "tools/call":
            params = message.get("params") or {}
            tool = TOOLS.get(params.get("name"))
            if tool is None:
                return _error(msg_id, -32602, f"unknown tool: {params.get('name')}")
            try:
                payload = tool["fn"](source, params.get("arguments") or {})
                result = {"content": [{"type": "text",
                                       "text": json.dumps(payload, ensure_ascii=False, indent=2)}],
                          "structuredContent": payload, "isError": False}
            except (ValueError, RuntimeError, subprocess.TimeoutExpired) as exc:
                result = {"content": [{"type": "text", "text": str(exc)}], "isError": True}
        else:
            return _error(msg_id, -32601, f"method not found: {method}")
    except Exception as exc:  # 想定外でもサーバーは落とさない
        return _error(msg_id, -32603, f"internal error: {exc}")
    return {"jsonrpc": "2.0", "id": msg_id, "result": result}


def _error(msg_id: Any, code: int, message: str) -> dict[str, Any]:
    return {"jsonrpc": "2.0", "id": msg_id, "error": {"code": code, "message": message}}


def serve(stdin=sys.stdin, stdout=sys.stdout, source: Source | None = None) -> None:
    source = source or Source()
    for line in stdin:
        line = line.strip()
        if not line:
            continue
        try:
            message = json.loads(line)
        except json.JSONDecodeError:
            reply = _error(None, -32700, "parse error")
        else:
            reply = handle(message, source)
        if reply is not None:
            stdout.write(json.dumps(reply, ensure_ascii=False) + "\n")
            stdout.flush()


if __name__ == "__main__":
    if hasattr(sys.stdin, "reconfigure"):
        sys.stdin.reconfigure(encoding="utf-8")
        sys.stdout.reconfigure(encoding="utf-8")
    serve()
