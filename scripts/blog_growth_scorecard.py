#!/usr/bin/env python3
"""公式ブログの5指標を前日と比べ、重み付きスコアと次の一手を出す（読み取り専用）。

5指標: インプレッション・ページビュー・スキ（いいね）・コメント・売上
（売上はブログ経由のショップ購入額と有料化件数）。集計は DB の
`blog_growth_daily` / `blog_analytics_posts` を service role で呼ぶ。

判定（2026-11-29 利用者承認の「重み付き合計スコア」）:
  各指標の伸び率 = (当日 - 前日) / max(前日, 1)
  合計スコア     = Σ 重み × 伸び率（売上が最も重い）
  前日が 0 の指標は当日 1 以上で伸び率 1.0 以上になる。
  合計スコア > 0 なら「前日超え」で、その日のループは改善を止める。
DB への書き込みは行わない。Python 標準ライブラリのみを使う。
"""
from __future__ import annotations

import argparse
from datetime import date, datetime, timedelta, timezone
import json
import os
from pathlib import Path
import sys
from typing import Any, Callable
import urllib.request

JST = timezone(timedelta(hours=9))
DEFAULT_SUPABASE_URL = "https://smmkxxavexumewbfaqpy.supabase.co"

# 売上 0.40 は実額 0.25 + 有料化件数 0.15 に分ける（金額を推測で足さない）。
WEIGHTS: dict[str, float] = {
    "impressions": 0.10,
    "page_views": 0.20,
    "likes": 0.15,
    "comments": 0.15,
    "sales_jpy": 0.25,
    "paid_conversions": 0.15,
}
REQUIRED_GROWTH_METRICS = tuple(key for key in WEIGHTS if key != "paid_conversions")

LABELS: dict[str, str] = {
    "impressions": "インプレッション",
    "page_views": "ページビュー",
    "likes": "スキ",
    "comments": "コメント",
    "sales_jpy": "売上（円）",
    "paid_conversions": "有料化件数",
}
# いちばん足を引っ張っている指標ごとの、次に打つ施策の種類。
# auto: 記事の公開・既存記事の修正（品質ゲートと上限の範囲で自動）
# approval: デザイン・機能の改善 PR（マージは利用者の承認）
PLAYBOOK: dict[str, dict[str, str]] = {
    "impressions": {
        "kind": "auto",
        "action": "new_post",
        "hint": "検索されやすい課題語で新規記事を1本公開する",
    },
    "page_views": {
        "kind": "auto",
        "action": "rewrite_title",
        "hint": "表示が多く閲覧が少ない記事のタイトルと要約を書き直す",
    },
    "likes": {
        "kind": "auto",
        "action": "rewrite_body",
        "hint": "閲覧が多くスキが少ない記事に、結論と手順の要約を冒頭へ足す",
    },
    "comments": {
        "kind": "auto",
        "action": "rewrite_body",
        "hint": "閲覧が多い記事の末尾に、読者に体験を尋ねる一文を足す",
    },
    "sales_jpy": {
        "kind": "approval",
        "action": "code_pr",
        "hint": "CTA の文言・配置・遷移先を改善する PR を作る",
    },
    "paid_conversions": {
        "kind": "approval",
        "action": "code_pr",
        "hint": "CTA から登録・有料化までの導線を改善する PR を作る",
    },
}

Fetch = Callable[[str, dict[str, Any]], Any]


def jst_today(now: datetime | None = None) -> date:
    return (now or datetime.now(timezone.utc)).astimezone(JST).date()


def growth_rate(today: float, yesterday: float) -> float:
    return (today - yesterday) / max(yesterday, 1)


def pending_metrics(metrics: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Required metrics that have yet to beat yesterday, weakest first."""
    return sorted(
        (
            metric for metric in metrics
            if metric["key"] in REQUIRED_GROWTH_METRICS
            and metric["today"] <= metric["yesterday"]
        ),
        key=lambda metric: (metric["contribution"], -metric["weight"]),
    )


def score(today: dict[str, Any], yesterday: dict[str, Any]) -> dict[str, Any]:
    """重み付き合計スコアと、最も足を引っ張っている指標を返す。"""
    metrics = []
    total = 0.0
    for key, weight in WEIGHTS.items():
        t = float(today.get(key) or 0)
        y = float(yesterday.get(key) or 0)
        rate = growth_rate(t, y)
        contribution = weight * rate
        total += contribution
        metrics.append({
            "key": key,
            "label": LABELS[key],
            "today": int(t),
            "yesterday": int(y),
            "rate": round(rate, 4),
            "weight": weight,
            "contribution": round(contribution, 4),
        })
    pending = pending_metrics(metrics)
    weakest = pending[0]["key"] if pending else None
    achieved = not pending
    return {
        "score": round(total, 4),
        "achieved": achieved,
        "metrics": metrics,
        "weakest": weakest,
        "next_action": None if achieved else {
            "metric": weakest,
            **PLAYBOOK[weakest],
        },
    }


def pick_candidates(posts: list[dict[str, Any]], action: str, limit: int = 3) -> list[dict[str, Any]]:
    """施策の対象にする記事を選ぶ（新規記事のときは空）。"""
    def num(row: dict[str, Any], key: str) -> int:
        return int(row.get(key) or 0)

    if action == "rewrite_title":
        # 表示はされているのに開かれていない記事。
        ranked = sorted(
            posts,
            key=lambda r: (num(r, "views") / max(num(r, "impressions"), 1), -num(r, "impressions")),
        )
        ranked = [r for r in ranked if num(r, "impressions") > 0] or ranked
    elif action == "rewrite_body":
        # 読まれているのに反応がない記事。
        ranked = sorted(
            posts,
            key=lambda r: (-(num(r, "views") - 3 * (num(r, "likes") + num(r, "comments")))),
        )
    else:
        return []
    return [
        {"post_id": r.get("post_id"), "title": r.get("title"), "views": num(r, "views"),
         "likes": num(r, "likes"), "comments": num(r, "comments")}
        for r in ranked[:limit]
    ]


def rpc_fetcher(base_url: str, key: str) -> Fetch:
    def fetch(name: str, params: dict[str, Any]) -> Any:
        req = urllib.request.Request(
            f"{base_url}/rest/v1/rpc/{name}",
            data=json.dumps(params).encode(),
            headers={
                "apikey": key,
                "Authorization": f"Bearer {key}",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=30) as resp:
            return json.load(resp)
    return fetch


def build_scorecard(fetch: Fetch, day: date) -> dict[str, Any]:
    def daily(d: date) -> dict[str, Any]:
        rows = fetch("blog_growth_daily", {"p_day": d.isoformat()})
        values = rows[0] if rows else {}
        missing = [key for key in REQUIRED_GROWTH_METRICS if values.get(key) is None]
        if missing:
            raise ValueError(f"Incomplete blog growth metrics for {d}: {', '.join(missing)}")
        return values

    today_row = daily(day)
    yesterday_row = daily(day - timedelta(days=1))
    result = score(today_row, yesterday_row)
    posts = fetch("blog_analytics_posts", {"p_days": 1}) or []
    action = (result["next_action"] or {}).get("action", "")
    result.update({
        "day": day.isoformat(),
        "compared_with": (day - timedelta(days=1)).isoformat(),
        "candidates": pick_candidates(posts, action),
    })
    return result


def to_markdown(card: dict[str, Any]) -> str:
    lines = [
        f"## ブログ成長スコア {card['day']}（比較: {card['compared_with']}）",
        "",
        f"- 参考スコア: **{card['score']:+.3f}**。5指標の判定は"
        + ("前日超え（本日の改善は停止）" if card["achieved"] else "未達（改善を続行）"),
        "",
        "| 指標 | 当日 | 前日 | 伸び率 | 重み | 寄与 |",
        "|---|---:|---:|---:|---:|---:|",
    ]
    for m in card["metrics"]:
        lines.append(
            f"| {m['label']} | {m['today']} | {m['yesterday']} | {m['rate']:+.2f} | "
            f"{m['weight']:.2f} | {m['contribution']:+.3f} |"
        )
    action = card.get("next_action")
    if action:
        lines += ["", f"- 次の一手（{LABELS[action['metric']]}）: {action['hint']}"
                  f"（{'自動' if action['kind'] == 'auto' else '承認制'}）"]
        for c in card.get("candidates") or []:
            lines.append(f"  - 対象候補: {c['title']}（閲覧 {c['views']} / スキ {c['likes']} / コメント {c['comments']}）")
    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--day", help="JST の対象日 YYYY-MM-DD（既定: 今日）")
    parser.add_argument("--output", type=Path, help="JSON の保存先")
    parser.add_argument("--summary", type=Path, help="Markdown の追記先（GITHUB_STEP_SUMMARY 等）")
    args = parser.parse_args(argv)
    key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "")
    if not key:
        print("SUPABASE_SERVICE_ROLE_KEY is required", file=sys.stderr)
        return 2
    base = os.environ.get("SUPABASE_URL", DEFAULT_SUPABASE_URL).rstrip("/")
    day = date.fromisoformat(args.day) if args.day else jst_today()
    card = build_scorecard(rpc_fetcher(base, key), day)
    text = json.dumps(card, ensure_ascii=False, indent=2)
    if args.output:
        args.output.write_text(text + "\n", encoding="utf-8")
    if args.summary:
        with args.summary.open("a", encoding="utf-8") as fh:
            fh.write(to_markdown(card))
    print(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
