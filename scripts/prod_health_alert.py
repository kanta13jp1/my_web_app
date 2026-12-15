#!/usr/bin/env python3
"""Production health alert evaluator (Issue #6950).

Implements the monitoring items and thresholds defined in
docs/PROD_HEALTH_MONITORING.md (#6949, parent #6765) on top of the status
files the existing health-monitor workflow already publishes every two
hours (docs/health-status.json + docs/infra-status.json).

Levels per item follow the definition document:
  - warning:  a single failure (record only, no automatic action)
  - critical: two consecutive failures, or the item-specific critical rule
              in the definition table (owner notification)

The notification route is the repository's established alert pattern
(a GitHub issue, cf. config-size-monitor / schedule-resilience-watch):
this script only *evaluates* and renders the alert; the workflow step
performs the actual issue create/comment with its GITHUB_TOKEN.

Items without an automated data source in this repository are reported
as ``not_evaluated`` instead of being guessed (the definition document
forbids treating unmeasured numbers as fixed thresholds):
  - H5 (Sentry surge) is evaluated only when --sentry-status JSON is given.
  - H7 (external dependencies) only when --external-status JSON is given.
  - H6 (deploy health) only when --deploy-status JSON is given.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path
from typing import Any

LEVEL_OK = "ok"
LEVEL_WARNING = "warning"
LEVEL_CRITICAL = "critical"
LEVEL_NOT_EVALUATED = "not_evaluated"

_SEVERITY = {LEVEL_OK: 0, LEVEL_WARNING: 1, LEVEL_CRITICAL: 2}


def _worse(a: str, b: str) -> str:
    if a == LEVEL_NOT_EVALUATED:
        return b
    if b == LEVEL_NOT_EVALUATED:
        return a
    return a if _SEVERITY[a] >= _SEVERITY[b] else b


def _consecutive_level(current_ok: bool, previous_ok: bool | None) -> str:
    """Definition rule: 1 failure = warning, 2 consecutive = critical."""
    if current_ok:
        return LEVEL_OK
    if previous_ok is False:
        return LEVEL_CRITICAL
    return LEVEL_WARNING


def _snapshot(health: dict[str, Any] | None, infra: dict[str, Any] | None) -> dict[str, Any]:
    """Normalise one run's health-status + infra-status pair."""
    snap: dict[str, Any] = {"firebase_ok": None, "ef": {}, "supabase_ok": None, "tickets_ok": None}
    if health:
        infra_section = health.get("infra") or {}
        firebase = infra_section.get("firebase") or {}
        if "ok" in firebase:
            snap["firebase_ok"] = bool(firebase["ok"])
        for name, entry in infra_section.items():
            if name == "firebase" or not isinstance(entry, dict) or "ok" not in entry:
                continue
            snap["ef"][name] = bool(entry["ok"])
        tickets = health.get("tickets") or {}
        if "ok" in tickets:
            snap["tickets_ok"] = bool(tickets["ok"])
    if infra:
        supabase = infra.get("supabase") or {}
        if "all_ok" in supabase:
            snap["supabase_ok"] = bool(supabase["all_ok"])
        # infra-status also carries a firebase reading; only use it when the
        # health-status reading is missing.
        if snap["firebase_ok"] is None:
            fb = infra.get("firebase") or {}
            if "ok" in fb:
                snap["firebase_ok"] = bool(fb["ok"])
    return snap


def evaluate(
    current: dict[str, Any],
    previous: dict[str, Any] | None,
    *,
    deploy_status: dict[str, Any] | None = None,
    sentry_status: dict[str, Any] | None = None,
    external_status: list[dict[str, Any]] | None = None,
) -> dict[str, Any]:
    """Evaluate H1-H7 for one run. Returns the report dict."""
    cur = _snapshot(current.get("health"), current.get("infra"))
    prev = _snapshot(previous.get("health"), previous.get("infra")) if previous else None
    items: list[dict[str, Any]] = []

    # H1: site reachability (Firebase Hosting)
    if cur["firebase_ok"] is None:
        items.append({"id": "H1", "name": "サイト到達性 (Firebase Hosting)",
                      "level": LEVEL_NOT_EVALUATED, "detail": "firebase reading missing"})
    else:
        level = _consecutive_level(cur["firebase_ok"], prev["firebase_ok"] if prev else None)
        items.append({"id": "H1", "name": "サイト到達性 (Firebase Hosting)", "level": level,
                      "detail": f"current_ok={cur['firebase_ok']}, previous_ok={prev['firebase_ok'] if prev else None}"})

    # H2: key Edge Functions
    if not cur["ef"]:
        items.append({"id": "H2", "name": "主要 Edge Function 稼働",
                      "level": LEVEL_NOT_EVALUATED, "detail": "no EF readings"})
    else:
        failing = sorted(name for name, ok in cur["ef"].items() if not ok)
        if not failing:
            level = LEVEL_OK
        elif len(failing) >= 2:
            level = LEVEL_CRITICAL  # simultaneous 2+ failures (definition)
        else:
            prev_ok = prev["ef"].get(failing[0]) if prev else None
            level = _consecutive_level(False, prev_ok)
        items.append({"id": "H2", "name": "主要 Edge Function 稼働", "level": level,
                      "detail": f"failing={failing}"})

    # H3: Supabase reachability
    if cur["supabase_ok"] is None:
        items.append({"id": "H3", "name": "Supabase 到達性",
                      "level": LEVEL_NOT_EVALUATED, "detail": "supabase.all_ok missing"})
    else:
        level = _consecutive_level(cur["supabase_ok"], prev["supabase_ok"] if prev else None)
        items.append({"id": "H3", "name": "Supabase 到達性", "level": level,
                      "detail": f"all_ok={cur['supabase_ok']}, previous_all_ok={prev['supabase_ok'] if prev else None}"})

    # H4: support ticket fetch path
    if cur["tickets_ok"] is None:
        items.append({"id": "H4", "name": "サポートチケット取得経路",
                      "level": LEVEL_NOT_EVALUATED, "detail": "tickets reading missing"})
    else:
        level = _consecutive_level(cur["tickets_ok"], prev["tickets_ok"] if prev else None)
        items.append({"id": "H4", "name": "サポートチケット取得経路", "level": level,
                      "detail": f"ok={cur['tickets_ok']}, previous_ok={prev['tickets_ok'] if prev else None}"})

    # H5: Sentry error surge (relative thresholds from the definition)
    if sentry_status is None:
        items.append({"id": "H5", "name": "エラーログ急増 (Sentry)",
                      "level": LEVEL_NOT_EVALUATED,
                      "detail": "no Sentry data source configured; absolute counts unmeasured"})
    else:
        items.append(_evaluate_sentry(sentry_status))

    # H6: deploy health (latest deploy-prod conclusion)
    if deploy_status is None:
        items.append({"id": "H6", "name": "デプロイ健全性",
                      "level": LEVEL_NOT_EVALUATED, "detail": "no deploy status supplied"})
    else:
        conclusion = str(deploy_status.get("conclusion") or "")
        level = LEVEL_CRITICAL if conclusion == "failure" else LEVEL_OK
        items.append({"id": "H6", "name": "デプロイ健全性", "level": level,
                      "detail": f"latest deploy-prod conclusion={conclusion or 'unknown'}"})

    # H7: external dependency outage
    if external_status is None:
        items.append({"id": "H7", "name": "外部依存の障害",
                      "level": LEVEL_NOT_EVALUATED,
                      "detail": "no external dependency status supplied"})
    else:
        down = [d for d in external_status if not d.get("ok", True)]
        if not down:
            level = LEVEL_OK
        elif any(not d.get("fallback_available", True) for d in down):
            level = LEVEL_CRITICAL
        else:
            level = LEVEL_WARNING
        items.append({"id": "H7", "name": "外部依存の障害", "level": level,
                      "detail": f"down={[d.get('name') for d in down]}"})

    overall = LEVEL_OK
    for item in items:
        overall = _worse(overall, item["level"])

    return {
        "overall": overall,
        "should_notify": overall == LEVEL_CRITICAL,
        "items": items,
    }


def _evaluate_sentry(status: dict[str, Any]) -> dict[str, Any]:
    if status.get("fatal_new"):
        return {"id": "H5", "name": "エラーログ急増 (Sentry)", "level": LEVEL_CRITICAL,
                "detail": "new fatal issue detected"}
    ratios: list[float] = []
    notes: list[str] = []
    for cur_key, prev_key in (("events", "prev_events"), ("new_issues", "prev_new_issues")):
        cur_v = status.get(cur_key)
        prev_v = status.get(prev_key)
        if cur_v is None or prev_v is None:
            continue
        if prev_v > 0:
            ratios.append(cur_v / prev_v)
        elif cur_v > 0:
            notes.append(f"{cur_key}: previous=0, current={cur_v} (ratio undefined)")
    if ratios:
        worst = max(ratios)
        level = LEVEL_CRITICAL if worst >= 5 else LEVEL_WARNING if worst >= 2 else LEVEL_OK
        return {"id": "H5", "name": "エラーログ急増 (Sentry)", "level": level,
                "detail": f"max ratio vs previous day={worst:.2f}"}
    if notes:
        return {"id": "H5", "name": "エラーログ急増 (Sentry)", "level": LEVEL_WARNING,
                "detail": "; ".join(notes)}
    return {"id": "H5", "name": "エラーログ急増 (Sentry)", "level": LEVEL_OK,
            "detail": "no events in current or previous window"}


def alert_title(report: dict[str, Any], *, simulation: bool) -> str:
    critical_ids = [i["id"] for i in report["items"] if i["level"] == LEVEL_CRITICAL]
    prefix = "[SIMULATION] " if simulation else ""
    return f"{prefix}[alert][critical] 本番ヘルス監視: {', '.join(critical_ids)} が重大閾値に到達"


def render_issue_body(report: dict[str, Any], *, simulation: bool, run_url: str = "") -> str:
    lines: list[str] = []
    if simulation:
        lines += [
            "> **これはシミュレーションです。** 実障害ではありません。",
            "> #6950 の受け入れ条件（異常を模擬した場合にアラートが飛ぶこと）の検証として、",
            "> 異常データを評価器へ入力し、アラート経路（本 Issue の起票）を確認しています。",
            "",
        ]
    lines += [
        "本番ヘルス監視（`docs/PROD_HEALTH_MONITORING.md` の定義、#6950 実装）が critical を検出しました。",
        "定義 §3: critical はオーナーへ通知する。自動ロールバックは行わない。",
        "",
        "| # | 項目 | レベル | 詳細 |",
        "|---|---|---|---|",
    ]
    for item in report["items"]:
        lines.append(f"| {item['id']} | {item['name']} | {item['level']} | {item['detail']} |")
    lines += ["", f"総合レベル: **{report['overall']}**"]
    if run_url:
        lines += ["", f"実行: {run_url}"]
    lines += ["", "監視定義: docs/PROD_HEALTH_MONITORING.md / 実装: scripts/prod_health_alert.py"]
    return "\n".join(lines) + "\n"


def render_summary(report: dict[str, Any], *, simulation: bool) -> str:
    lines = ["## Prod Health Alert (#6950)", ""]
    if simulation:
        lines += ["**SIMULATION** — simulated anomaly input, not a real incident.", ""]
    lines += [f"Overall: **{report['overall']}**  Notify: {report['should_notify']}", "",
              "| # | 項目 | レベル | 詳細 |", "|---|---|---|---|"]
    for item in report["items"]:
        lines.append(f"| {item['id']} | {item['name']} | {item['level']} | {item['detail']} |")
    return "\n".join(lines) + "\n"


def simulated_inputs() -> tuple[dict[str, Any], dict[str, Any]]:
    """Anomaly fixture: Firebase down in both the previous and current run
    (H1 critical = 2 consecutive failures) plus one EF down twice (H2)."""
    def snap(firebase_ok: bool, ef_ok: bool) -> dict[str, Any]:
        return {
            "health": {
                "tickets": {"http_code": "200", "count": 0, "ok": True},
                "infra": {
                    "firebase": {"code": "200" if firebase_ok else "000", "ok": firebase_ok},
                    "get-home-dashboard": {"code": "200" if ef_ok else "500", "ok": ef_ok},
                    "guitar-recording-studio": {"code": "200", "ok": True},
                    "health-check": {"code": "200", "ok": True},
                },
            },
            "infra": {
                "firebase": {"code": "200" if firebase_ok else "000", "ok": firebase_ok},
                "supabase": {"all_ok": True, "results": "simulated"},
            },
        }

    return snap(False, False), snap(False, False)


def _load_json(path: str | None) -> dict[str, Any] | None:
    if not path:
        return None
    p = Path(path)
    if not p.exists():
        return None
    return json.loads(p.read_text(encoding="utf-8"))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--health-status")
    parser.add_argument("--previous-health-status")
    parser.add_argument("--infra-status")
    parser.add_argument("--previous-infra-status")
    parser.add_argument("--deploy-status")
    parser.add_argument("--sentry-status")
    parser.add_argument("--external-status")
    parser.add_argument("--simulate", action="store_true",
                        help="evaluate the built-in anomaly fixture instead of real status files")
    parser.add_argument("--output", required=True)
    parser.add_argument("--issue-body")
    parser.add_argument("--issue-title-output")
    parser.add_argument("--github-output")
    parser.add_argument("--github-step-summary")
    parser.add_argument("--run-url", default="")
    args = parser.parse_args(argv)

    simulation = bool(args.simulate)
    if simulation:
        current_pair, previous_pair = simulated_inputs()
        current = current_pair
        previous: dict[str, Any] | None = previous_pair
        deploy_status = {"conclusion": "success"}
        sentry_status = None
        external_status = None
    else:
        current = {"health": _load_json(args.health_status), "infra": _load_json(args.infra_status)}
        prev_health = _load_json(args.previous_health_status)
        prev_infra = _load_json(args.previous_infra_status)
        previous = {"health": prev_health, "infra": prev_infra} if (prev_health or prev_infra) else None
        deploy_status = _load_json(args.deploy_status)
        sentry_status = _load_json(args.sentry_status)
        ext = _load_json(args.external_status)
        external_status = ext if isinstance(ext, list) else None

    report = evaluate(current, previous, deploy_status=deploy_status,
                      sentry_status=sentry_status, external_status=external_status)
    report["simulation"] = simulation

    Path(args.output).parent.mkdir(parents=True, exist_ok=True)
    Path(args.output).write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    if args.issue_body:
        Path(args.issue_body).write_text(
            render_issue_body(report, simulation=simulation, run_url=args.run_url), encoding="utf-8")
    title = alert_title(report, simulation=simulation) if report["should_notify"] else ""
    if args.issue_title_output:
        Path(args.issue_title_output).write_text(title + "\n", encoding="utf-8")

    outputs = {
        "overall": report["overall"],
        "has_critical": "true" if report["overall"] == LEVEL_CRITICAL else "false",
        "has_warning": "true" if report["overall"] in (LEVEL_WARNING, LEVEL_CRITICAL) else "false",
        "simulation": "true" if simulation else "false",
        "alert_title": title,
    }
    gh_output = args.github_output or os.environ.get("GITHUB_OUTPUT")
    if gh_output:
        with open(gh_output, "a", encoding="utf-8") as fh:
            for key, value in outputs.items():
                fh.write(f"{key}={value}\n")
    summary_path = args.github_step_summary or os.environ.get("GITHUB_STEP_SUMMARY")
    if summary_path:
        with open(summary_path, "a", encoding="utf-8") as fh:
            fh.write(render_summary(report, simulation=simulation))

    print(json.dumps(report, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
