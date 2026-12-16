#!/usr/bin/env python3
"""Generate a standard E2E viewpoint checklist from a PR's changed files.

Issue #6827 (split from #840): the minimal-e2e-gate only *checks* that a PR
declares an E2E plan; it never tells the author which viewpoints to cover.
This generator closes that gap for AI-implemented PRs. Given the PR diff's
changed-file list it detects the touched target areas (growth-hub / ai-hub
Edge Functions, other Edge Functions, and Flutter app code under lib/) and
renders the standard viewpoint set for each area:

- 1 happy path
- 2 major error cases
- 1 permission / authentication boundary case

Every viewpoint is phrased as a concrete input -> expected output pair so a
reviewer can verify it black-box, without reading the implementation.

The output is a Markdown comment body carrying a stable HTML marker
(``<!-- e2e-viewpoint-checklist -->``) so the companion workflow
(.github/workflows/e2e-viewpoint-checklist.yml) can create the comment once
and update it in place on every synchronize. The workflow is comment-only:
this script never fails a PR (exit code is always 0 for a readable input).
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

MARKER = "<!-- e2e-viewpoint-checklist -->"

EDGE_FUNCTION_PREFIX = "supabase/functions/"
FLUTTER_PREFIX = "lib/"

# Areas whose viewpoints are tailored. Any other Edge Function falls back to
# the generic edge-function template; any other lib/ file falls back to the
# generic Flutter template.
TAILORED_EDGE_AREAS = ("growth-hub", "ai-hub")


def normalize_path(path: str) -> str:
    path = path.replace("\ufeff", "").replace("\\", "/")
    return path[2:] if path.startswith("./") else path


def read_changed_files(path: str | None) -> list[str]:
    if not path:
        return []
    source = Path(path)
    if not source.exists():
        return []
    return [
        normalize_path(line.strip())
        for line in source.read_text(encoding="utf-8").splitlines()
        if line.strip()
    ]


def classify_file(path: str) -> str | None:
    """Return the viewpoint area key for a changed file, or None."""
    path = normalize_path(path)
    if path.startswith(EDGE_FUNCTION_PREFIX):
        rest = path[len(EDGE_FUNCTION_PREFIX):]
        function_name = rest.split("/", 1)[0]
        if not function_name or function_name.startswith("_"):
            return None
        if function_name in TAILORED_EDGE_AREAS:
            return function_name
        return f"edge-function:{function_name}"
    if path.startswith(FLUTTER_PREFIX):
        return "flutter"
    return None


def group_changed_files(changed_files: list[str]) -> dict[str, list[str]]:
    """Group target-area files by area key, preserving first-seen order."""
    groups: dict[str, list[str]] = {}
    for raw in changed_files:
        path = normalize_path(raw)
        area = classify_file(path)
        if area is None:
            continue
        groups.setdefault(area, []).append(path)
    return groups


def _file_list(files: list[str]) -> str:
    return ", ".join(f"`{name}`" for name in files)


def _checklist(items: list[str]) -> list[str]:
    return [f"- [ ] {item}" for item in items]


def growth_hub_viewpoints(files: list[str]) -> list[str]:
    subject = _file_list(files)
    return _checklist([
        "**Happy path (growth-hub):** Input: an authenticated request "
        "`POST /functions/v1/growth-hub` with header "
        "`Authorization: Bearer <valid user JWT>` and body "
        '`{"action": "acquisition.get"}` (or the action served by the '
        f"changed module: {subject}). "
        "Expected output: HTTP 200 with a JSON body that contains the "
        "requested acquisition/funnel fields and no `error` field; the "
        "returned numbers equal a hand-checked fixture computed from the "
        "same seed data.",
        "**Error case 1 (growth-hub):** Input: the same request but with a "
        "malformed body — `{\"action\": \"acquisition.get\"}` sent as "
        "invalid JSON, and separately an unknown action "
        '`{"action": "does.not_exist"}`. '
        "Expected output: HTTP 400 (or the function's documented 4xx) with "
        "a JSON `error` message; no rows are written and no partial "
        "metrics are recorded.",
        "**Error case 2 (growth-hub):** Input: a well-formed request whose "
        "payload references data that does not exist (e.g. "
        '`{"action": "referral.list"}` for a user with no referrals, or an '
        "unknown campaign/source id). Expected output: HTTP 200 with an "
        "empty list / zeroed summary (not a 500), so the dashboard renders "
        "its empty state.",
        "**Permission/auth boundary (growth-hub):** Input: the happy-path "
        "request repeated (a) with no `Authorization` header and (b) with "
        "user A's JWT while requesting user B's data. Expected output: "
        "(a) HTTP 401, (b) HTTP 403 or only user A's own rows — user B's "
        "rows never appear in the response.",
    ])


def ai_hub_viewpoints(files: list[str]) -> list[str]:
    subject = _file_list(files)
    return _checklist([
        "**Happy path (ai-hub):** Input: an authenticated request "
        "`POST /functions/v1/ai-hub` with header "
        "`Authorization: Bearer <valid user JWT>` and body "
        '`{"action": "provider.chat", "messages": [{"role": "user", '
        '"content": "ping"}]}` (or the action served by the changed '
        f"module: {subject}). "
        "Expected output: HTTP 200 with a JSON body containing a non-empty "
        "response text plus the provider/model actually used; no `error` "
        "field.",
        "**Error case 1 (ai-hub):** Input: a body with an invalid tier / "
        'unknown action, e.g. `{"action": "provider.chat", "tier": '
        '"no-such-tier", "messages": []}` and `{"action": '
        '"does.not_exist"}`. Expected output: HTTP 400 with a JSON '
        "`error` message (matching the function's existing `invalid "
        "tier` contract); the request is rejected before any provider is "
        "called, so no provider cost is incurred.",
        "**Error case 2 (ai-hub):** Input: a valid `provider.chat` "
        "request while every configured provider fails or the billing "
        "quota is exhausted. Expected output: the documented fallback "
        "response is returned, or — for an explicitly specified provider "
        "(fail-closed path) — an error JSON with no fabricated answer "
        "text; the failure is visible in the response, never a silent "
        "empty 200.",
        "**Permission/auth boundary (ai-hub):** Input: the happy-path "
        "request repeated (a) with no `Authorization` header and (b) with "
        "an expired/forged JWT. Expected output: HTTP 401 in both cases "
        "and no provider call is made; a valid JWT for user A can never "
        "return user B's conversation or usage data.",
    ])


def edge_function_viewpoints(function_name: str, files: list[str]) -> list[str]:
    subject = _file_list(files)
    return _checklist([
        f"**Happy path ({function_name}):** Input: an authenticated "
        f"request `POST /functions/v1/{function_name}` with header "
        "`Authorization: Bearer <valid user JWT>` and a complete, "
        f"well-formed JSON body for the changed module ({subject}). "
        "Expected output: HTTP 200 with the documented success JSON "
        "shape and no `error` field; side effects (rows written / "
        "messages sent) match exactly the submitted input.",
        f"**Error case 1 ({function_name}):** Input: the same request "
        "with a malformed JSON body and, separately, a body missing a "
        "required field. Expected output: HTTP 400 with a JSON `error` "
        "message and no partial side effects.",
        f"**Error case 2 ({function_name}):** Input: a well-formed "
        "request referencing a non-existent resource id. Expected "
        "output: HTTP 404 (or the documented empty result) — never an "
        "unhandled 500.",
        f"**Permission/auth boundary ({function_name}):** Input: the "
        "happy-path request repeated (a) with no `Authorization` header "
        "and (b) with user A's JWT against user B's resource. Expected "
        "output: (a) HTTP 401, (b) HTTP 403/404 and user B's data is "
        "never returned or modified.",
    ])


def flutter_viewpoints(files: list[str]) -> list[str]:
    subject = _file_list(files)
    pages = sorted({
        Path(name).stem.replace("_page", "")
        for name in files
        if name.startswith("lib/pages/")
    })
    target = (
        "the changed screen(s): " + ", ".join(f"`{page}`" for page in pages)
        if pages
        else f"the changed Flutter flow ({subject})"
    )
    return _checklist([
        f"**Happy path (Flutter):** Input: sign in, open {target}, "
        "perform the screen's primary action with valid data (fill the "
        "form / tap the primary button). Expected output: the success "
        "state is visible on screen (saved values are shown, the list "
        "refreshes, or the success message appears) and the change "
        "survives leaving and re-entering the screen.",
        "**Error case 1 (Flutter):** Input: repeat the primary action "
        "with invalid or empty required input. Expected output: a "
        "visible validation or error message on the screen; nothing is "
        "saved and the app does not navigate away or crash.",
        "**Error case 2 (Flutter):** Input: repeat the primary action "
        "with the network unavailable (offline / server error). "
        "Expected output: a visible failure state with a way to retry; "
        "previously loaded data stays on screen and is not overwritten "
        "by the failed result.",
        "**Permission/auth boundary (Flutter):** Input: sign out (or "
        "let the session expire) and open the same screen via a direct "
        "route / deep link. Expected output: the app redirects to the "
        "sign-in flow and shows no signed-in user data; after signing "
        "in as a different user, only that user's data is shown.",
    ])


AREA_TITLES = {
    "growth-hub": "growth-hub Edge Function",
    "ai-hub": "ai-hub Edge Function",
    "flutter": "Flutter app (lib/)",
}

VIEWPOINT_BUILDERS = {
    "growth-hub": growth_hub_viewpoints,
    "ai-hub": ai_hub_viewpoints,
    "flutter": flutter_viewpoints,
}


def area_title(area: str) -> str:
    if area in AREA_TITLES:
        return AREA_TITLES[area]
    if area.startswith("edge-function:"):
        return f"{area.split(':', 1)[1]} Edge Function"
    return area


def area_viewpoints(area: str, files: list[str]) -> list[str]:
    builder = VIEWPOINT_BUILDERS.get(area)
    if builder is not None:
        return builder(files)
    if area.startswith("edge-function:"):
        return edge_function_viewpoints(area.split(":", 1)[1], files)
    return []


def generate_checklist(changed_files: list[str]) -> str:
    """Render the checklist comment body, or '' when no target area changed."""
    groups = group_changed_files(changed_files)
    if not groups:
        return ""
    lines = [
        MARKER,
        "## E2E viewpoint checklist (auto-generated)",
        "",
        "Generated from this PR's diff by "
        "`scripts/generate_e2e_viewpoints.py` (Issue #6827). For each "
        "changed area, verify the standard viewpoint set — 1 happy path, "
        "2 major error cases, 1 permission/auth boundary — as concrete "
        "input -> expected output pairs, and tick the boxes (or record "
        "why a viewpoint does not apply) before merge. This comment is "
        "advisory only: it is not a merge gate.",
        "",
    ]
    for area, files in groups.items():
        lines.append(f"### {area_title(area)}")
        lines.append("")
        lines.append("Changed files: " + _file_list(files))
        lines.append("")
        lines.extend(area_viewpoints(area, files))
        lines.append("")
    return "\n".join(lines).rstrip() + "\n"


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--changed-files",
        required=True,
        help="Newline-separated changed file list (e.g. .ci-logs/changed-files.txt)",
    )
    parser.add_argument(
        "--out",
        help="Write the checklist Markdown here instead of stdout",
    )
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    checklist = generate_checklist(read_changed_files(args.changed_files))
    if args.out:
        Path(args.out).write_text(checklist, encoding="utf-8")
    else:
        sys.stdout.write(checklist)
    if not checklist:
        print(
            "No growth-hub / ai-hub / Edge Function / Flutter target "
            "files in this diff; no viewpoint checklist generated.",
            file=sys.stderr,
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
