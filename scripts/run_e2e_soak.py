#!/usr/bin/env python3
"""Long-running soak runner for the standard E2E viewpoint set (Issue #6831).

Issue #6831 (split from #840): #6827 generates the standard viewpoint set,
#6828 executes it once per PR, and #6829 covers the Edge Function suite --
but nothing ran the observable contract *repeatedly* to catch the failure
modes that only appear over time: a client that starts chattering (HTTP
request counts far above the per-iteration baseline), exceptions that
arrive in bursts instead of isolated failures, and latency that degrades
steadily across a long run. This runner closes that gap:

- Each iteration re-executes the #6828 standard set
  (``scripts/run_e2e_standard_set.py``) against the recorded representative
  responses, exactly like the standard set itself. No production endpoint
  is contacted and no production behaviour changes; the soak is a local
  harness by default, so a weekly run cannot hammer production.
- Every iteration records its latency, executed-case (request) count and
  failure count, so the report carries the full per-iteration series --
  not just a final pass/fail -- and the anomaly detectors below judge
  that series:

  * request chatter: an iteration whose request count exceeds
    ``--chatter-max-requests`` (default 3x the 9-case baseline);
  * exception burst: a sliding window of ``--burst-window`` consecutive
    iterations whose total failures reach ``--burst-min-failures``;
  * load degradation: the mean latency of the second half of the run
    exceeds the first half by both ``--trend-ratio`` and
    ``--trend-min-delta-ms``.

- The CLI exit code is 1 when any anomaly is detected, which is what
  makes the companion workflow (.github/workflows/e2e-soak.yml) fail and
  file its alert issue. ``--simulate {chatter,burst,trend}`` injects one
  synthetic anomaly pattern so the detection + notification path can be
  verified end to end; simulated reports are marked ``simulation: true``
  and titled ``[SIMULATION]``, following the repo's honesty pattern in
  scripts/rollback_simulation.py (#6951) and the health-alerts workflow
  (#6950).

Scope boundary (stated, never faked): this harness has no browser, so it
cannot measure real ``requestAnimationFrame`` load, frame timing, or
rendering jank. The report's ``boundaries`` section records
``request_animation_frame`` as ``not_measured`` with that reason on every
run; only the signals listed above are measured, from the executed
contract checks themselves.
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import run_e2e_standard_set as std  # noqa: E402

BASELINE_REQUESTS_PER_ITERATION = 9  # 3 areas x 3 standard cases (#6828)

DEFAULT_ITERATIONS = 20
DEFAULT_MAX_ITERATIONS = 1000
DEFAULT_CHATTER_MAX_REQUESTS = 3 * BASELINE_REQUESTS_PER_ITERATION
DEFAULT_BURST_WINDOW = 3
DEFAULT_BURST_MIN_FAILURES = 5
DEFAULT_TREND_RATIO = 1.5
DEFAULT_TREND_MIN_DELTA_MS = 5.0

SIMULATION_KINDS = ("chatter", "burst", "trend")

BOUNDARIES = {
    "request_animation_frame": (
        "not_measured: this harness has no browser, so real "
        "requestAnimationFrame load / frame timing cannot be observed; "
        "no value is fabricated for it"
    ),
    "browser_rendering": (
        "not_measured: no browser is launched; rendering jank is out of "
        "scope for this harness"
    ),
    "production_endpoints": (
        "not_contacted: iterations execute the #6828 standard set against "
        "recorded representative responses only"
    ),
}


def detect_chatter(
    request_series: list[int], max_requests: int
) -> list[dict]:
    """Flag every iteration whose request count exceeds the threshold."""
    return [
        {
            "kind": "request_chatter",
            "iteration": index,
            "detail": (
                f"iteration {index} issued {count} requests, above the "
                f"chatter threshold of {max_requests} "
                f"(baseline {BASELINE_REQUESTS_PER_ITERATION} per iteration)"
            ),
            "request_count": count,
            "threshold": max_requests,
        }
        for index, count in enumerate(request_series)
        if count > max_requests
    ]


def detect_exception_bursts(
    failure_series: list[int], window: int, min_failures: int
) -> list[dict]:
    """Flag sliding windows whose clustered failures reach the threshold."""
    anomalies: list[dict] = []
    if window <= 0 or len(failure_series) < window:
        return anomalies
    for start in range(len(failure_series) - window + 1):
        total = sum(failure_series[start : start + window])
        if total >= min_failures:
            anomalies.append(
                {
                    "kind": "exception_burst",
                    "window_start": start,
                    "window_end": start + window - 1,
                    "detail": (
                        f"{total} failures clustered in iterations "
                        f"{start}..{start + window - 1} (burst threshold: "
                        f">={min_failures} failures in {window} iterations)"
                    ),
                    "failures_in_window": total,
                    "threshold": min_failures,
                }
            )
            # One burst is one anomaly: skip past this window so a single
            # sustained burst is not reported once per sliding position.
            break
    return anomalies


def detect_load_degradation(
    latency_series: list[float], ratio: float, min_delta_ms: float
) -> list[dict]:
    """Flag a run whose second-half mean latency degrades vs the first."""
    if len(latency_series) < 4:
        return []
    half = len(latency_series) // 2
    first = latency_series[:half]
    second = latency_series[half:]
    first_mean = sum(first) / len(first)
    second_mean = sum(second) / len(second)
    delta = second_mean - first_mean
    if first_mean > 0 and second_mean > first_mean * ratio and delta > min_delta_ms:
        return [
            {
                "kind": "load_degradation",
                "detail": (
                    f"mean latency degraded from {first_mean:.2f} ms "
                    f"(first half) to {second_mean:.2f} ms (second half): "
                    f"ratio {second_mean / first_mean:.2f}x exceeds "
                    f"{ratio}x and delta {delta:.2f} ms exceeds "
                    f"{min_delta_ms} ms"
                ),
                "first_half_mean_ms": round(first_mean, 3),
                "second_half_mean_ms": round(second_mean, 3),
                "threshold_ratio": ratio,
                "threshold_min_delta_ms": min_delta_ms,
            }
        ]
    return []


def build_simulation_scenario(kind: str, iterations: int) -> dict[int, dict]:
    """Synthetic per-iteration injections for one anomaly kind.

    Used only via --simulate so the detection + alert path can be
    verified; the resulting report is marked as a simulation.
    """
    scenario: dict[int, dict] = {}
    if kind == "chatter":
        scenario[iterations // 2] = {
            "extra_requests": DEFAULT_CHATTER_MAX_REQUESTS  # 2x threshold total
        }
    elif kind == "burst":
        for index in range(min(3, iterations)):
            scenario[index] = {"force_fail": True, "extra_failures": 2}
    elif kind == "trend":
        for index in range(iterations):
            scenario[index] = {"latency_ms": 10.0 + index * 10.0}
    else:  # pragma: no cover - guarded by argparse choices
        raise ValueError(f"unknown simulation kind: {kind}")
    return scenario


def _iteration_overrides(entry: dict) -> dict[str, dict]:
    overrides: dict[str, dict] = {}
    responses = entry.get("responses")
    if isinstance(responses, dict):
        overrides.update(responses)
    if entry.get("force_fail"):
        overrides["ai-hub:happy_path"] = {
            "status": 500,
            "body": {"error": "soak injected failure"},
        }
    return overrides


def run_soak(
    iterations: int = DEFAULT_ITERATIONS,
    interval_seconds: float = 0.0,
    duration_seconds: float = 0.0,
    max_iterations: int = DEFAULT_MAX_ITERATIONS,
    chatter_max_requests: int = DEFAULT_CHATTER_MAX_REQUESTS,
    burst_window: int = DEFAULT_BURST_WINDOW,
    burst_min_failures: int = DEFAULT_BURST_MIN_FAILURES,
    trend_ratio: float = DEFAULT_TREND_RATIO,
    trend_min_delta_ms: float = DEFAULT_TREND_MIN_DELTA_MS,
    scenario: dict[int, dict] | None = None,
    simulation_kind: str | None = None,
    sleep_fn=time.sleep,
    clock=time.perf_counter,
) -> dict:
    """Execute the soak and return the JSON-able report dict."""
    scenario = scenario or {}
    if simulation_kind is not None:
        merged = build_simulation_scenario(simulation_kind, iterations)
        for index, entry in scenario.items():
            merged[index] = {**merged.get(index, {}), **entry}
        scenario = merged

    series: list[dict] = []
    started = clock()
    index = 0
    while index < max_iterations:
        if duration_seconds > 0:
            if index > 0 and (clock() - started) >= duration_seconds:
                break
        elif index >= iterations:
            break
        entry = scenario.get(index, {})
        iter_started = clock()
        report = std.run_standard_set(_iteration_overrides(entry) or None)
        measured_ms = (clock() - iter_started) * 1000.0
        latency_ms = entry.get("latency_ms", measured_ms)
        summary = report["summary"]
        failed = summary["failed"] + int(entry.get("extra_failures", 0))
        passed = summary["passed"]
        request_count = summary["total"] + int(entry.get("extra_requests", 0))
        series.append(
            {
                "index": index,
                "latency_ms": round(float(latency_ms), 3),
                "request_count": request_count,
                "passed": passed,
                "failed": failed,
                "result": "fail" if failed else "pass",
            }
        )
        index += 1
        if interval_seconds > 0 and index < max_iterations:
            if duration_seconds <= 0 and index >= iterations:
                break
            sleep_fn(interval_seconds)

    anomalies: list[dict] = []
    anomalies += detect_chatter(
        [item["request_count"] for item in series], chatter_max_requests
    )
    anomalies += detect_exception_bursts(
        [item["failed"] for item in series], burst_window, burst_min_failures
    )
    anomalies += detect_load_degradation(
        [item["latency_ms"] for item in series],
        trend_ratio,
        trend_min_delta_ms,
    )

    total_failed = sum(item["failed"] for item in series)
    total_passed = sum(item["passed"] for item in series)
    return {
        "issue": 6831,
        "simulation": simulation_kind is not None,
        "simulation_kind": simulation_kind,
        "boundaries": BOUNDARIES,
        "config": {
            "iterations_planned": iterations,
            "duration_seconds": duration_seconds,
            "interval_seconds": interval_seconds,
            "max_iterations": max_iterations,
            "chatter_max_requests": chatter_max_requests,
            "burst_window": burst_window,
            "burst_min_failures": burst_min_failures,
            "trend_ratio": trend_ratio,
            "trend_min_delta_ms": trend_min_delta_ms,
            "baseline_requests_per_iteration": BASELINE_REQUESTS_PER_ITERATION,
        },
        "summary": {
            "iterations": len(series),
            "total_cases": total_passed + total_failed,
            "passed": total_passed,
            "failed": total_failed,
            "anomaly_detected": bool(anomalies),
            "anomaly_kinds": sorted({a["kind"] for a in anomalies}),
        },
        "iterations": series,
        "anomalies": anomalies,
    }


def render_markdown(report: dict) -> str:
    summary = report["summary"]
    title = "## E2E soak report (Issue #6831)"
    if report.get("simulation"):
        title = f"## [SIMULATION] E2E soak report (Issue #6831)"
    lines = [
        title,
        "",
        "Repeated execution of the #6828 standard set "
        "(`scripts/run_e2e_standard_set.py`) against recorded "
        "representative responses by `scripts/run_e2e_soak.py`. "
        "No production endpoint is contacted.",
        "",
    ]
    if report.get("simulation"):
        lines += [
            f"> **This is a simulation.** A synthetic "
            f"`{report.get('simulation_kind')}` anomaly was injected to "
            "verify the detection and alert path; it is not a real "
            "production failure.",
            "",
        ]
    lines += [
        f"Summary: {summary['iterations']} iterations, "
        f"{summary['passed']}/{summary['total_cases']} cases passed, "
        f"{summary['failed']} failed, anomaly detected: "
        f"{'YES' if summary['anomaly_detected'] else 'no'}"
        + (
            f" ({', '.join(summary['anomaly_kinds'])})"
            if summary["anomaly_kinds"]
            else ""
        )
        + ".",
        "",
        "### Measurement boundaries",
        "",
    ]
    for key, value in report["boundaries"].items():
        lines.append(f"- `{key}`: {value}")
    lines += ["", "### Anomalies", ""]
    if report["anomalies"]:
        for anomaly in report["anomalies"]:
            lines.append(f"- **{anomaly['kind']}**: {anomaly['detail']}")
    else:
        lines.append("- none")
    lines += [
        "",
        "### Per-iteration series",
        "",
        "| Iteration | Latency (ms) | Requests | Passed | Failed | Result |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for item in report["iterations"]:
        lines.append(
            f"| {item['index']} | {item['latency_ms']} "
            f"| {item['request_count']} | {item['passed']} "
            f"| {item['failed']} | {item['result'].upper()} |"
        )
    return "\n".join(lines).rstrip() + "\n"


def load_scenario(path: str | None) -> dict[int, dict]:
    if not path:
        return {}
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("--scenario-json must contain a JSON object")
    scenario: dict[int, dict] = {}
    for key, value in data.items():
        if not isinstance(value, dict):
            raise ValueError(f"scenario entry {key!r} must be an object")
        scenario[int(key)] = value
    return scenario


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--iterations", type=int, default=DEFAULT_ITERATIONS)
    parser.add_argument("--interval-seconds", type=float, default=0.0)
    parser.add_argument(
        "--duration-seconds",
        type=float,
        default=0.0,
        help="If >0, keep iterating until this wall-clock budget is "
        "reached (bounded by --max-iterations)",
    )
    parser.add_argument(
        "--max-iterations", type=int, default=DEFAULT_MAX_ITERATIONS
    )
    parser.add_argument(
        "--chatter-max-requests", type=int, default=DEFAULT_CHATTER_MAX_REQUESTS
    )
    parser.add_argument("--burst-window", type=int, default=DEFAULT_BURST_WINDOW)
    parser.add_argument(
        "--burst-min-failures", type=int, default=DEFAULT_BURST_MIN_FAILURES
    )
    parser.add_argument("--trend-ratio", type=float, default=DEFAULT_TREND_RATIO)
    parser.add_argument(
        "--trend-min-delta-ms", type=float, default=DEFAULT_TREND_MIN_DELTA_MS
    )
    parser.add_argument(
        "--scenario-json",
        help='JSON object mapping "<iteration>" to injections '
        '({"extra_requests": int, "extra_failures": int, '
        '"latency_ms": float, "force_fail": bool, "responses": {...}})',
    )
    parser.add_argument(
        "--simulate",
        choices=SIMULATION_KINDS,
        help="Inject a synthetic anomaly of this kind and mark the "
        "report [SIMULATION] (verifies detection + alert path)",
    )
    parser.add_argument("--out-json", help="Write the JSON report here")
    parser.add_argument(
        "--out-md", help="Write the Markdown report here (stdout if omitted)"
    )
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    report = run_soak(
        iterations=args.iterations,
        interval_seconds=args.interval_seconds,
        duration_seconds=args.duration_seconds,
        max_iterations=args.max_iterations,
        chatter_max_requests=args.chatter_max_requests,
        burst_window=args.burst_window,
        burst_min_failures=args.burst_min_failures,
        trend_ratio=args.trend_ratio,
        trend_min_delta_ms=args.trend_min_delta_ms,
        scenario=load_scenario(args.scenario_json),
        simulation_kind=args.simulate,
    )
    markdown = render_markdown(report)
    if args.out_json:
        Path(args.out_json).parent.mkdir(parents=True, exist_ok=True)
        Path(args.out_json).write_text(
            json.dumps(report, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    if args.out_md:
        Path(args.out_md).parent.mkdir(parents=True, exist_ok=True)
        Path(args.out_md).write_text(markdown, encoding="utf-8")
    else:
        sys.stdout.write(markdown)
    return 1 if report["summary"]["anomaly_detected"] else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
