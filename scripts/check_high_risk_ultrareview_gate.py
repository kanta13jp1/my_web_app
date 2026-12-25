#!/usr/bin/env python3
"""Check the written verification and rollback evidence for high-risk PRs.

The separate, mandatory AI Review Gate reviews the immutable diff. This
credential-free check validates the declaration; it does not run a review.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any


HIGH_RISK_LABELS = {
    "security",
    "supabase",
    "edge-function",
    "workflow-failure",
    "priority:critical",
    "deploy",
    "production",
}

HIGH_RISK_PATH_PATTERNS = (
    r"^supabase/migrations/",
    r"^supabase/functions/",
    r"^lib/(auth|billing|payments|subscription|firebase|supabase)/",
    r"^\.github/workflows/(deploy|.*deploy.*|ci-auto-fix|claude-agent-review|workflow-failure-handler).*\.yml$",
    r"^firebase\.json$",
    r"^firestore\.",
    r"^storage\.",
    r"(^|/)\.env",
    r"secret",
    r"credential",
    r"service[_-]?role",
    r"rls",
)

HIGH_RISK_TEXT_PATTERNS = (
    r"\bsecret\b",
    r"\bcredential\b",
    r"\btoken\b",
    r"\bauth\b",
    r"\bpayment\b",
    r"\bbilling\b",
    r"\bstripe\b",
    r"\bsubscription\b",
    r"\bproduction\b",
    r"\bdeploy\b",
    r"\bmigration\b",
    r"\brls\b",
    r"\bservice[_ -]?role\b",
)

EVIDENCE_HEADING = "High-risk review evidence"
EVIDENCE_FIELDS = (
    "Security",
    "Rollback",
    "Data migration",
    "Prod smoke",
    "Observability",
    "Verification",
)
FINDINGS_FIELD = "Blocking findings"


def evidence_snippet() -> str:
    """Return the paste-able evidence section skeleton printed on FAIL.

    Every value is the literal placeholder ``TBD``, which validate() rejects,
    so pasting the skeleton unfilled cannot pass the gate; the author has to
    replace each field with a concrete result. This mirrors the Minimal E2E
    gate's snippet so a failing PR can be fixed in one body edit instead of
    rediscovering the exact heading and field names (#7160 and others failed
    repeatedly with no section at all).
    """
    lines = [f"## {EVIDENCE_HEADING}", ""]
    lines.extend(f"- {name}: TBD" for name in EVIDENCE_FIELDS)
    lines.append(f"- {FINDINGS_FIELD}: TBD")
    return "\n".join(lines) + "\n"


def normalize_path(path: str) -> str:
    path = path.replace("\ufeff", "").replace("\\", "/")
    return path[2:] if path.startswith("./") else path


def has_any(patterns: tuple[str, ...], text: str) -> bool:
    return any(re.search(pattern, text, flags=re.IGNORECASE) for pattern in patterns)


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


def event_payload(path: str | None) -> dict[str, Any]:
    if not path:
        return {}
    source = Path(path)
    if not source.exists():
        return {}
    return json.loads(source.read_text(encoding="utf-8"))


def pr_body(payload: dict[str, Any], body_file: str | None) -> str:
    if body_file:
        source = Path(body_file)
        if source.exists():
            return source.read_text(encoding="utf-8")
    pr = payload.get("pull_request")
    if isinstance(pr, dict):
        body = pr.get("body")
        return body if isinstance(body, str) else ""
    return ""


def pr_title(payload: dict[str, Any]) -> str:
    pr = payload.get("pull_request")
    if isinstance(pr, dict):
        title = pr.get("title")
        return title if isinstance(title, str) else ""
    return ""


def pr_labels(payload: dict[str, Any]) -> set[str]:
    pr = payload.get("pull_request")
    labels = pr.get("labels", []) if isinstance(pr, dict) else []
    names: set[str] = set()
    for item in labels:
        if isinstance(item, dict) and isinstance(item.get("name"), str):
            names.add(item["name"].lower())
    return names


def path_risk_reasons(changed_files: list[str]) -> list[str]:
    reasons: list[str] = []
    for raw_path in changed_files:
        path = normalize_path(raw_path)
        if has_any(HIGH_RISK_PATH_PATTERNS, path):
            reasons.append(f"High-risk path: {path}")
    return reasons


# Dependency-bump PRs (dependabot etc.) paste the upstream project's release
# notes and changelog into the body inside <details> blocks. Those are not words
# the PR author wrote about *this* change, but the keyword scan used to read them
# and flag the PR high-risk on its own.
#
# Measured on #4257 (a one-line `google-genai` version bump): the body contained
# `token` x1 and `auth` x2, and **all three hits sat inside <details> blocks** --
# upstream commit subjects like "Support mTLS in custom client using google auth
# mtls.get_default_ssl_context". The PR touched no risky path and carried no
# risky label, yet the gate demanded an ultrareview declaration.
#
# Collapsed sections are therefore excluded before matching. Text the author
# actually wrote in the visible description still counts, so a genuinely risky
# PR is unaffected; path and label signals are untouched either way.
COLLAPSED_SECTION_RE = re.compile(
    r"<details\b.*?</details\s*>",
    flags=re.IGNORECASE | re.DOTALL,
)


def strip_collapsed_sections(body: str) -> str:
    """Drop <details>…</details> regions so quoted upstream notes are not scanned.

    An unclosed <details> (truncated body) drops the remainder as well, which is
    the safe direction here: everything after the marker is quoted material.
    """
    stripped = COLLAPSED_SECTION_RE.sub(" ", body)
    opener = re.search(r"<details\b", stripped, flags=re.IGNORECASE)
    return stripped[: opener.start()] if opener else stripped


def text_risk_reasons(title: str, body: str) -> list[str]:
    text = f"{title}\n{strip_collapsed_sections(body)}"
    if has_any(HIGH_RISK_TEXT_PATTERNS, text):
        return ["Title/body contains high-risk keywords."]
    return []


def label_risk_reasons(labels: set[str]) -> list[str]:
    hits = sorted(labels & HIGH_RISK_LABELS)
    return ["High-risk labels: " + ", ".join(hits)] if hits else []


def evidence_fields(body: str) -> dict[str, str]:
    body = re.sub(r"<!--.*?(?:-->|\Z)", "", body, flags=re.DOTALL)
    body = strip_collapsed_sections(body)
    section = re.search(
        rf"^##[ \t]+{re.escape(EVIDENCE_HEADING)}[ \t]*\n"
        r"(.*?)(?=^#{1,2}[ \t]+|\Z)",
        body,
        flags=re.IGNORECASE | re.MULTILINE | re.DOTALL,
    )
    if section is None:
        return {}

    fields: dict[str, str] = {}
    for line in section[1].splitlines():
        match = re.fullmatch(r"-[ \t]+([^:]+):[ \t]*(.*)", line.strip())
        if match is None:
            continue
        key = match[1].casefold()
        fields[key] = "" if key in fields else match[2].strip()
    return fields


def validate(
    body: str,
    changed_files: list[str],
    labels: set[str],
    title: str = "",
) -> tuple[bool, list[str], bool, list[str]]:
    reasons = path_risk_reasons(changed_files)
    reasons.extend(label_risk_reasons(labels))
    reasons.extend(text_risk_reasons(title, body))
    if not reasons:
        return True, ["No high-risk triggers detected."], False, []

    fields = evidence_fields(body)
    messages = []
    for name in EVIDENCE_FIELDS:
        value = fields.get(name.casefold(), "")
        if not any(character.isalnum() for character in value) or value.casefold() in {
            "n/a", "none", "tbd", "todo", "pending", "未確認", "該当なし",
        }:
            messages.append(f"{name}: record a concrete result, plan, or reason it does not apply.")
    if fields.get(FINDINGS_FIELD.casefold(), "").casefold() not in {"none", "0"}:
        messages.append("Blocking findings: resolve and record none or 0.")
    return not messages, messages or ["High-risk evidence recorded."], True, reasons


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--event", help="GitHub event JSON path")
    parser.add_argument("--body-file", help="Local markdown file to validate")
    parser.add_argument("--changed-files", help="Newline-separated changed file list")
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)

    payload = event_payload(args.event)
    body = pr_body(payload, args.body_file)
    title = pr_title(payload)
    changed_files = read_changed_files(args.changed_files)
    labels = pr_labels(payload)

    ok, messages, high_risk, risk_reasons = validate(body, changed_files, labels, title)
    print(f"High-risk review evidence: {'PASS' if ok else 'FAIL'}")
    print(f"High-risk triggers detected: {'yes' if high_risk else 'no'}")
    if changed_files:
        print(f"Changed files inspected: {len(changed_files)}")
    for reason in risk_reasons:
        print(f"- trigger: {reason}")
    for message in messages:
        print(f"- {message}")
    if not ok:
        print(f"Add the visible ## {EVIDENCE_HEADING} section to the PR description.")
        print("Paste this skeleton and replace every TBD with a concrete result:")
        print("---8<--- snippet start ---8<---")
        print(evidence_snippet(), end="")
        print("---8<--- snippet end ---8<---")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
