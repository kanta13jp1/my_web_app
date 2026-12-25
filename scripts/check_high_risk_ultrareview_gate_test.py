#!/usr/bin/env python3
from __future__ import annotations

import unittest

from check_high_risk_ultrareview_gate import (
    evidence_snippet,
    strip_collapsed_sections,
    text_risk_reasons,
    validate,
)

# Trimmed from the real body of #4257 ("deps: update google-genai requirement"),
# a one-line version bump that the gate used to flag high-risk. All keyword hits
# live inside the <details> blocks dependabot pastes upstream release notes into.
DEPENDABOT_BODY = """\
Updates the requirements on [google-genai](https://github.com/googleapis/python-genai) to permit the latest version.
<details>
<summary>Release notes</summary>
<blockquote>
<li>Support mTLS in custom client using google auth mtls.get_default_ssl_context</li>
<li>Populate per-modality prompt token count in embedding responses</li>
</blockquote>
</details>
"""


GOOD_BODY = """## High-risk review evidence
- Security: credential checks use their existing restricted job.
- Rollback: revert the workflow commit.
- Data migration: workflow changes do not modify any stored data.
- Prod smoke: verify the job list after merging.
- Observability: inspect the run summary.
- Verification: Python policy checks passed.
- Blocking findings: none
"""


class HighRiskReviewEvidenceTest(unittest.TestCase):
    def validate_workflow(self, body: str) -> tuple[bool, list[str], bool, list[str]]:
        return validate(body, [".github/workflows/claude-agent-review.yml"], set())

    def test_low_risk_docs_change_passes_without_declaration(self) -> None:
        ok, messages, high_risk, reasons = validate(
            "", ["docs/automation/example.md"], set()
        )
        self.assertTrue(ok, messages)
        self.assertFalse(high_risk)
        self.assertEqual(reasons, [])

    def test_workflow_change_accepts_provider_neutral_evidence(self) -> None:
        ok, messages, high_risk, reasons = self.validate_workflow(GOOD_BODY)
        self.assertTrue(ok, messages)
        self.assertTrue(high_risk)
        self.assertTrue(reasons)

    def test_migration_change_requires_declaration(self) -> None:
        ok, messages, high_risk, reasons = validate(
            "Routine schema update.", ["supabase/migrations/example.sql"], set()
        )
        self.assertFalse(ok)
        self.assertTrue(high_risk)
        self.assertTrue(reasons)
        self.assertTrue(any("Data migration" in message for message in messages))

    def test_evidence_outside_the_section_does_not_count(self) -> None:
        body = GOOD_BODY.replace("- Rollback:", "## Other\n- Rollback:")
        self.assertFalse(self.validate_workflow(body)[0])

    def test_hidden_evidence_does_not_count(self) -> None:
        for body in (f"<!--\n{GOOD_BODY}-->", f"<details>\n{GOOD_BODY}</details>"):
            with self.subTest(body=body):
                self.assertFalse(self.validate_workflow(body)[0])

    def test_placeholder_duplicate_and_blocking_findings_fail(self) -> None:
        for body in (
            GOOD_BODY.replace("revert the workflow commit.", "TBD"),
            GOOD_BODY + "- Rollback: a second entry.\n",
            GOOD_BODY.replace("Blocking findings: none", "Blocking findings: 1"),
        ):
            with self.subTest(body=body):
                self.assertFalse(self.validate_workflow(body)[0])

    def test_snippet_skeleton_fails_until_filled(self) -> None:
        # The FAIL-time skeleton must not pass unfilled (all values TBD),
        # and must pass once every field carries a concrete result.
        self.assertFalse(self.validate_workflow(evidence_snippet())[0])
        filled = evidence_snippet().replace(
            "- Blocking findings: TBD", "- Blocking findings: none"
        ).replace(": TBD", ": checked, concrete result recorded.")
        ok, messages, _, _ = self.validate_workflow(filled)
        self.assertTrue(ok, messages)

    def test_old_paid_review_exception_is_not_verification(self) -> None:
        body = "## High-risk Ultrareview Gate\n- High-Risk-Ultrareview-Exception: owner policy"
        self.assertFalse(self.validate_workflow(body)[0])


class CollapsedSectionTextRiskTest(unittest.TestCase):
    """#4257 regression: quoted upstream notes must not make a PR high-risk."""

    def test_dependabot_release_notes_do_not_trigger_text_risk(self) -> None:
        self.assertEqual(
            text_risk_reasons(
                "deps: update google-genai requirement from <3.0.0,>=2.12.0",
                DEPENDABOT_BODY,
            ),
            [],
        )

    def test_keywords_written_by_the_author_still_trigger(self) -> None:
        self.assertTrue(
            text_risk_reasons("fix: rotate key", "This changes the auth flow.")
        )

    def test_title_keywords_still_trigger(self) -> None:
        self.assertTrue(text_risk_reasons("fix(billing): stripe webhook", "see below"))

    def test_author_text_outside_details_still_counts(self) -> None:
        # A risky sentence next to quoted notes must not be masked by the strip.
        body = "We rotate the service role token here.\n" + DEPENDABOT_BODY
        self.assertTrue(text_risk_reasons("deps: bump x", body))

    def test_unclosed_details_drops_the_remainder(self) -> None:
        # Truncated bodies keep the quoted tail out of the scan.
        self.assertEqual(
            strip_collapsed_sections("visible part\n<details>\n<p>auth token</p>"),
            "visible part\n",
        )

    def test_body_without_details_is_unchanged(self) -> None:
        self.assertEqual(strip_collapsed_sections("plain body"), "plain body")

    def test_multiple_details_blocks_are_all_removed(self) -> None:
        body = "<details>auth</details>middle<details>token</details>"
        self.assertNotIn("auth", strip_collapsed_sections(body))
        self.assertNotIn("token", strip_collapsed_sections(body))
        self.assertIn("middle", strip_collapsed_sections(body))

    def test_details_with_attributes_is_removed(self) -> None:
        self.assertEqual(
            text_risk_reasons("deps: bump x", '<details open id="n">auth</details>'),
            [],
        )


if __name__ == "__main__":
    unittest.main()
