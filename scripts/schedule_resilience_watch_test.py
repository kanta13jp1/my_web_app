#!/usr/bin/env python3
"""Tests for schedule_resilience_watch.py."""

from __future__ import annotations

import ast
import io
import json
import os
import re
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest.mock import patch

from schedule_resilience_watch import (
    GitHubClient,
    RepositoryRunsInvalid,
    RepositoryPaginationIncomplete,
    PrimaryLatestUnconfirmed,
    TARGETS,
    WorkflowTarget,
    evaluate_target,
    is_schedule_watch_issue,
    issue_body,
    main,
    merge_revalidated_runs,
    repository_revalidation_start,
    render_summary,
    verification_error_code,
)


NOW = datetime(2026, 5, 8, 3, 0, tzinfo=timezone.utc)
TARGET = WorkflowTarget("cs-check", "cs-check.yml", 3)


def run(**overrides):
    data = {
        "id": 123,
        "html_url": "https://github.example/runs/123",
        "status": "completed",
        "conclusion": "success",
        "run_attempt": 1,
        "created_at": (NOW - timedelta(hours=1)).isoformat().replace("+00:00", "Z"),
    }
    data.update(overrides)
    return data


class ScheduleResilienceWatchTest(unittest.TestCase):
    def test_main_push_confirmation_failure_performs_no_writes(self) -> None:
        target = WorkflowTarget("deploy-prod", "deploy-prod.yml", 0, "push")
        primary = run(created_at=(datetime.now(timezone.utc) - timedelta(hours=1)).isoformat())
        with (
            patch.dict(os.environ, {"GITHUB_TOKEN": "test-token"}),
            patch("schedule_resilience_watch.GitHubClient") as factory,
            patch("schedule_resilience_watch.TARGETS", (target,)),
            patch("sys.stdout", new_callable=io.StringIO),
        ):
            client = factory.return_value
            client.workflow_runs.return_value = [primary]
            client.repository_workflow_runs.return_value = []
            client.confirm_push_run.side_effect = PrimaryLatestUnconfirmed("mismatch")
            result = main(["--repo", "owner/repo"])
        self.assertEqual(result, 1)
        client.confirm_push_run.assert_called_once()
        client.rerun_failed_jobs.assert_not_called()
        client.open_or_update_issue.assert_not_called()
        client.close_recovered_issues.assert_not_called()

    def test_push_split_searches_older_half_only_when_newer_empty(self) -> None:
        client = GitHubClient("owner/repo", "token")
        item = run(created_at=(NOW - timedelta(hours=18)).isoformat(),
                   path=".github/workflows/deploy-prod.yml", conclusion="failure")
        with patch("schedule_resilience_watch.datetime") as clock:
            clock.now.return_value = NOW
            clock.fromisoformat.side_effect = datetime.fromisoformat
            with patch.object(client, "request", side_effect=[
                {"total_count": 1000, "workflow_runs": []},
                {"total_count": 0, "workflow_runs": []},
                {"total_count": 1, "workflow_runs": [item]},
            ]) as request:
                found = client.latest_repository_push_runs("deploy-prod.yml", NOW - timedelta(days=1))
        self.assertEqual(request.call_count, 3)
        self.assertEqual(found[0]["conclusion"], "failure")

    def test_push_changed_total_fails_closed(self) -> None:
        client = GitHubClient("owner/repo", "token")
        first = [run(id=i + 1, created_at=(NOW - timedelta(hours=1)).isoformat(),
                     path=".github/workflows/other.yml") for i in range(100)]
        with patch("schedule_resilience_watch.datetime") as clock:
            clock.now.return_value = NOW
            clock.fromisoformat.side_effect = datetime.fromisoformat
            with patch.object(client, "request", side_effect=[
                {"total_count": 101, "workflow_runs": first},
                {"total_count": 102, "workflow_runs": []},
            ]):
                with self.assertRaises(RepositoryPaginationIncomplete):
                    client.latest_repository_push_runs("deploy-prod.yml", NOW - timedelta(days=1))

    def test_push_saturated_second_fails_closed(self) -> None:
        client = GitHubClient("owner/repo", "token")
        with patch("schedule_resilience_watch.datetime") as clock:
            clock.now.return_value = NOW
            clock.fromisoformat.side_effect = datetime.fromisoformat
            with patch.object(client, "request", return_value={
                "total_count": 1000, "workflow_runs": []
            }):
                with self.assertRaises(RepositoryPaginationIncomplete):
                    client.latest_repository_push_runs("deploy-prod.yml", NOW)

    def test_push_empty_history_has_bounded_request_budget(self) -> None:
        client = GitHubClient("owner/repo", "token")
        with patch("schedule_resilience_watch.datetime") as clock:
            clock.now.return_value = NOW
            clock.fromisoformat.side_effect = datetime.fromisoformat
            with patch.object(client, "request", return_value={
                "total_count": 0, "workflow_runs": []
            }) as request:
                with self.assertRaises(RepositoryPaginationIncomplete):
                    client.latest_repository_push_runs("deploy-prod.yml", NOW - timedelta(days=60))
                self.assertEqual(request.call_count, 40)

    def test_push_inclusive_boundary_keeps_newer_failure(self) -> None:
        client = GitHubClient("owner/repo", "token")
        boundary = NOW - timedelta(days=1)
        item = run(created_at=boundary.isoformat(), conclusion="failure",
                   path=".github/workflows/deploy-prod.yml")
        with patch("schedule_resilience_watch.datetime") as clock:
            clock.now.return_value = NOW
            clock.fromisoformat.side_effect = datetime.fromisoformat
            with patch.object(client, "request", return_value={
                "total_count": 1, "workflow_runs": [item]
            }):
                found = client.latest_repository_push_runs("deploy-prod.yml", boundary)
        self.assertEqual(found[0]["conclusion"], "failure")

    def test_independent_old_primary_keeps_newer_failure(self) -> None:
        primary = run(id=1, head_sha="a" * 40)
        confirmed = dict(primary, event="push", head_branch="main",
                         path=".github/workflows/deploy-prod.yml")
        client = GitHubClient("owner/repo", "token")
        with patch.object(client, "request", return_value=confirmed):
            old = client.confirm_push_run("deploy-prod.yml", primary)
        newest = run(id=2, created_at=NOW.isoformat(), conclusion="failure")
        merged = merge_revalidated_runs([primary], [old, newest],
                                       created_after=NOW - timedelta(days=1))
        self.assertEqual(merged[0]["id"], 2)
        self.assertEqual(merged[0]["conclusion"], "failure")

    def test_independent_primary_rejects_wrong_identity(self) -> None:
        primary = run(head_sha="a" * 40)
        confirmed = dict(primary, event="push", head_branch="main",
                         path=".github/workflows/deploy-prod.yml")
        client = GitHubClient("owner/repo", "token")
        for field, value in (("head_sha", "b" * 40), ("head_branch", "other"),
                             ("event", "workflow_dispatch"), ("id", 999)):
            with self.subTest(field=field), patch.object(
                client, "request", return_value=dict(confirmed, **{field: value})
            ):
                with self.assertRaises(PrimaryLatestUnconfirmed):
                    client.confirm_push_run("deploy-prod.yml", primary)

    def test_push_short_later_page_must_confirm_total(self) -> None:
        timestamp = (datetime.now(timezone.utc) - timedelta(hours=1)).isoformat()
        first = [run(id=i + 1, created_at=timestamp,
                     path=".github/workflows/other.yml") for i in range(100)]
        client = GitHubClient("owner/repo", "token")
        with patch.object(client, "request", side_effect=[
            {"total_count": 102, "workflow_runs": first},
            {"total_count": 102, "workflow_runs": [run(id=101, created_at=timestamp)]},
        ]):
            with self.assertRaises(RepositoryPaginationIncomplete):
                client.latest_repository_push_runs("deploy-prod.yml",
                    datetime.now(timezone.utc) - timedelta(days=1))

    def test_push_duplicate_page_cannot_prove_completeness(self) -> None:
        timestamp = (datetime.now(timezone.utc) - timedelta(hours=1)).isoformat()
        first = [run(id=i + 1, created_at=timestamp,
                     path=".github/workflows/other.yml") for i in range(100)]
        client = GitHubClient("owner/repo", "token")
        with patch.object(client, "request", side_effect=[
            {"total_count": 101, "workflow_runs": first},
            {"total_count": 101, "workflow_runs": [first[0]]},
        ]):
            with self.assertRaises(RepositoryPaginationIncomplete):
                client.latest_repository_push_runs("deploy-prod.yml",
                    datetime.now(timezone.utc) - timedelta(days=1))

    def test_push_revalidation_stops_after_complete_newest_slice(self) -> None:
        client = GitHubClient("owner/repo", "token")
        with patch("schedule_resilience_watch.datetime") as clock:
            clock.now.return_value = NOW
            clock.fromisoformat.side_effect = datetime.fromisoformat
            # Keep fixture inside the bounded query.
            with patch.object(client, "request", return_value={"total_count": 1,
                "workflow_runs": [run(path=".github/workflows/deploy-prod.yml")]}) as request:
                found = client.repository_workflow_runs("deploy-prod.yml", event="push",
                    created_after=NOW - timedelta(days=30))
        self.assertEqual([item["id"] for item in found], [123])
        request.assert_called_once()
        self.assertEqual(request.call_args.args[0], "GET")
        self.assertIn("event=push", request.call_args.args[1])

    def test_push_invalid_count_remains_fail_closed(self) -> None:
        client = GitHubClient("owner/repo", "token")
        with patch.object(client, "request", return_value={"workflow_runs": []}):
            with self.assertRaises(RepositoryRunsInvalid):
                client.repository_workflow_runs("deploy-prod.yml", event="push",
                    created_after=NOW - timedelta(days=30))

    def test_success_recent_is_healthy(self) -> None:
        result = evaluate_target(TARGET, [run()], NOW, max_attempts=2)
        self.assertEqual(result["action"], "healthy")
        self.assertEqual(result["reason"], "latest-success")

    def test_failed_first_attempt_requests_retry(self) -> None:
        result = evaluate_target(
            TARGET,
            [run(conclusion="failure", run_attempt=1)],
            NOW,
            max_attempts=2,
        )
        self.assertEqual(result["action"], "retry")
        self.assertEqual(result["reason"], "failed-attempt-1")

    def test_failed_max_attempt_alerts(self) -> None:
        result = evaluate_target(
            TARGET,
            [run(conclusion="failure", run_attempt=2)],
            NOW,
            max_attempts=2,
        )
        self.assertEqual(result["action"], "alert")
        self.assertEqual(result["reason"], "retry-exhausted")
        self.assertIn("[Schedule監視] cs-check failure", result["title"])

    def test_stale_success_alerts(self) -> None:
        result = evaluate_target(
            TARGET,
            [run(created_at=(NOW - timedelta(hours=5)).isoformat().replace("+00:00", "Z"))],
            NOW,
            max_attempts=2,
        )
        self.assertEqual(result["action"], "alert")
        self.assertEqual(result["reason"], "stale-success")

    def test_evaluation_sorts_runs_newest_instead_of_trusting_api_order(self) -> None:
        older = run(
            id=1,
            created_at=(NOW - timedelta(hours=5)).isoformat().replace("+00:00", "Z"),
        )
        newer = run(
            id=2,
            created_at=(NOW - timedelta(hours=1)).isoformat().replace("+00:00", "Z"),
        )

        result = evaluate_target(TARGET, [older, newer], NOW, max_attempts=2)

        self.assertEqual(result["action"], "healthy")
        self.assertEqual(result["run_id"], 2)

    def test_deploy_success_does_not_alert_only_because_it_is_old(self) -> None:
        deploy = WorkflowTarget("deploy-prod", "deploy-prod.yml", 0, "push")
        result = evaluate_target(
            deploy,
            [run(created_at=(NOW - timedelta(days=30)).isoformat().replace("+00:00", "Z"))],
            NOW,
            max_attempts=2,
        )
        self.assertEqual(result["action"], "healthy")
        self.assertEqual(result["reason"], "latest-success")

    def test_deploy_monitored_and_notion_sync_unscheduled(self) -> None:
        targets = {target.key: target for target in TARGETS}
        self.assertNotIn("notion-sync", targets)
        self.assertEqual(targets["deploy-prod"].event, "push")

    def test_health_monitor_tolerates_github_schedule_throttling(self) -> None:
        targets = {target.key: target for target in TARGETS}
        health_monitor = targets["health-monitor"]

        self.assertEqual(health_monitor.max_age_hours, 30)
        delayed = evaluate_target(
            health_monitor,
            [
                run(
                    created_at=(NOW - timedelta(hours=29, minutes=30))
                    .isoformat()
                    .replace("+00:00", "Z")
                )
            ],
            NOW,
            max_attempts=2,
        )
        stalled = evaluate_target(
            health_monitor,
            [
                run(
                    created_at=(NOW - timedelta(hours=30, minutes=1))
                    .isoformat()
                    .replace("+00:00", "Z")
                )
            ],
            NOW,
            max_attempts=2,
        )

        self.assertEqual(delayed["action"], "healthy")
        self.assertEqual(stalled["action"], "alert")
        self.assertEqual(stalled["reason"], "stale-success")

    def test_cs_check_stale_guard_boundary_is_thirty_hours(self) -> None:
        targets = {target.key: target for target in TARGETS}
        cs_check = targets["cs-check"]

        self.assertEqual(cs_check.max_age_hours, 30)
        delayed = evaluate_target(
            cs_check,
            [
                run(
                    created_at=(NOW - timedelta(hours=29, minutes=30))
                    .isoformat()
                    .replace("+00:00", "Z")
                )
            ],
            NOW,
            max_attempts=2,
        )
        stalled = evaluate_target(
            cs_check,
            [
                run(
                    created_at=(NOW - timedelta(hours=30, minutes=1))
                    .isoformat()
                    .replace("+00:00", "Z")
                )
            ],
            NOW,
            max_attempts=2,
        )

        self.assertEqual(delayed["action"], "healthy")
        self.assertEqual(stalled["action"], "alert")
        self.assertEqual(stalled["reason"], "stale-success")

    def test_health_monitor_avoids_top_of_hour_congestion(self) -> None:
        workflow = (
            Path(__file__).resolve().parents[1] / ".github/workflows/health-monitor.yml"
        ).read_text(encoding="utf-8")

        self.assertIn('cron: "3 */2 * * *"', workflow)
        self.assertNotIn('cron: "0 */2 * * *"', workflow)

    def test_workflow_runs_filters_by_requested_event(self) -> None:
        class RecordingClient(GitHubClient):
            requested_path = ""

            def request(self, method, path, body=None):
                self.requested_path = path
                return {"workflow_runs": [run(id=7)]}

        client = RecordingClient("owner/repo", "token")
        runs = client.workflow_runs("deploy-prod.yml", event="push", limit=5)

        self.assertEqual([item["id"] for item in runs], [7])
        self.assertIn("event=push", client.requested_path)
        self.assertIn("per_page=5", client.requested_path)
        self.assertNotIn("cache_bust", client.requested_path)

    @patch("schedule_resilience_watch.urlopen")
    def test_get_requests_force_revalidation_but_post_requests_do_not(self, mocked_urlopen) -> None:
        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, *_args):
                return False

            def read(self):
                return b"{}"

        mocked_urlopen.return_value = FakeResponse()
        client = GitHubClient("owner/repo", "token")

        client.request("GET", "/repos/owner/repo/actions/runs")
        get_request = mocked_urlopen.call_args.args[0]
        self.assertEqual(get_request.get_header("Cache-control"), "no-cache")
        self.assertEqual(get_request.get_header("Pragma"), "no-cache")
        self.assertEqual(
            get_request.get_header("User-agent"),
            "my-web-app-schedule-resilience-watch",
        )

        client.request("POST", "/repos/owner/repo/issues", {"title": "test"})
        post_request = mocked_urlopen.call_args.args[0]
        self.assertIsNone(post_request.get_header("Cache-control"))

    def test_repository_fallback_filters_exact_workflow_path(self) -> None:
        class RepositoryClient(GitHubClient):
            def request(self, method, path, body=None):
                self.requested_path = path
                return {
                    "workflow_runs": [
                        {**run(id=9), "path": ".github/workflows/cs-check.yml@main"},
                        {**run(id=10), "path": ".github/workflows/cs-check.yml.bak"},
                    ]
                }

        client = RepositoryClient("owner/repo", "token")
        runs = client.repository_workflow_runs(
            "cs-check.yml",
            event="schedule",
            created_after=NOW - timedelta(hours=3),
        )

        self.assertEqual([item["id"] for item in runs], [9])
        self.assertIn("created=%3E%3D", client.requested_path)
        self.assertIn("event=schedule", client.requested_path)

    def test_repository_fallback_can_replace_a_stale_primary_run(self) -> None:
        stale = run(
            id=1,
            created_at=(NOW - timedelta(hours=5)).isoformat().replace("+00:00", "Z"),
        )
        fresh = run(
            id=2,
            created_at=(NOW - timedelta(hours=1)).isoformat().replace("+00:00", "Z"),
        )

        created_after = repository_revalidation_start(TARGET, [stale], NOW)
        runs = merge_revalidated_runs([stale], [fresh, stale], created_after=created_after)
        result = evaluate_target(TARGET, runs, NOW, max_attempts=2)

        self.assertEqual(result["action"], "healthy")
        self.assertEqual(result["run_id"], 2)

    def test_stale_failure_is_not_retried_when_fresh_window_is_empty(self) -> None:
        stale_failure = run(
            id=1,
            conclusion="failure",
            created_at=(NOW - timedelta(hours=5)).isoformat().replace("+00:00", "Z"),
        )
        created_after = repository_revalidation_start(TARGET, [stale_failure], NOW)
        runs = merge_revalidated_runs(
            [stale_failure],
            [stale_failure],
            created_after=created_after,
        )

        result = evaluate_target(TARGET, runs, NOW, max_attempts=2)

        self.assertEqual(result["action"], "alert")
        self.assertEqual(result["reason"], "stale-failure")

    def test_stale_success_is_not_misreported_as_missing(self) -> None:
        stale_success = run(
            id=2,
            created_at=(NOW - timedelta(hours=5)).isoformat().replace("+00:00", "Z"),
        )
        created_after = repository_revalidation_start(TARGET, [stale_success], NOW)
        runs = merge_revalidated_runs(
            [stale_success],
            [stale_success],
            created_after=created_after,
        )

        result = evaluate_target(TARGET, runs, NOW, max_attempts=2)

        self.assertEqual(result["action"], "alert")
        self.assertEqual(result["reason"], "stale-success")

    def test_repository_fallback_without_primary_uses_a_full_day(self) -> None:
        created_after = repository_revalidation_start(TARGET, [], NOW)

        self.assertEqual(created_after, NOW - timedelta(hours=24))

    def test_ancient_primary_revalidation_is_bounded_and_uses_repository_success(self) -> None:
        stale = run(id=1, created_at=(NOW - timedelta(days=25)).isoformat())
        fresh = run(id=2)
        start = repository_revalidation_start(TARGET, [stale], NOW)
        self.assertEqual(start, NOW - timedelta(hours=24))
        merged = merge_revalidated_runs([stale], [fresh], created_after=start)
        result = evaluate_target(TARGET, merged, NOW, max_attempts=2)
        self.assertEqual(result["run_id"], 2)
        self.assertEqual(result["action"], "healthy")

    def test_ancient_primary_success_cannot_hide_new_repository_failure(self) -> None:
        stale = run(id=1, created_at=(NOW - timedelta(days=25)).isoformat())
        failed = run(id=2, conclusion="failure", run_attempt=2)
        start = repository_revalidation_start(TARGET, [stale], NOW)
        merged = merge_revalidated_runs([stale], [failed], created_after=start)
        result = evaluate_target(TARGET, merged, NOW, max_attempts=2)
        self.assertEqual(result["run_id"], 2)
        self.assertEqual(result["action"], "alert")

    def test_ancient_primary_alone_is_not_healthy(self) -> None:
        stale = run(id=1, created_at=(NOW - timedelta(days=25)).isoformat())
        start = repository_revalidation_start(TARGET, [stale], NOW)
        merged = merge_revalidated_runs([stale], [], created_after=start)
        self.assertEqual(merged, [])
        result = evaluate_target(TARGET, merged, NOW, max_attempts=2)
        self.assertEqual(result["action"], "alert")

    def test_bounded_start_preserves_bootstrap_192_hour_window(self) -> None:
        target = WorkflowTarget("backup", "backup.yml", 192, require_bootstrap_success=True)
        stale = run(created_at=(NOW - timedelta(days=25)).isoformat())
        self.assertEqual(repository_revalidation_start(target, [stale], NOW), NOW - timedelta(hours=192))

    def test_bounded_start_preserves_event_driven_30_day_window(self) -> None:
        target = WorkflowTarget("deploy", "deploy-prod.yml", 0, "push")
        stale = run(created_at=(NOW - timedelta(days=40)).isoformat())
        self.assertEqual(repository_revalidation_start(target, [stale], NOW), NOW - timedelta(days=30))

    def test_bounded_start_respects_workflow_introduction(self) -> None:
        introduced = NOW - timedelta(hours=2)
        target = WorkflowTarget("new", "new.yml", 192, introduced_at=introduced)
        stale = run(created_at=(NOW - timedelta(days=25)).isoformat())
        self.assertEqual(repository_revalidation_start(target, [stale], NOW), introduced)

    def test_fresh_primary_must_be_confirmed_by_repository_listing(self) -> None:
        fresh = run(id=7)
        created_after = repository_revalidation_start(TARGET, [fresh], NOW)

        with self.assertRaisesRegex(RuntimeError, "did not confirm"):
            merge_revalidated_runs([fresh], [], created_after=created_after)

    def test_event_driven_primary_must_also_be_confirmed(self) -> None:
        deploy = WorkflowTarget("deploy-prod", "deploy-prod.yml", 0, "push")
        fresh = run(id=8)
        created_after = repository_revalidation_start(deploy, [fresh], NOW)

        with self.assertRaisesRegex(RuntimeError, "did not confirm"):
            merge_revalidated_runs([fresh], [], created_after=created_after)

    def test_bootstrap_success_graces_only_the_first_scheduled_run(self) -> None:
        introduced_at = NOW - timedelta(hours=2)
        backup = WorkflowTarget(
            "backup",
            "backup.yml",
            192,
            introduced_at=introduced_at,
            require_bootstrap_success=True,
        )
        result = evaluate_target(
            backup,
            [],
            NOW,
            max_attempts=2,
            fallback_runs=[
                run(
                    event="workflow_dispatch",
                    created_at=(NOW - timedelta(hours=1)).isoformat().replace("+00:00", "Z"),
                )
            ],
        )

        self.assertEqual(result["action"], "observe")
        self.assertEqual(result["reason"], "awaiting-first-scheduled-run")
        self.assertEqual(result["workflow_file"], "backup.yml")

    def test_bootstrap_success_cannot_extend_the_fixed_grace_deadline(self) -> None:
        backup = WorkflowTarget(
            "backup",
            "backup.yml",
            192,
            introduced_at=NOW - timedelta(hours=193),
            require_bootstrap_success=True,
        )
        result = evaluate_target(
            backup,
            [],
            NOW,
            max_attempts=2,
            fallback_runs=[
                run(
                    event="workflow_dispatch",
                    created_at=(NOW - timedelta(minutes=5)).isoformat().replace("+00:00", "Z"),
                )
            ],
        )

        self.assertEqual(result["action"], "alert")
        self.assertEqual(result["reason"], "missing-run")

    def test_bootstrap_grace_rejects_failure_and_disabled_workflow(self) -> None:
        backup = WorkflowTarget(
            "backup",
            "backup.yml",
            192,
            introduced_at=NOW - timedelta(hours=2),
            require_bootstrap_success=True,
        )
        failed = evaluate_target(
            backup,
            [],
            NOW,
            max_attempts=2,
            fallback_runs=[run(event="workflow_dispatch", conclusion="failure")],
        )
        disabled = evaluate_target(
            backup,
            [],
            NOW,
            max_attempts=2,
            fallback_runs=[run(event="workflow_dispatch")],
            workflow_state="disabled_manually",
        )

        self.assertEqual(failed["reason"], "missing-run")
        self.assertEqual(disabled["reason"], "workflow-disabled")

    def test_backup_requires_success_instead_of_skipped_or_neutral(self) -> None:
        backup = WorkflowTarget(
            "backup",
            "backup.yml",
            192,
            require_bootstrap_success=True,
        )

        for conclusion in ("skipped", "neutral"):
            with self.subTest(conclusion=conclusion):
                result = evaluate_target(
                    backup,
                    [run(conclusion=conclusion)],
                    NOW,
                    max_attempts=2,
                )
                self.assertEqual(result["action"], "alert")
                self.assertEqual(
                    result["reason"],
                    f"unexpected-conclusion-{conclusion}",
                )

    def test_old_in_progress_run_alerts_as_stuck(self) -> None:
        result = evaluate_target(
            TARGET,
            [
                run(
                    status="in_progress",
                    conclusion=None,
                    created_at=(NOW - timedelta(hours=4)).isoformat().replace("+00:00", "Z"),
                )
            ],
            NOW,
            max_attempts=2,
        )

        self.assertEqual(result["action"], "alert")
        self.assertEqual(result["reason"], "stuck-run-in_progress")

    def test_recovery_closes_only_matching_monitor_issues(self) -> None:
        class RecordingClient(GitHubClient):
            writes: list[tuple[str, str, dict | None]] = []

            def request(self, method, path, body=None):
                if method == "GET":
                    if "/comments?" in path:
                        return []
                    return [
                        {
                            "number": 10,
                            "title": "[Schedule監視] cs-check stale schedule",
                            "html_url": "https://github.example/issues/10",
                            "user": {"login": "github-actions[bot]"},
                            "labels": [
                                {"name": "workflow-failure"},
                                {"name": "automation"},
                            ],
                            "body": (
                                "Schedule resilience watch detected a problem.\n\n"
                                "- Target: `cs-check`\n"
                                "- Workflow file: `cs-check.yml`\n"
                            ),
                        },
                        {
                            "number": 11,
                            "title": "[Schedule監視] daily-report stale schedule",
                            "html_url": "https://github.example/issues/11",
                            "user": {"login": "github-actions[bot]"},
                            "labels": [
                                {"name": "workflow-failure"},
                                {"name": "automation"},
                            ],
                            "body": (
                                "Schedule resilience watch detected a problem.\n\n"
                                "- Target: `daily-report`\n"
                                "- Workflow file: `daily-report.yml`\n"
                            ),
                        },
                        {
                            "number": 12,
                            "title": "[Schedule監視] cs-check stale schedule",
                            "pull_request": {},
                        },
                        {
                            "number": 13,
                            "title": "[Schedule監視] cs-check stale schedule",
                            "user": {"login": "github-actions[bot]"},
                            "labels": [{"name": "bug"}, {"name": "security"}],
                            "body": (
                                "Schedule resilience watch detected a problem.\n\n"
                                "- Target: `cs-check`\n"
                                "- Workflow file: `cs-check.yml`\n"
                            ),
                        },
                    ]
                self.writes.append((method, path, body))
                return {}

        client = RecordingClient("owner/repo", "token")
        closed = client.close_recovered_issues(
            TARGET,
            {"reason": "latest-success", "url": "https://github.example/runs/1"},
            NOW,
        )

        self.assertEqual(closed, ["https://github.example/issues/10"])
        self.assertEqual([method for method, _, _ in client.writes], ["POST", "PATCH"])
        self.assertEqual(client.writes[1][1], "/repos/owner/repo/issues/10")
        self.assertEqual(
            client.writes[1][2],
            {"state": "closed", "state_reason": "completed"},
        )

    def test_recovery_comment_is_idempotent_after_partial_failure(self) -> None:
        class RecordingClient(GitHubClient):
            writes: list[tuple[str, str, dict | None]] = []

            def request(self, method, path, body=None):
                if method == "GET" and "/comments?" in path:
                    return [{"body": "<!-- schedule_resilience_recovery: cs-check -->"}]
                if method == "GET":
                    return [
                        {
                            "number": 10,
                            "title": "[Schedule監視] cs-check stale schedule",
                            "html_url": "https://github.example/issues/10",
                            "user": {"login": "github-actions[bot]"},
                            "labels": [
                                {"name": "workflow-failure"},
                                {"name": "automation"},
                            ],
                            "body": (
                                "Schedule resilience watch detected a problem.\n\n"
                                "- Target: `cs-check`\n"
                                "- Workflow file: `cs-check.yml`\n"
                            ),
                        }
                    ]
                self.writes.append((method, path, body))
                return {}

        client = RecordingClient("owner/repo", "token")
        client.close_recovered_issues(
            TARGET,
            {"reason": "latest-success", "url": "https://github.example/runs/1"},
            NOW,
        )

        self.assertEqual([method for method, _, _ in client.writes], ["PATCH"])

    def test_legacy_issue_with_blank_workflow_is_not_auto_closed(self) -> None:
        issue = {
            "number": 4886,
            "title": "[Schedule監視] supabase-backup-restore missing run",
            "user": {"login": "github-actions[bot]"},
            "labels": [
                {"name": "workflow-failure"},
                {"name": "automation"},
            ],
            "body": (
                "Schedule resilience watch detected a problem.\n\n"
                "- Target: `supabase-backup-restore`\n"
                "- Workflow file: ``\n"
            ),
        }
        backup = next(target for target in TARGETS if target.key == "supabase-backup-restore")

        self.assertFalse(is_schedule_watch_issue(issue, backup))

    def test_issue_body_adds_strict_target_markers(self) -> None:
        body = issue_body(
            {
                "target": "cs-check",
                "workflow_file": "cs-check.yml",
                "reason": "stale-success",
            },
            NOW,
        )

        self.assertIn("<!-- schedule_resilience_issue: v1 -->", body)
        self.assertIn("<!-- schedule_resilience_target: cs-check -->", body)
        self.assertIn("<!-- schedule_resilience_workflow: cs-check.yml -->", body)

    def test_main_fails_closed_without_repository_confirmation(self) -> None:
        class InconsistentClient:
            writes: list[str] = []

            def workflow_runs(self, *_args, **_kwargs):
                return [
                    run(
                        id=77,
                        created_at=(datetime.now(timezone.utc) - timedelta(hours=1))
                        .isoformat()
                        .replace("+00:00", "Z"),
                    )
                ]

            def repository_workflow_runs(self, *_args, **_kwargs):
                return []

            def rerun_failed_jobs(self, *_args, **_kwargs):
                self.writes.append("rerun")

            def open_or_update_issue(self, *_args, **_kwargs):
                self.writes.append("issue")

            def close_recovered_issues(self, *_args, **_kwargs):
                self.writes.append("close")

        client = InconsistentClient()
        with (
            patch.dict(os.environ, {"GITHUB_TOKEN": "test-token"}, clear=False),
            patch("schedule_resilience_watch.GitHubClient", return_value=client),
            patch("schedule_resilience_watch.TARGETS", (TARGET,)),
            patch("sys.stdout", new_callable=io.StringIO),
        ):
            exit_code = main(["--repo", "owner/repo"])

        self.assertEqual(exit_code, 1)
        self.assertEqual(client.writes, [])

    def test_main_uses_repository_fallback_when_primary_api_fails(self) -> None:
        class FallbackClient:
            writes: list[str] = []

            def workflow_runs(self, *_args, **_kwargs):
                raise RuntimeError("primary unavailable")

            def repository_workflow_runs(self, *_args, **_kwargs):
                return [
                    run(
                        id=88,
                        created_at=(datetime.now(timezone.utc) - timedelta(hours=1))
                        .isoformat()
                        .replace("+00:00", "Z"),
                    )
                ]

            def close_recovered_issues(self, *_args, **_kwargs):
                self.writes.append("close")
                return []

        client = FallbackClient()
        with (
            patch.dict(os.environ, {"GITHUB_TOKEN": "test-token"}, clear=False),
            patch("schedule_resilience_watch.GitHubClient", return_value=client),
            patch("schedule_resilience_watch.TARGETS", (TARGET,)),
            patch("sys.stdout", new_callable=io.StringIO),
        ):
            exit_code = main(["--repo", "owner/repo"])

        self.assertEqual(exit_code, 0)
        self.assertEqual(client.writes, ["close"])

    def test_manual_dispatch_success_after_failed_schedule_recovers_within_window(self) -> None:
        backup = next(target for target in TARGETS if target.key == "supabase-backup-restore")
        failed_schedule = run(
            id=45078347960,
            html_url="https://github.example/runs/45078347960",
            conclusion="failure",
            run_attempt=2,
            created_at=(NOW - timedelta(hours=72)).isoformat().replace("+00:00", "Z"),
        )
        recovered_dispatch = run(
            id=45537802074,
            html_url="https://github.example/runs/45537802074",
            event="workflow_dispatch",
            conclusion="success",
            run_attempt=1,
            created_at=(NOW - timedelta(hours=1)).isoformat().replace("+00:00", "Z"),
        )

        result = evaluate_target(
            backup,
            [failed_schedule],
            NOW,
            max_attempts=2,
            fallback_runs=[recovered_dispatch],
        )

        self.assertEqual(result["action"], "healthy")
        self.assertEqual(result["reason"], "recovered-via-workflow-dispatch")
        self.assertEqual(result["run_id"], 45537802074)
        self.assertEqual(result["url"], "https://github.example/runs/45537802074")
        self.assertEqual(result["superseded_run_id"], 45078347960)

    def test_manual_dispatch_cannot_mask_stale_failed_schedule(self) -> None:
        stale_failed = run(
            id=101,
            conclusion="failure",
            run_attempt=2,
            created_at=(NOW - timedelta(hours=5)).isoformat().replace("+00:00", "Z"),
        )
        recovered_dispatch = run(
            id=102,
            event="workflow_dispatch",
            conclusion="success",
            created_at=(NOW - timedelta(minutes=10)).isoformat().replace("+00:00", "Z"),
        )

        result = evaluate_target(
            TARGET,
            [stale_failed],
            NOW,
            max_attempts=2,
            fallback_runs=[recovered_dispatch],
        )

        self.assertEqual(result["action"], "alert")
        self.assertEqual(result["reason"], "stale-failure")

    def test_manual_dispatch_failure_or_older_success_does_not_recover(self) -> None:
        failed_schedule = run(
            id=201,
            conclusion="failure",
            run_attempt=2,
            created_at=(NOW - timedelta(hours=1)).isoformat().replace("+00:00", "Z"),
        )
        older_success = run(
            id=200,
            event="workflow_dispatch",
            conclusion="success",
            created_at=(NOW - timedelta(hours=2)).isoformat().replace("+00:00", "Z"),
        )
        newer_failed_dispatch = run(
            id=202,
            event="workflow_dispatch",
            conclusion="failure",
            created_at=(NOW - timedelta(minutes=20)).isoformat().replace("+00:00", "Z"),
        )

        older_result = evaluate_target(
            TARGET,
            [failed_schedule],
            NOW,
            max_attempts=2,
            fallback_runs=[older_success],
        )
        newer_failed_result = evaluate_target(
            TARGET,
            [failed_schedule],
            NOW,
            max_attempts=2,
            fallback_runs=[older_success, newer_failed_dispatch],
        )

        self.assertEqual(older_result["action"], "alert")
        self.assertEqual(older_result["reason"], "retry-exhausted")
        self.assertEqual(newer_failed_result["action"], "alert")
        self.assertEqual(newer_failed_result["reason"], "retry-exhausted")

    def test_main_closes_issue_when_manual_dispatch_recovers_failed_schedule(self) -> None:
        now_utc = datetime.now(timezone.utc)
        failed_schedule = run(
            id=301,
            html_url="https://github.example/runs/301",
            conclusion="failure",
            run_attempt=2,
            created_at=(now_utc - timedelta(hours=2)).isoformat().replace("+00:00", "Z"),
        )
        recovered_dispatch = run(
            id=302,
            html_url="https://github.example/runs/302",
            event="workflow_dispatch",
            conclusion="success",
            created_at=(now_utc - timedelta(minutes=15)).isoformat().replace("+00:00", "Z"),
        )

        class DispatchRecoveredClient:
            def __init__(self) -> None:
                self.writes: list[str] = []
                self.closed_results: list[dict] = []

            def workflow_runs(self, *_args, **_kwargs):
                return [failed_schedule]

            def repository_workflow_runs(self, *_args, **kwargs):
                if kwargs.get("event") == "workflow_dispatch":
                    return [recovered_dispatch]
                return [failed_schedule]

            def rerun_failed_jobs(self, *_args, **_kwargs):
                self.writes.append("rerun")

            def open_or_update_issue(self, *_args, **_kwargs):
                self.writes.append("issue")
                return ""

            def close_recovered_issues(self, _target, result, _now):
                self.writes.append("close")
                self.closed_results.append(result)
                return ["https://github.example/issues/6330"]

        client = DispatchRecoveredClient()
        with (
            patch.dict(os.environ, {"GITHUB_TOKEN": "test-token"}, clear=False),
            patch("schedule_resilience_watch.GitHubClient", return_value=client),
            patch("schedule_resilience_watch.TARGETS", (TARGET,)),
            patch("sys.stdout", new_callable=io.StringIO),
        ):
            exit_code = main(["--repo", "owner/repo"])

        self.assertEqual(exit_code, 0)
        self.assertEqual(client.writes, ["close"])
        self.assertEqual(client.closed_results[0]["reason"], "recovered-via-workflow-dispatch")
        self.assertEqual(client.closed_results[0]["url"], "https://github.example/runs/302")

    def test_summary_mentions_actions(self) -> None:
        summary = render_summary(
            [
                {"target": "cs-check", "action": "retry", "reason": "failed-attempt-1", "url": ""},
                {"target": "daily-report", "action": "healthy", "reason": "latest-success", "url": "u"},
            ]
        )
        self.assertIn("Schedule Resilience Watch", summary)
        self.assertIn("failed-attempt-1", summary)
        self.assertIn("[run](u)", summary)


class VerificationDiagnosticsTest(unittest.TestCase):
    def test_real_failure_sites_have_distinct_fixed_codes(self):
        client = GitHubClient("owner/repo", "token")
        with patch.object(client, "request", return_value={"workflow_runs": "secret"}):
            with self.assertRaises(RepositoryRunsInvalid):
                client.repository_workflow_runs("cs-check.yml", event="schedule", created_after=NOW)
        with patch.object(client, "request", return_value={"workflow_runs": [{}] * 100}):
            with self.assertRaises(RepositoryPaginationIncomplete):
                client.repository_workflow_runs("cs-check.yml", event="schedule", created_after=NOW)
        with self.assertRaises(PrimaryLatestUnconfirmed):
            merge_revalidated_runs([run()], [], created_after=NOW - timedelta(days=1))

    def test_artifact_and_summary_keep_codes_without_messages_or_writes(self):
        for error, code in (
            (RepositoryRunsInvalid, "repository-runs-invalid"),
            (RepositoryPaginationIncomplete, "repository-pagination-incomplete"),
            (PrimaryLatestUnconfirmed, "primary-latest-unconfirmed"),
        ):
            with self.subTest(code=code), tempfile.TemporaryDirectory() as directory:
                output = Path(directory) / "report.json"
                summary = Path(directory) / "summary.md"
                with (
                    patch.dict(os.environ, {"GITHUB_TOKEN": "test-token"}),
                    patch("schedule_resilience_watch.TARGETS", (TARGET,)),
                    patch("schedule_resilience_watch.GitHubClient") as factory,
                    patch("sys.stdout", new_callable=io.StringIO),
                ):
                    client = factory.return_value
                    client.workflow_runs.return_value = []
                    client.repository_workflow_runs.side_effect = error("secret-do-not-publish")
                    result = main(["--output", str(output), "--github-step-summary", str(summary)])
                report = json.loads(output.read_text(encoding="utf-8"))
                self.assertEqual(result, 1)
                self.assertEqual(report["results"][0]["verification_error"], code)
                self.assertEqual(report["results"][0]["action"], "observe")
                self.assertIn(code, summary.read_text(encoding="utf-8"))
                self.assertNotIn("secret-do-not-publish", output.read_text(encoding="utf-8") + summary.read_text(encoding="utf-8"))
                client.rerun_failed_jobs.assert_not_called()
                client.open_or_update_issue.assert_not_called()
                client.close_recovered_issues.assert_not_called()
        self.assertEqual(verification_error_code(RuntimeError("secret")), "RuntimeError")


REPO_ROOT = Path(__file__).resolve().parents[1]
WATCH_WORKFLOW_PATH = REPO_ROOT / ".github" / "workflows" / "schedule-resilience-watch.yml"
DIAGNOSTICS_WORKFLOW_PATH = REPO_ROOT / ".github" / "workflows" / "schedule-watch-diagnostics-test.yml"
WATCH_SCRIPT_PATH = REPO_ROOT / "scripts" / "schedule_resilience_watch.py"
EXPECTED_DIAGNOSTICS_FILES = {
    "scripts/schedule_resilience_watch.py",
    "scripts/schedule_resilience_watch_test.py",
    ".github/workflows/schedule-resilience-watch.yml",
    ".github/workflows/schedule-watch-diagnostics-test.yml",
    ".github/workflows/health-monitor.yml",
}
_SHA_PIN_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+@[0-9a-f]{40}$")


def _extract_block(text: str, header_re: str) -> str:
    match = re.search(header_re, text, re.MULTILINE)
    if match is None:
        return ""
    indent = len(match.group(1))
    lines = text[match.end():].splitlines()
    captured: list[str] = []
    for line in lines:
        if line.strip() and not line.lstrip().startswith("#"):
            line_indent = len(line) - len(line.lstrip(" "))
            if line_indent <= indent:
                break
        captured.append(line)
    return "\n".join(captured)


def _extract_sparse_checkout_entries(text: str) -> list[str]:
    block = _extract_block(text, r"^([ ]*)sparse-checkout:\s*\|\s*$")
    entries: list[str] = []
    for line in block.splitlines():
        stripped = line.strip()
        if stripped and not stripped.startswith("#"):
            entries.append(stripped.strip("'\""))
    return entries


def _extract_pr_paths(text: str) -> list[str]:
    on_block = _extract_block(text, r"^()on:\s*$")
    pr_block = _extract_block(on_block, r"^([ ]*)pull_request:\s*$")
    paths_block = _extract_block(pr_block, r"^([ ]*)paths:\s*$")
    entries: list[str] = []
    for line in paths_block.splitlines():
        stripped = line.strip()
        if stripped.startswith("- "):
            entries.append(stripped[2:].strip().strip("'\""))
    return entries


def _extract_run_blocks(text: str) -> list[str]:
    blocks: list[str] = []
    lines = text.splitlines()
    idx = 0
    while idx < len(lines):
        line = lines[idx]
        m = re.match(r"^([ ]*(?:-\s+)?)run:\s*(.*)$", line)
        if not m:
            idx += 1
            continue
        base_indent = len(m.group(1))
        rest = m.group(2).strip()
        if rest in ("|", ">", "|-", ">-", "|+", ">+"):
            idx += 1
            buf: list[str] = []
            while idx < len(lines):
                nxt = lines[idx]
                if nxt.strip() and (len(nxt) - len(nxt.lstrip(" "))) <= base_indent:
                    break
                buf.append(nxt)
                idx += 1
            blocks.append("\n".join(buf))
        else:
            blocks.append(rest)
            idx += 1
    return blocks


def _extract_uses_targets(text: str) -> list[str]:
    targets: list[str] = []
    for match in re.finditer(r"^\s*(?:-\s+)?uses:\s*([^\s#]+)", text, re.MULTILINE):
        targets.append(match.group(1).strip().strip("'\""))
    return targets


class ScheduleResilienceWorkflowContractTests(unittest.TestCase):
    def _read_watch(self) -> str:
        return WATCH_WORKFLOW_PATH.read_text(encoding="utf-8")

    def _read_diagnostics(self) -> str:
        return DIAGNOSTICS_WORKFLOW_PATH.read_text(encoding="utf-8")

    def test_watch_workflow_hardens_checkout_and_limits_sparse_paths(self) -> None:
        text = self._read_watch()
        self.assertRegex(text, r"(?m)^permissions:\s*\{\s*\}\s*$")
        checkout_count = len(re.findall(r"uses:\s*actions/checkout@", text))
        self.assertEqual(checkout_count, 1)
        self.assertEqual(len(re.findall(r"(?m)^\s+persist-credentials:\s*false\s*$", text)), checkout_count)
        self.assertRegex(text, r"(?m)^\s+sparse-checkout-cone-mode:\s*false\s*$")
        self.assertEqual(
            _extract_sparse_checkout_entries(text),
            ["scripts/schedule_resilience_watch.py"],
        )

    def test_watch_workflow_bounds_artifact_retention(self) -> None:
        text = self._read_watch()
        self.assertIn("actions/upload-artifact@", text)
        match = re.search(r"(?m)^\s+retention-days:\s*(\d+)\s*$", text)
        self.assertIsNotNone(match, "retention-days must be set explicitly on upload-artifact")
        days = int(match.group(1))
        self.assertGreaterEqual(days, 1)
        self.assertLessEqual(days, 7)

    def test_watch_workflow_keeps_privileged_job_off_pull_requests(self) -> None:
        text = self._read_watch()
        on_block = _extract_block(text, r"^()on:\s*$")
        self.assertIn("schedule:", on_block)
        self.assertIn("workflow_dispatch:", on_block)
        self.assertIsNone(re.search(r"(?m)^\s+pull_request(?:_target)?:", on_block))

    def test_watch_workflow_avoids_inline_expression_injection(self) -> None:
        for run_block in _extract_run_blocks(self._read_watch()):
            self.assertNotIn("${{", run_block)

    def test_diagnostics_workflow_enforces_least_privilege_and_sparse_checkout(self) -> None:
        text = self._read_diagnostics()
        self.assertRegex(text, r"(?m)^permissions:\s*\{\s*\}\s*$")
        self.assertIsNone(re.search(r"(?m)^\s+[a-z-]+:\s*write\b", text))
        self.assertRegex(text, r"(?m)^\s+contents:\s*read\s*$")
        checkout_count = len(re.findall(r"uses:\s*actions/checkout@", text))
        self.assertEqual(checkout_count, 1)
        self.assertEqual(len(re.findall(r"(?m)^\s+persist-credentials:\s*false\s*$", text)), checkout_count)
        self.assertRegex(text, r"(?m)^\s+sparse-checkout-cone-mode:\s*false\s*$")
        self.assertEqual(set(_extract_sparse_checkout_entries(text)), EXPECTED_DIAGNOSTICS_FILES)

    def test_diagnostics_workflow_monitors_all_dependencies_in_pr_paths(self) -> None:
        text = self._read_diagnostics()
        on_block = _extract_block(text, r"^()on:\s*$")
        self.assertIn("workflow_dispatch:", on_block)
        self.assertEqual(set(_extract_pr_paths(text)), EXPECTED_DIAGNOSTICS_FILES)

    def test_diagnostics_sparse_checkout_covers_all_pr_paths(self) -> None:
        text = self._read_diagnostics()
        self.assertEqual(
            set(_extract_sparse_checkout_entries(text)),
            set(_extract_pr_paths(text)),
        )

    def test_both_workflows_pin_third_party_actions_to_full_sha(self) -> None:
        for label, text in (("watch", self._read_watch()), ("diagnostics", self._read_diagnostics())):
            targets = _extract_uses_targets(text)
            self.assertTrue(targets, f"{label} workflow must declare at least one action")
            for target in targets:
                if target.startswith("./"):
                    continue
                self.assertRegex(target, _SHA_PIN_RE, f"{label} action not pinned to full SHA: {target}")

    def test_both_workflows_define_explicit_concurrency_and_timeouts(self) -> None:
        for label, text in (("watch", self._read_watch()), ("diagnostics", self._read_diagnostics())):
            self.assertRegex(text, r"(?m)^concurrency:\s*$", f"{label} missing concurrency")
            self.assertRegex(text, r"(?m)^\s+timeout-minutes:\s*\d+\s*$", f"{label} missing timeout-minutes")

    def test_watch_script_stays_stdlib_only(self) -> None:
        tree = ast.parse(WATCH_SCRIPT_PATH.read_text(encoding="utf-8"))
        stdlib = set(sys.stdlib_module_names)
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                for alias in node.names:
                    top = alias.name.split(".", 1)[0]
                    self.assertIn(top, stdlib, f"non-stdlib import breaks 1-file sparse checkout: {alias.name}")
            elif isinstance(node, ast.ImportFrom):
                self.assertEqual(node.level, 0, "relative import breaks 1-file sparse checkout")
                if node.module:
                    top = node.module.split(".", 1)[0]
                    self.assertIn(top, stdlib, f"non-stdlib import breaks 1-file sparse checkout: {node.module}")


if __name__ == "__main__":
    unittest.main()
