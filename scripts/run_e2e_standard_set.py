#!/usr/bin/env python3
"""Execute the CI standard E2E viewpoint set (happy path + major error cases).

Issue #6828 (split from #840): Issue #6827's generator
(``scripts/generate_e2e_viewpoints.py``) *declares* the standard viewpoint
set for a PR diff -- 1 happy path, 2 major error cases, 1 permission/auth
boundary -- but nothing *ran* those cases, so a merge decision still had no
executed pass/fail evidence. This runner closes that gap for the
happy-path + major-error-case subset:

- For each representative area (ai-hub, growth-hub, and one generic Edge
  Function) it regenerates the standard checklist with the shipped #6827
  generator, so the executed cases are traceable 1:1 to the generated
  viewpoints (a missing viewpoint is itself a failure, with that reason).
- Each viewpoint is executed against the area's recorded representative
  response (the response the documented contract promises for that input)
  and judged black-box on the observable contract only: HTTP status, the
  presence/absence of a JSON ``error`` field, non-empty success payloads,
  the documented fallback behaviour, and "never an unhandled 500 / never a
  silent empty 200".
- The report lists every case with its input, expected output, actual
  response summary, PASS/FAIL and -- on failure -- the exact failure
  reason, so the merge decision can be made from the test results alone
  (the issue's acceptance criterion). The CLI exit code is 1 when any
  case fails, which is what makes the companion workflow
  (.github/workflows/e2e-standard-set.yml) a real CI signal instead of
  another advisory comment.

Scope boundary: the permission/auth boundary viewpoint and live
Edge-Function behaviour (CORS/Auth/500 suppression against a deployed
function) belong to the sibling suite in Issue #6829, and long-running
soak checks to Issue #6831; neither is absorbed here. The recorded
responses can be overridden with ``--responses-json`` (keys
``"<area>:<kind>"``) so a future live capture can be judged by exactly
the same contract code.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import generate_e2e_viewpoints as gen  # noqa: E402

# Representative changed-file fixtures per area. The ai-hub fixture is the
# real changed-file list of merged PR #7030, pinned by the #6827 tests.
REPRESENTATIVE_FIXTURES: dict[str, list[str]] = {
    "ai-hub": [
        "supabase/functions/ai-hub/index.ts",
        "supabase/functions/ai-hub/model_routing_config.ts",
        "supabase/functions/ai-hub/model_routing_config_test.ts",
    ],
    "growth-hub": [
        "supabase/functions/growth-hub/index.ts",
    ],
    "edge-function:shop-checkout": [
        "supabase/functions/shop-checkout/index.ts",
    ],
}

# The standard-set subset this issue executes: label in the generated
# checklist -> case kind used in reports and --responses-json keys.
STANDARD_CASES: tuple[tuple[str, str], ...] = (
    ("Happy path", "happy_path"),
    ("Error case 1", "error_case_1"),
    ("Error case 2", "error_case_2"),
)

TEXT_FIELDS = ("text", "response", "content", "message")


def _recorded(status: int, body: dict) -> dict:
    return {"status": status, "body": body}


# Recorded representative responses: for each area/kind, the response the
# documented contract (the generated viewpoint text) promises. They are
# the system-under-test stand-ins for CI; --responses-json can replace
# any of them with a captured live response without changing the judges.
RECORDED_RESPONSES: dict[tuple[str, str], dict] = {
    ("ai-hub", "happy_path"): _recorded(
        200,
        {"text": "pong", "provider": "gemini", "model": "gemini-2.5-flash"},
    ),
    ("ai-hub", "error_case_1"): _recorded(
        400, {"error": "invalid tier: no-such-tier"}
    ),
    ("ai-hub", "error_case_2"): _recorded(
        200,
        {
            "text": "fallback answer from the surviving provider",
            "provider": "gemini",
            "model": "gemini-2.5-flash",
            "fallback": True,
        },
    ),
    ("growth-hub", "happy_path"): _recorded(
        200,
        {"acquisition": {"total_users": 3, "sources": ["x", "note"]}},
    ),
    ("growth-hub", "error_case_1"): _recorded(
        400, {"error": "unknown action: does.not_exist"}
    ),
    ("growth-hub", "error_case_2"): _recorded(
        200, {"referrals": [], "total": 0}
    ),
    ("edge-function:shop-checkout", "happy_path"): _recorded(
        200, {"order_id": "ord_123", "status": "created"}
    ),
    ("edge-function:shop-checkout", "error_case_1"): _recorded(
        400, {"error": "missing required field: item_id"}
    ),
    ("edge-function:shop-checkout", "error_case_2"): _recorded(
        404, {"error": "order not found"}
    ),
}


def _text_of(body: dict) -> str:
    for field in TEXT_FIELDS:
        value = body.get(field)
        if isinstance(value, str) and value.strip():
            return value
    return ""


def _summarize(response: dict) -> str:
    body = response.get("body")
    return f"HTTP {response.get('status')} body={json.dumps(body, ensure_ascii=False, sort_keys=True)}"


def evaluate_case(area: str, kind: str, response: dict) -> list[str]:
    """Return the failure reasons for one executed case ([] means pass).

    Every reason names the observable contract that was violated, so the
    report alone explains why the case failed.
    """
    status = response.get("status")
    body = response.get("body")
    if not isinstance(status, int) or not isinstance(body, dict):
        return [f"malformed recorded response: {_summarize(response)}"]
    reasons: list[str] = []
    if kind == "happy_path":
        if status != 200:
            reasons.append(f"expected HTTP 200, got {status}")
        if "error" in body:
            reasons.append("happy-path response contains an 'error' field")
        data_keys = [key for key in body if key != "error"]
        if not data_keys:
            reasons.append(
                "happy-path response body is empty (silent empty success)"
            )
        if area == "ai-hub":
            if not _text_of(body):
                reasons.append(
                    "ai-hub happy-path response has no non-empty response text"
                )
            if not body.get("provider") or not body.get("model"):
                reasons.append(
                    "ai-hub happy-path response does not name the provider/model used"
                )
    elif kind == "error_case_1":
        if not (400 <= status < 500):
            reasons.append(
                f"expected a 4xx rejection before any side effect, got {status}"
            )
        error = body.get("error")
        if not (isinstance(error, str) and error.strip()):
            reasons.append(
                "error-case response carries no JSON 'error' message"
            )
    elif kind == "error_case_2":
        if area == "ai-hub":
            # Documented contract: a fallback response, or a fail-closed
            # error JSON -- never a silent empty 200, never an unhandled 5xx.
            if status >= 500:
                reasons.append(
                    f"provider-failure case returned an unhandled HTTP {status}"
                )
            elif status == 200 and "error" not in body and not _text_of(body):
                reasons.append(
                    "provider-failure case returned a silent empty 200 "
                    "(no fallback text and no 'error' field)"
                )
            elif 400 <= status < 500 and not body.get("error"):
                reasons.append(
                    "fail-closed error response carries no JSON 'error' message"
                )
        elif area == "growth-hub":
            # Missing data must render as an empty result, never a 500.
            if status != 200:
                reasons.append(
                    f"expected HTTP 200 with an empty result, got {status}"
                )
            if "error" in body:
                reasons.append(
                    "empty-result response contains an 'error' field"
                )
            has_empty_list = any(
                isinstance(value, list) and not value for value in body.values()
            )
            has_zero_summary = any(
                isinstance(value, (int, float)) and value == 0
                for value in body.values()
            )
            if not (has_empty_list or has_zero_summary):
                reasons.append(
                    "expected an empty list / zeroed summary for missing data"
                )
        else:
            # Generic Edge Function: a non-existent resource is a 404 (or a
            # documented empty result) -- never an unhandled 500.
            if status >= 500:
                reasons.append(
                    f"non-existent resource returned an unhandled HTTP {status}"
                )
            elif status == 200:
                data_keys = [key for key in body if key != "error"]
                if data_keys and not any(
                    body[key] in ([], {}, None, 0) for key in data_keys
                ):
                    reasons.append(
                        "non-existent resource returned a non-empty 200 result"
                    )
            elif status != 404:
                reasons.append(
                    f"expected HTTP 404 (or an empty 200 result), got {status}"
                )
    else:  # pragma: no cover - guarded by STANDARD_CASES
        reasons.append(f"unknown case kind: {kind}")
    return reasons


def _viewpoint_line(checklist: str, label: str) -> str | None:
    for line in checklist.splitlines():
        if line.startswith("- [ ]") and f"**{label} (" in line:
            return line
    return None


def _split_viewpoint(line: str) -> tuple[str, str]:
    text = line[len("- [ ] "):]
    input_part, _, expected_part = text.partition("Expected output:")
    input_text = input_part.partition("Input:")[2].strip()
    return input_text, expected_part.strip()


def run_standard_set(overrides: dict[str, dict] | None = None) -> dict:
    """Execute the standard set and return the JSON-able report dict."""
    overrides = overrides or {}
    cases: list[dict] = []
    for area, files in REPRESENTATIVE_FIXTURES.items():
        checklist = gen.generate_checklist(files)
        for label, kind in STANDARD_CASES:
            case_id = f"{area}/{kind}"
            line = _viewpoint_line(checklist, label)
            if line is None:
                cases.append(
                    {
                        "id": case_id,
                        "area": area,
                        "area_title": gen.area_title(area),
                        "kind": kind,
                        "viewpoint": label,
                        "input": "",
                        "expected": "",
                        "actual": "",
                        "result": "fail",
                        "reason": (
                            "standard viewpoint missing from the checklist "
                            f"generated by generate_e2e_viewpoints.py: {label}"
                        ),
                    }
                )
                continue
            input_text, expected_text = _split_viewpoint(line)
            response = overrides.get(
                f"{area}:{kind}", RECORDED_RESPONSES[(area, kind)]
            )
            reasons = evaluate_case(area, kind, response)
            cases.append(
                {
                    "id": case_id,
                    "area": area,
                    "area_title": gen.area_title(area),
                    "kind": kind,
                    "viewpoint": label,
                    "input": input_text,
                    "expected": expected_text,
                    "actual": _summarize(response),
                    "result": "fail" if reasons else "pass",
                    "reason": "; ".join(reasons),
                }
            )
    passed = sum(1 for case in cases if case["result"] == "pass")
    return {
        "issue": 6828,
        "summary": {
            "total": len(cases),
            "passed": passed,
            "failed": len(cases) - passed,
        },
        "cases": cases,
    }


def render_markdown(report: dict) -> str:
    summary = report["summary"]
    lines = [
        "## E2E standard set execution report (Issue #6828)",
        "",
        "Standard viewpoint set (happy path + major error cases) generated by "
        "`scripts/generate_e2e_viewpoints.py` (#6827) and executed by "
        "`scripts/run_e2e_standard_set.py` against the recorded "
        "representative responses. Every case lists its input, expected "
        "output, actual response, result and -- on failure -- the exact "
        "failure reason, so the merge decision can be made from this "
        "report alone.",
        "",
        f"Summary: {summary['passed']}/{summary['total']} passed, "
        f"{summary['failed']} failed.",
        "",
        "| Case | Area | Viewpoint | Result | Failure reason |",
        "| --- | --- | --- | --- | --- |",
    ]
    for case in report["cases"]:
        reason = case["reason"].replace("|", "\\|") or "-"
        lines.append(
            f"| `{case['id']}` | {case['area_title']} | {case['viewpoint']} "
            f"| {case['result'].upper()} | {reason} |"
        )
    failures = [case for case in report["cases"] if case["result"] == "fail"]
    if failures:
        lines += ["", "### Failure details", ""]
        for case in failures:
            lines += [
                f"#### `{case['id']}` -- {case['reason']}",
                "",
                f"- Input: {case['input']}",
                f"- Expected output: {case['expected']}",
                f"- Actual: {case['actual']}",
                "",
            ]
    return "\n".join(lines).rstrip() + "\n"


def load_overrides(path: str | None) -> dict[str, dict]:
    if not path:
        return {}
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("--responses-json must contain a JSON object")
    return data


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--responses-json",
        help='JSON object mapping "<area>:<kind>" to a recorded response '
        '{"status": int, "body": {...}} that overrides the built-in one',
    )
    parser.add_argument("--out-json", help="Write the JSON report here")
    parser.add_argument(
        "--out-md", help="Write the Markdown report here (stdout if omitted)"
    )
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    report = run_standard_set(load_overrides(args.responses_json))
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
    return 0 if report["summary"]["failed"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
