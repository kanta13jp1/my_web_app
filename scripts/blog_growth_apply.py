#!/usr/bin/env python3
"""公式ブログ成長ループの「次の一手」を決め、記事への施策を安全に適用する。

2026-11-29 利用者承認の方針:
  - 3時間ごとに前日比の重み付き合計スコアを見る。前日超えならその日は何もしない。
  - 最も足を引っ張っている指標から、1回に1つだけ施策を打つ。
  - 記事（新規公開・既存記事のタイトル/要約/本文の修正）は自動。
  - デザイン・機能の改善は PR を作るまで（マージは利用者の承認）。1日1件まで。

サブコマンド:
  plan   スコアカード・今日の施策ログ・次に打てる一手と対象候補を JSON で出す（読み取り専用）
  apply  plan と同じ判定をやり直したうえで施策を1つ適用し、ログに残す

ガード（apply は条件を満たさないと何も書き込まない）:
  - 前日超え達成済みの日は適用しない
  - 施策ごとの1日上限（DAILY_LIMITS）
  - 次の一手の順番（足を引っ張る指標の順に、上限に達していない最初の施策だけ）
  - 同じ記事は72時間再修正しない（効果の測定窓を守る）
  - 本文修正は既存本文の8割未満に縮めない。生の YAML・短すぎる本文は公開しない
  - 修正前のタイトル・要約・本文をログに保全する（手動で戻せる）
"""
from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import importlib.util
import json
import os
from pathlib import Path
import re
import sys
from typing import Any
import urllib.parse

ROOT = Path(__file__).resolve().parent


def _load(name: str):
    spec = importlib.util.spec_from_file_location(name, ROOT / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules.setdefault(name, module)
    spec.loader.exec_module(module)
    return module


scorecard = _load("blog_growth_scorecard")
publisher = _load("publish_app_blog_post")

DAILY_LIMITS: dict[str, int] = {
    "new_post": 3,
    "rewrite_title": 2,
    "rewrite_body": 2,
    "code_pr": 1,
}
COOLDOWN = timedelta(hours=72)
MIN_BODY_KEEP_RATIO = 0.8
TITLE_RANGE = (8, 80)
PR_URL_RE = re.compile(r"^https://github\.com/kanta13jp1/my_web_app/pull/\d+$")
LOOP_NOTE = "blog-growth-loop"
# 当初は 72時間仮説窓 BLOG-H-20261127-01 の保護のため 12/1 開始としていたが、
# 2026-11-30 利用者の指示「すぐに対応して欲しい」により 11/30 から開始する。
LOOP_START_DAY = "2026-11-30"


class Store:
    """施策ログと記事の読み書き（PostgREST・service role）。"""

    def __init__(self, client: Any) -> None:
        self.client = client

    def actions_since(self, since: datetime) -> list[dict[str, Any]]:
        q = urllib.parse.quote(since.astimezone(timezone.utc).isoformat(), safe="")
        return self.client._request_json(
            "GET",
            "/rest/v1/blog_growth_actions?select=id,day_jst,kind,post_id,metric,created_at"
            f"&created_at=gte.{q}&order=created_at.desc&limit=500",
        ) or []

    def action_log_since(self, since: datetime) -> list[dict[str, Any]]:
        """施策の履歴（理由・修正前後の要約・PR URL を含む）。本文全文は含まれない。"""
        q = urllib.parse.quote(since.astimezone(timezone.utc).isoformat(), safe="")
        return self.client._request_json(
            "GET",
            "/rest/v1/blog_growth_actions?select=id,day_jst,kind,post_id,metric,score,detail,created_at"
            f"&created_at=gte.{q}&order=created_at.desc&limit=500",
        ) or []

    def get_post(self, post_id: str) -> dict[str, Any] | None:
        pid = urllib.parse.quote(post_id, safe="")
        rows = self.client._request_json(
            "GET",
            "/rest/v1/blog_posts?select=id,title,status,content,content_preview,tags"
            f"&id=eq.{pid}&limit=1",
        ) or []
        return rows[0] if rows else None

    def update_post(self, post_id: str, fields: dict[str, Any]) -> dict[str, Any]:
        return self.client.promote_draft_to_posted(post_id, fields)

    def log(self, row: dict[str, Any]) -> None:
        self.client._request_json(
            "POST", "/rest/v1/blog_growth_actions", body=row, prefer="return=minimal",
        )


def action_order(card: dict[str, Any]) -> list[str]:
    """足を引っ張る指標の順に、打つべき施策を重複なく並べる。"""
    metrics = scorecard.pending_metrics(card["metrics"])
    order: list[str] = []
    for m in metrics:
        action = scorecard.PLAYBOOK[m["key"]]["action"]
        if action not in order:
            order.append(action)
    return order


def build_plan(fetch: Any, store: Store, *, now: datetime) -> dict[str, Any]:
    today = scorecard.jst_today(now)
    card = scorecard.build_scorecard(fetch, today)
    recent = store.actions_since(now - COOLDOWN)
    used = {k: 0 for k in DAILY_LIMITS}
    for row in recent:
        if row.get("day_jst") == today.isoformat() and row.get("kind") in used:
            used[row["kind"]] += 1
    cooling = sorted({str(r["post_id"]) for r in recent
                      if r.get("post_id") and r.get("kind") in ("rewrite_title", "rewrite_body")})
    next_action = None
    waiting = today.isoformat() < LOOP_START_DAY
    if not card["achieved"] and not waiting:
        for action in action_order(card):
            if used[action] < DAILY_LIMITS[action]:
                next_action = action
                break
    candidates: list[dict[str, Any]] = []
    if next_action in ("rewrite_title", "rewrite_body"):
        posts = fetch("blog_analytics_posts", {"p_days": 7}) or []
        posts = [p for p in posts if str(p.get("post_id")) not in cooling]
        candidates = scorecard.pick_candidates(posts, next_action, limit=3)
    metric = next(
        (m["key"] for m in scorecard.pending_metrics(card["metrics"])
         if scorecard.PLAYBOOK[m["key"]]["action"] == next_action),
        None,
    )
    return {
        "day": today.isoformat(),
        "score": card["score"],
        "achieved": card["achieved"],
        "waiting_until": LOOP_START_DAY if waiting else None,
        "metrics": card["metrics"],
        "next_action": next_action,
        "metric": metric,
        "hint": scorecard.PLAYBOOK[metric]["hint"] if metric else "",
        "requires_approval": next_action == "code_pr",
        "used_today": used,
        "limits": DAILY_LIMITS,
        "cooling_post_ids": cooling,
        "candidates": candidates,
    }


SNAPSHOT_WINDOWS = (1, 7, 30)


def build_snapshot(fetch: Any, store: Store, *, now: datetime) -> dict[str, Any]:
    """MCP・解析用の読み取り専用スナップショット（記事別指標と施策履歴）。"""
    posts = {str(d): fetch("blog_analytics_posts", {"p_days": d}) or [] for d in SNAPSHOT_WINDOWS}
    actions = store.action_log_since(now - timedelta(days=30))
    for row in actions:
        before = (row.get("detail") or {}).get("before")
        if isinstance(before, dict) and "content" in before:
            text = str(before.get("content") or "")
            before["content"] = text[:400] + ("…" if len(text) > 400 else "")
    return {
        "generated_at": now.astimezone(timezone.utc).isoformat(),
        "day": scorecard.jst_today(now).isoformat(),
        "posts": posts,
        "actions": actions,
    }


def _decode(content_b64: str) -> str:
    return publisher.decode_content_b64(content_b64) if content_b64 else ""


def apply_action(
    fetch: Any,
    store: Store,
    *,
    action: str,
    now: datetime,
    post_id: str = "",
    title: str = "",
    preview: str = "",
    content_b64: str = "",
    pr_url: str = "",
    reason: str = "",
    dry_run: bool = False,
) -> dict[str, Any]:
    plan = build_plan(fetch, store, now=now)
    base = {"action": action, "day": plan["day"], "score": plan["score"], "dry_run": dry_run}
    if plan["waiting_until"]:
        return {**base, "ok": True, "applied": False,
                "skipped": f"loop_starts:{plan['waiting_until']}"}
    if plan["achieved"]:
        return {**base, "ok": True, "applied": False, "skipped": "already_achieved"}
    if action != plan["next_action"]:
        return {**base, "ok": False, "applied": False,
                "skipped": f"not_next_action:{plan['next_action']}"}
    if not reason.strip():
        return {**base, "ok": False, "applied": False, "skipped": "reason_required"}

    log_row: dict[str, Any] = {
        "kind": action,
        "metric": plan["metric"],
        "score": plan["score"],
        "detail": {"reason": reason.strip()[:500]},
    }

    if action == "new_post":
        result = publisher.publish_app_blog(
            client=store.client,
            raw_markdown=_decode(content_b64),
            preview_override=preview,
            notes=LOOP_NOTE,
            dry_run=dry_run,
        )
        if result["dedup_action"].startswith("duplicate"):
            return {**base, "ok": True, "applied": False, "skipped": result["dedup_action"],
                    "post_id": result["post_id"]}
        log_row["post_id"] = None if dry_run else result["post_id"]
        log_row["detail"].update({"title": result["title"], "app_url": result["app_url"]})
        out = {**base, "ok": True, "applied": not dry_run, "post_id": result["post_id"],
               "app_url": result["app_url"], "title": result["title"]}

    elif action in ("rewrite_title", "rewrite_body"):
        if not post_id:
            return {**base, "ok": False, "applied": False, "skipped": "post_id_required"}
        if post_id in plan["cooling_post_ids"]:
            return {**base, "ok": False, "applied": False, "skipped": "cooldown_72h"}
        post = store.get_post(post_id)
        if not post or post.get("status") != "posted":
            return {**base, "ok": False, "applied": False, "skipped": "post_not_published"}
        fields: dict[str, Any] = {}
        if action == "rewrite_title":
            new_title = title.strip()
            if not (TITLE_RANGE[0] <= len(new_title) <= TITLE_RANGE[1]):
                return {**base, "ok": False, "applied": False, "skipped": "invalid_title_length"}
            fields["title"] = new_title
            if preview.strip():
                fields["content_preview"] = publisher._strip_inline_markdown(preview.strip())[
                    : publisher.MAX_PREVIEW_CHARS]
        else:
            article = publisher.parse_markdown_article(
                _decode(content_b64),
                title_override=str(post.get("title") or ""),
                preview_override=preview,
            )
            old_len = len(re.sub(r"\s+", "", str(post.get("content") or "")))
            new_len = len(re.sub(r"\s+", "", article["content"]))
            if new_len < old_len * MIN_BODY_KEEP_RATIO:
                return {**base, "ok": False, "applied": False,
                        "skipped": f"body_shrunk:{new_len}<{old_len}"}
            fields["content"] = article["content"]
            fields["content_preview"] = article["content_preview"]
        fields["updated_at"] = now.astimezone(timezone.utc).isoformat()
        log_row["post_id"] = post_id
        log_row["detail"]["before"] = {k: post.get(k) for k in fields if k != "updated_at"}
        log_row["detail"]["after"] = {k: v for k, v in fields.items()
                                      if k not in ("updated_at", "content")}
        if not dry_run:
            store.update_post(post_id, fields)
        out = {**base, "ok": True, "applied": not dry_run, "post_id": post_id,
               "changed": sorted(k for k in fields if k != "updated_at")}

    elif action == "code_pr":
        if not PR_URL_RE.match(pr_url.strip()):
            return {**base, "ok": False, "applied": False, "skipped": "invalid_pr_url"}
        log_row["detail"]["pr_url"] = pr_url.strip()
        out = {**base, "ok": True, "applied": not dry_run, "pr_url": pr_url.strip(),
               "note": "マージは利用者の承認後"}
    else:
        return {**base, "ok": False, "applied": False, "skipped": "unknown_action"}

    if not dry_run:
        store.log(log_row)
    return out


def _env_client() -> tuple[Any, Any]:
    key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "")
    if not key:
        raise SystemExit("SUPABASE_SERVICE_ROLE_KEY is required")
    base = os.environ.get("SUPABASE_URL", scorecard.DEFAULT_SUPABASE_URL).rstrip("/")
    client = publisher.SupabaseRestClient(supabase_url=base, credential=key)
    return scorecard.rpc_fetcher(base, key), client


def plan_markdown(plan: dict[str, Any]) -> str:
    lines = [f"## ブログ成長ループ {plan['day']}", "",
             f"- 合計スコア {plan['score']:+.3f} → "
             + ("5指標が前日超え（本日は施策なし）" if plan["achieved"] else "5指標のうち未達あり")]
    if plan["waiting_until"]:
        lines.append(f"- 施策は {plan['waiting_until']} から")
    if plan["next_action"]:
        lines.append(f"- 次の一手: `{plan['next_action']}`（{plan['hint']}）"
                     + ("・承認制" if plan["requires_approval"] else "・自動"))
    used = ", ".join(f"{k} {plan['used_today'][k]}/{v}" for k, v in plan["limits"].items())
    lines.append(f"- 本日の施策: {used}")
    for c in plan["candidates"]:
        lines.append(f"  - 候補: {c['title']}（閲覧 {c['views']} / スキ {c['likes']}）")
    return "\n".join(lines) + "\n"


def skip_annotation(result: dict[str, Any]) -> str | None:
    """ガード拒否の理由を GitHub Actions annotation として返す。

    拒否は exit 1 のまま（fail-closed）だが、理由が result.json artifact の
    中にしか無いと、失敗通知だけでは原因を切り分けられない。annotation に
    出せば run ページと annotations API で理由をそのまま読める。
    """
    if result.get("ok", True):
        return None
    reason = str(result.get("skipped") or "unknown")
    message = f"action={result.get('action')} skipped={reason} applied=false"
    escaped = message.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    return f"::error title=Blog Growth Apply skipped::{escaped}"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="mode", required=True)
    p_plan = sub.add_parser("plan")
    p_apply = sub.add_parser("apply")
    p_snap = sub.add_parser("snapshot")
    for p in (p_plan, p_apply, p_snap):
        p.add_argument("--output", type=Path)
        p.add_argument("--summary", type=Path)
    p_apply.add_argument("--action", required=True, choices=sorted(DAILY_LIMITS))
    p_apply.add_argument("--post-id", default="")
    p_apply.add_argument("--title", default="")
    p_apply.add_argument("--preview", default="")
    p_apply.add_argument("--content-b64", default=os.environ.get("CONTENT_B64", ""))
    p_apply.add_argument("--pr-url", default="")
    p_apply.add_argument("--reason", default="")
    p_apply.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)

    fetch, client = _env_client()
    store = Store(client)
    now = datetime.now(timezone.utc)
    if args.mode == "plan":
        result = build_plan(fetch, store, now=now)
        summary = plan_markdown(result)
    elif args.mode == "snapshot":
        result = build_snapshot(fetch, store, now=now)
        summary = (f"- スナップショット: 記事 {len(result['posts']['7'])} 件（7日）・"
                   f"施策履歴 {len(result['actions'])} 件（30日）\n")
    else:
        try:
            result = apply_action(
                fetch, store, action=args.action, now=now, post_id=args.post_id.strip(),
                title=args.title, preview=args.preview, content_b64=args.content_b64,
                pr_url=args.pr_url, reason=args.reason, dry_run=args.dry_run,
            )
        except ValueError as exc:  # 品質ゲート（短すぎる本文・不正な base64 等）
            result = {"ok": False, "applied": False, "action": args.action,
                      "skipped": f"quality_gate:{exc}"}
        summary = "## ブログ成長ループ 施策適用\n\n```json\n" + json.dumps(
            result, ensure_ascii=False, indent=2, default=str) + "\n```\n"
    text = json.dumps(result, ensure_ascii=False, indent=2, default=str)
    if args.output:
        args.output.write_text(text + "\n", encoding="utf-8")
    if args.summary:
        with args.summary.open("a", encoding="utf-8") as fh:
            fh.write(summary)
    print(text)
    annotation = skip_annotation(result)
    if annotation:
        # annotation は stdout でしか処理されない。現行 workflow は Apply の
        # stdout を捨てているため、stderr にも出してジョブログに理由を残す。
        print(annotation)
        print(annotation, file=sys.stderr)
    return 0 if result.get("ok", True) else 1


if __name__ == "__main__":
    sys.exit(main())
