#!/usr/bin/env python3
"""Aggregate production observability signals without ingesting payloads."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path
from typing import Any

RESOURCE_PATTERN = re.compile(
    r"(?:cpu|load|memory|disk|io|wal|connection|numbackends|query)", re.I
)
METRIC_LINE = re.compile(
    r"^([a-zA-Z_:][a-zA-Z0-9_:]*)(?:\{[^}]*\})?\s+"
    r"([-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][-+]?\d+)?)$"
)
FORCED_LABEL_PATTERN = re.compile(r"^[a-zA-Z0-9_.-]{1,64}$")
SENTRY_STATUSES = {"configured", "unconfigured"}


def _number(value: Any, default: float = 0.0) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def load_ai_hub(path: Path) -> list[dict[str, Any]]:
    data = json.loads(path.read_text(encoding="utf-8"))
    providers = data.get("providers", []) if isinstance(data, dict) else []
    return [row for row in providers if isinstance(row, dict)]


def load_sentry_count(path: Path) -> int:
    data = json.loads(path.read_text(encoding="utf-8"))
    if isinstance(data, list):
        return sum(int(_number(row[1])) for row in data if isinstance(row, list) and len(row) > 1)
    if not isinstance(data, dict):
        return 0
    groups = data.get("groups")
    if isinstance(groups, list):
        return sum(
            int(_number(group.get("totals", {}).get("sum(quantity)")))
            for group in groups
            if isinstance(group, dict)
        )
    return int(_number(data.get("total", 0)))


def load_resource_metrics(path: Path) -> dict[str, float]:
    totals: dict[str, float] = {}
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        match = METRIC_LINE.match(line)
        if match and RESOURCE_PATTERN.search(match[1]):
            totals[match[1]] = totals.get(match[1], 0.0) + float(match[2])
    return dict(sorted(totals.items()))


def load_landing_trial_failures(path: Path | None) -> int:
    if path is None or not path.exists():
        return 0
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return 0
    if not isinstance(data, dict):
        return 0
    rows = data.get("result")
    if isinstance(rows, list):
        return len(rows)
    return int(_number(data.get("count", 0)))


def build_report(
    providers: list[dict[str, Any]],
    resources: dict[str, float],
    sentry_errors: int,
    *,
    p95_alert_ms: float,
    error_rate_alert: float,
    sentry_error_alert: int,
    error_rate_min_requests: int = 10,
    p95_min_requests: int = 10,
    resource_alerts: dict[str, float],
    sentry_status: str = "configured",
    forced_alert_label: str | None = None,
    landing_trial_failures: int = 0,
    landing_trial_failure_alert: int = 1,
    landing_trial_status: str = "unconfigured",
) -> dict[str, Any]:
    if sentry_status not in SENTRY_STATUSES:
        raise ValueError(f"invalid Sentry status: {sentry_status}")
    if forced_alert_label and not FORCED_LABEL_PATTERN.fullmatch(forced_alert_label):
        raise ValueError("invalid forced alert label")

    alerts: list[dict[str, Any]] = []
    summarized_providers = []
    for row in providers:
        total = int(_number(row.get("total_requests")))
        errors = int(_number(row.get("error_count")))
        error_rate = errors / total if total else 0.0
        p95 = _number(row.get("p95_latency_ms"))
        provider = str(row.get("provider") or "unknown")
        summary = {
            "provider": provider,
            "requests": total,
            "errors": errors,
            "error_rate": round(error_rate, 4),
            "p95_latency_ms": round(p95, 2),
        }
        summarized_providers.append(summary)
        if total >= p95_min_requests and p95 >= p95_alert_ms:
            alerts.append({"source": "ai_hub", "reason": "p95_latency", "label": provider})
        if total >= error_rate_min_requests and error_rate >= error_rate_alert:
            alerts.append({"source": "ai_hub", "reason": "error_rate", "label": provider})

    if sentry_status == "configured" and sentry_errors >= sentry_error_alert:
        alerts.append({"source": "sentry", "reason": "error_volume", "label": "project"})
    if (
        landing_trial_status == "configured"
        and landing_trial_failures >= landing_trial_failure_alert
    ):
        alerts.append(
            {
                "source": "landing_trial",
                "reason": "provider_failed",
                "label": "growth-hub",
            }
        )
    for name, maximum in resource_alerts.items():
        if resources.get(name, 0.0) >= maximum:
            alerts.append({"source": "supabase_metrics", "reason": "resource", "label": name})
    if forced_alert_label:
        alerts.append(
            {
                "source": "manual_validation",
                "reason": "forced_breach",
                "label": forced_alert_label,
            }
        )

    fingerprint = "|".join(
        sorted(f"{item['source']}:{item['reason']}:{item['label']}" for item in alerts)
    )
    return {
        "schema_version": 1,
        "sources": {
            "ai_hub": "provider_health_view (24h aggregate)",
            "supabase": "Management API Prometheus metrics endpoint",
            "sentry": "project received-error stats (24h aggregate)",
            "landing_trial": "Supabase function_logs (1h landing.trial provider failed count)",
        },
        "source_status": {
            "ai_hub": "configured",
            "supabase": "configured",
            "sentry": sentry_status,
            "landing_trial": landing_trial_status,
        },
        "providers": summarized_providers,
        "resources": resources,
        "sentry_errors_24h": sentry_errors,
        "landing_trial": {
            "failures": landing_trial_failures,
        },
        "thresholds": {
            "p95_alert_ms": p95_alert_ms,
            "error_rate_alert": error_rate_alert,
            "error_rate_min_requests": error_rate_min_requests,
            "p95_min_requests": p95_min_requests,
            "sentry_error_alert": sentry_error_alert,
            "landing_trial_failure_alert": landing_trial_failure_alert,
            "resource_alerts": resource_alerts,
        },
        "alerts": alerts,
        "breach": bool(alerts),
        "forced_alert": bool(forced_alert_label),
        "dedupe_key": hashlib.sha256(fingerprint.encode()).hexdigest()[:16] if alerts else "none",
        "privacy": "aggregate identifiers and counters only; no prompts, responses, request bodies, or secrets",
    }


def render_markdown(report: dict[str, Any]) -> str:
    landing_trial_failures = int(
        _number((report.get("landing_trial") or {}).get("failures", 0))
    )
    lines = [
        "# Production Observability Monitor",
        "",
        f"- Threshold breach: **{str(report['breach']).lower()}**",
        f"- Sentry errors (24h): **{report['sentry_errors_24h']}**",
        f"- Landing trial failures (1h): **{landing_trial_failures}**",
        f"- Dedupe key: `{report['dedupe_key']}`",
        "",
        "## Source status",
        "",
    ]
    lines.extend(
        f"- `{name}`: **{status}**"
        for name, status in report["source_status"].items()
    )
    lines.extend([
        "",
        "## AI Hub latency and errors",
        "",
        "| Provider | Requests | Errors | Error rate | P95 latency |",
        "| --- | ---: | ---: | ---: | ---: |",
    ])
    for row in report["providers"]:
        lines.append(
            f"| {row['provider']} | {row['requests']} | {row['errors']} | "
            f"{row['error_rate']:.1%} | {row['p95_latency_ms']:.0f}ms |"
        )
    lines.extend(["", "## Supabase resource signals", ""])
    for name, value in report["resources"].items():
        lines.append(f"- `{name}`: `{value:g}`")
    lines.extend(["", "## Alerts", ""])
    lines.extend(
        f"- `{a['source']}/{a['reason']}`: {a['label']}" for a in report["alerts"]
    )
    if not report["alerts"]:
        lines.append("- None")
    lines.extend(["", f"> Privacy: {report['privacy']}", ""])
    return "\n".join(lines)


def parse_resource_alerts(values: list[str]) -> dict[str, float]:
    result = {}
    for value in values:
        name, separator, maximum = value.partition("=")
        if not separator or not name:
            raise ValueError(f"invalid resource alert: {value}")
        result[name] = float(maximum)
    return result


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ai-hub-json", type=Path, required=True)
    parser.add_argument("--supabase-metrics", type=Path, required=True)
    parser.add_argument("--sentry-json", type=Path, required=True)
    parser.add_argument("--output-json", type=Path, required=True)
    parser.add_argument("--output-md", type=Path, required=True)
    # LLM generation p95 routinely sits at 4-7s for the google provider
    # (see #6401 history: 0% errors, p95 4.4-6.8s in the week before
    # 2026-12-24), so a 5s default breached almost every hourly run and
    # masked real alerts. 10s still catches the 10-13s regime seen in
    # late Nov / early Dec 2026. Override via OBSERVABILITY_P95_ALERT_MS.
    parser.add_argument("--p95-alert-ms", type=float, default=10000)
    parser.add_argument("--p95-min-requests", type=int, default=10)
    parser.add_argument("--error-rate-alert", type=float, default=0.2)
    parser.add_argument("--error-rate-min-requests", type=int, default=10)
    parser.add_argument("--sentry-error-alert", type=int, default=20)
    parser.add_argument("--resource-alert", action="append", default=[])
    parser.add_argument(
        "--sentry-status",
        choices=sorted(SENTRY_STATUSES),
        default="configured",
    )
    parser.add_argument("--landing-trial-logs-json", type=Path)
    parser.add_argument("--landing-trial-failure-alert", type=int, default=1)
    parser.add_argument("--landing-trial-status", default="unconfigured")
    parser.add_argument("--force-alert-label")
    args = parser.parse_args(argv)
    report = build_report(
        load_ai_hub(args.ai_hub_json),
        load_resource_metrics(args.supabase_metrics),
        load_sentry_count(args.sentry_json),
        p95_alert_ms=args.p95_alert_ms,
        error_rate_alert=args.error_rate_alert,
        error_rate_min_requests=args.error_rate_min_requests,
        p95_min_requests=args.p95_min_requests,
        sentry_error_alert=args.sentry_error_alert,
        resource_alerts=parse_resource_alerts(args.resource_alert),
        sentry_status=args.sentry_status,
        forced_alert_label=args.force_alert_label,
        landing_trial_failures=load_landing_trial_failures(
            args.landing_trial_logs_json
        ),
        landing_trial_failure_alert=args.landing_trial_failure_alert,
        landing_trial_status=args.landing_trial_status,
    )
    args.output_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    args.output_md.write_text(render_markdown(report), encoding="utf-8", newline="\n")
    print(f"breach={str(report['breach']).lower()}")
    print(f"dedupe_key={report['dedupe_key']}")
    print(f"forced_alert={str(report['forced_alert']).lower()}")
    return 0



def select_alert_issue(issues, forced=False):
    """Match the oldest canonical alert, never a fuzzy dashboard match.

    Fingerprints describe changing symptoms; the title is the canonical incident
    identity used by repository duplicate consolidation. Validation is isolated.
    """
    import re

    title = ("[Validation][Observability] Dedupe alert live proof" if forced else
             "[Alert][Observability] Production telemetry threshold breach")
    candidates = []
    for issue in issues:
        body = issue.get("body") or ""
        if (issue.get("state", "").lower() != "open"
                or "pull_request" in issue
                or issue.get("title") != title
                or "[observability-dashboard:" in body
                or not re.search(r"^\[observability-dedupe:[0-9a-f]{16}\]$",
                                 body, re.MULTILINE)):
            continue
        candidates.append(issue["number"])
    return min(candidates) if candidates else None

if __name__ == "__main__":
    raise SystemExit(main())
