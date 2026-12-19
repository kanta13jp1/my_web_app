#!/usr/bin/env python3
"""本番インフラヘルス監視のアラート評価器 (Issue #6950).

docs/PROD_HEALTH_MONITORING.md (#6949 で定義) の監視項目 H1〜H7 と閾値を、
health-monitor ワークフローが書き出す docs/health-status.json /
docs/infra-status.json の現在・前回スナップショットに適用し、
項目別レベル (ok / warning / critical / unknown) と総合判定、
オーナー通知要否 (alert) を返す。

- H1〜H4 はスナップショットのみで判定する。到達性は「連続失敗回数」で
  判定する (前回も失敗していれば 2 回連続失敗 = critical)。
- H5 (Sentry) / H6 (デプロイ健全性) / H7 (外部依存) はスナップショットに
  含まれないため、呼び出し側が extras として渡した場合のみ判定し、
  渡されなければ unknown (判定不能であり異常ではない) とする。
- 総合判定は判定可能な項目の最大深刻度。critical のときだけ alert=True
  (ポリシー §3: warning は自動対応せず記録のみ、critical はオーナー通知)。
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Any

LEVEL_ORDER = {"ok": 0, "warning": 1, "critical": 2}


def _level_max(*levels: str) -> str:
    known = [lv for lv in levels if lv in LEVEL_ORDER]
    if not known:
        return "unknown"
    return max(known, key=lambda lv: LEVEL_ORDER[lv])


def _consecutive_level(now_ok: bool, prev_ok: bool | None) -> str:
    """到達性項目の判定: 失敗 1 回 = warning、2 回連続失敗 = critical。"""
    if now_ok:
        return "ok"
    if prev_ok is False:
        return "critical"
    return "warning"


def _firebase_ok(health: dict[str, Any] | None) -> bool | None:
    if not health:
        return None
    entry = (health.get("infra") or {}).get("firebase") or {}
    return entry.get("ok") if isinstance(entry.get("ok"), bool) else None


def _ef_failures(health: dict[str, Any] | None) -> set[str] | None:
    """health-status.json の infra から失敗中の Edge Function 名を返す。"""
    if not health:
        return None
    infra = health.get("infra") or {}
    failed: set[str] = set()
    for name, entry in infra.items():
        if name == "firebase":
            continue
        if isinstance(entry, dict) and entry.get("ok") is False:
            failed.add(name)
    return failed


def _supabase_ok(infra_status: dict[str, Any] | None) -> bool | None:
    if not infra_status:
        return None
    supabase = infra_status.get("supabase") or {}
    value = supabase.get("all_ok")
    return value if isinstance(value, bool) else None


def _tickets_ok(health: dict[str, Any] | None) -> bool | None:
    if not health:
        return None
    tickets = health.get("tickets") or {}
    return tickets.get("ok") if isinstance(tickets.get("ok"), bool) else None


def _evaluate_h2(
    now_failed: set[str] | None, prev_failed: set[str] | None
) -> tuple[str, str]:
    if now_failed is None:
        return "unknown", "health-status.json が無いため判定不能"
    if not now_failed:
        return "ok", "対象 Edge Function は全て ok"
    if len(now_failed) >= 2:
        return (
            "critical",
            f"同時 {len(now_failed)} 件の Edge Function が失敗: "
            + ", ".join(sorted(now_failed)),
        )
    name = next(iter(now_failed))
    if prev_failed is not None and name in prev_failed:
        return "critical", f"{name} が 2 回連続で失敗"
    return "warning", f"{name} が失敗 (1 回目)"


def _evaluate_h5(sentry: Any) -> tuple[str, str]:
    if not isinstance(sentry, dict):
        return "unknown", "Sentry 実績が渡されていないため判定不能"
    if sentry.get("fatal_new"):
        return "critical", "新規 fatal が発生"
    ratios: list[float] = []
    for key, prev_key in (
        ("new_issues", "prev_new_issues"),
        ("error_events", "prev_error_events"),
    ):
        current = sentry.get(key)
        previous = sentry.get(prev_key)
        if isinstance(current, (int, float)) and isinstance(previous, (int, float)):
            if previous > 0:
                ratios.append(current / previous)
            elif current > 0:
                # 前日 0 件からの増加は倍率が定義できないため warning 止まり。
                ratios.append(2.0)
            else:
                ratios.append(1.0)
    if not ratios:
        return "unknown", "Sentry の前日比較データが不足"
    ratio = max(ratios)
    if ratio >= 5.0:
        return "critical", f"エラー指標が前日比 {ratio:.1f} 倍"
    if ratio >= 2.0:
        return "warning", f"エラー指標が前日比 {ratio:.1f} 倍"
    return "ok", f"エラー指標は平常範囲 (最大 {ratio:.1f} 倍)"


def _evaluate_h6(extras: dict[str, Any]) -> tuple[str, str]:
    status = extras.get("deploy_prod_status")
    if status == "failure":
        return "critical", "直近の本番デプロイ (deploy-prod) が failure"
    if status == "success":
        return "ok", "直近の本番デプロイは success"
    return "unknown", "deploy-prod の直近実行結果が渡されていないため判定不能"


def _evaluate_h7(extras: dict[str, Any]) -> tuple[str, str]:
    deps = extras.get("external_deps")
    if not isinstance(deps, list):
        return "unknown", "外部依存の状態が渡されていないため判定不能"
    down_no_fallback = [
        d.get("name", "?") for d in deps
        if isinstance(d, dict) and d.get("down") and not d.get("fallback_available")
    ]
    down_with_fallback = [
        d.get("name", "?") for d in deps
        if isinstance(d, dict) and d.get("down") and d.get("fallback_available")
    ]
    if down_no_fallback:
        return (
            "critical",
            "フォールバック不能な外部依存が障害: " + ", ".join(down_no_fallback),
        )
    if down_with_fallback:
        return (
            "warning",
            "外部依存が障害 (フォールバックで継続可能): "
            + ", ".join(down_with_fallback),
        )
    return "ok", "外部依存は全て正常"


def evaluate_health(
    health: dict[str, Any] | None,
    infra_status: dict[str, Any] | None,
    prev_health: dict[str, Any] | None = None,
    prev_infra_status: dict[str, Any] | None = None,
    extras: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """H1〜H7 を評価し、項目別レベルと総合判定・通知要否を返す。"""
    extras = extras or {}
    items: dict[str, dict[str, str]] = {}

    h1_now, h1_prev = _firebase_ok(health), _firebase_ok(prev_health)
    items["H1"] = {
        "level": "unknown" if h1_now is None else _consecutive_level(h1_now, h1_prev),
        "detail": "Firebase Hosting 到達性",
    }

    h2_level, h2_detail = _evaluate_h2(_ef_failures(health), _ef_failures(prev_health))
    items["H2"] = {"level": h2_level, "detail": h2_detail}

    h3_now, h3_prev = _supabase_ok(infra_status), _supabase_ok(prev_infra_status)
    items["H3"] = {
        "level": "unknown" if h3_now is None else _consecutive_level(h3_now, h3_prev),
        "detail": "Supabase 到達性 (supabase.all_ok)",
    }

    h4_now, h4_prev = _tickets_ok(health), _tickets_ok(prev_health)
    items["H4"] = {
        "level": "unknown" if h4_now is None else _consecutive_level(h4_now, h4_prev),
        "detail": "サポートチケット取得経路 (admin-hub support.list)",
    }

    h5_level, h5_detail = _evaluate_h5(extras.get("sentry"))
    items["H5"] = {"level": h5_level, "detail": h5_detail}

    h6_level, h6_detail = _evaluate_h6(extras)
    items["H6"] = {"level": h6_level, "detail": h6_detail}

    h7_level, h7_detail = _evaluate_h7(extras)
    items["H7"] = {"level": h7_level, "detail": h7_detail}

    overall = _level_max(*(item["level"] for item in items.values()))
    alert_reasons = [
        f"{key}: {item['detail']}"
        for key, item in items.items()
        if item["level"] == "critical"
    ]
    return {
        "items": items,
        "overall": overall,
        # ポリシー §3: critical のときだけオーナーへ通知する。
        "alert": overall == "critical",
        "alert_reasons": alert_reasons,
    }


def _load_json(path: str | None) -> dict[str, Any] | None:
    if not path:
        return None
    file = Path(path)
    if not file.exists():
        return None
    return json.loads(file.read_text(encoding="utf-8"))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="H1-H7 ヘルスアラート評価")
    parser.add_argument("--health", required=True, help="現在の health-status.json")
    parser.add_argument("--infra", required=True, help="現在の infra-status.json")
    parser.add_argument("--prev-health", help="前回の health-status.json")
    parser.add_argument("--prev-infra", help="前回の infra-status.json")
    parser.add_argument("--extras", help="H5-H7 用の追加指標 JSON")
    parser.add_argument("--out", help="評価結果 JSON の書き出し先")
    args = parser.parse_args(argv)

    result = evaluate_health(
        _load_json(args.health),
        _load_json(args.infra),
        _load_json(args.prev_health),
        _load_json(args.prev_infra),
        _load_json(args.extras) or {},
    )
    rendered = json.dumps(result, ensure_ascii=False, indent=2)
    print(rendered)
    if args.out:
        Path(args.out).write_text(rendered + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
