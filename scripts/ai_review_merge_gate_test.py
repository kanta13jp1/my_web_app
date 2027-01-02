#!/usr/bin/env python3
"""Offline, deterministic tests of the read-only review evidence bridge."""
import copy
import io
import json
import unittest
import zipfile
from unittest import mock

import ai_review_merge_gate as gate


class WaitSecondsTest(unittest.TestCase):
    def test_default_wait(self):
        with mock.patch.object(gate.os, 'environ', {}):
            self.assertEqual(gate.wait_seconds(), 180)

    def test_valid_wait(self):
        for seconds in (1, 42, 3600):
            env = {'AI_REVIEW_GATE_WAIT_SECONDS': str(seconds)}
            with self.subTest(seconds=seconds), mock.patch.object(gate.os, 'environ', env):
                self.assertEqual(gate.wait_seconds(), seconds)

    def test_invalid_wait_fails_closed(self):
        for raw in ('', 'abc', '1.5', '0', '-1', '3601'):
            env = {'AI_REVIEW_GATE_WAIT_SECONDS': raw}
            with self.subTest(raw=raw), mock.patch.object(gate.os, 'environ', env):
                with self.assertRaisesRegex(ValueError, 'AI_REVIEW_GATE_WAIT_SECONDS'):
                    gate.wait_seconds()

    def test_short_wait_stops_before_another_poll(self):
        env = {'GITHUB_REPOSITORY': 'owner/repo', 'AI_REVIEW_GATE_WAIT_SECONDS': '2'}
        argv = ['gate', '--pr', '42', '--head', 'a'*40, '--base', 'b'*40]
        with mock.patch.object(gate.os, 'environ', env), mock.patch('sys.argv', argv), \
                mock.patch.object(gate, 'time') as clock, \
                mock.patch.object(gate, 'observe', side_effect=gate.PendingReview('pending')) as poll, \
                mock.patch('builtins.print'):
            clock.monotonic.side_effect = [0, 0, 0.5, 2]
            with self.assertRaisesRegex(ValueError, 'Timed out without verified AI review approval'):
                gate.main()
            clock.sleep.assert_called_once_with(1.5)
            poll.assert_called_once()


class ReviewMergeGateTest(unittest.TestCase):
    def setUp(self):
        self.expected = dict(repository='owner/repo', pr=42, head='a'*40, base='b'*40)
        self.root = 'repos/owner/repo'
        self.check = dict(id=7, name=gate.CHECK, external_id='ai-review:42:'+'b'*40+':'+'a'*40,
                          head_sha='a'*40, app={'id': 15368}, status='completed', conclusion='success',
                          output={'summary': '[Machine evidence and run](https://github.com/owner/repo/actions/runs/9)'})
        self.run = dict(id=9, run_attempt=1, workflow_id=12, path=gate.WORKFLOW,
                        repository={'full_name': 'owner/repo'}, event='workflow_dispatch',
                        status='completed', conclusion='success')
        self.evidence = dict(self.expected, workflow_sha='b'*40, run_id='9', run_attempt='1',
                             check_id=7, status='approved', complete_diff=True,
                             response_id='real-provider-response', input_sha256='c'*64,
                             review=dict(verdict='approve', head='a'*40, base='b'*40,
                                         input_sha256='c'*64, findings=[]))
        self.artifact = dict(id=10, name='ai-review-9-1', expired=False, size_in_bytes=1000)
        self.data = {
            self.root+'/pulls/42': dict(state='open', draft=False,
                                       head={'sha': 'a'*40}, base={'ref': 'main', 'sha': 'b'*40}),
            self.root+'/commits/'+'a'*40+'/check-runs?per_page=100&page=1': {'check_runs': [self.check]},
            self.root+'/actions/runs/9': self.run,
            self.root+'/actions/workflows/claude-agent-review.yml': {'id': 12},
            self.root+'/actions/runs/9/artifacts?per_page=100': {'artifacts': [self.artifact]},
        }

    def archive(self, evidence=None, filename='evidence.json'):
        result = io.BytesIO()
        with zipfile.ZipFile(result, 'w', zipfile.ZIP_DEFLATED) as archive:
            archive.writestr(filename, json.dumps(self.evidence if evidence is None else evidence))
        return result.getvalue()

    def observe(self):
        return gate.observe(self.expected, lambda path: copy.deepcopy(self.data[path]),
                            lambda path: self.archive())

    def test_complete_actual_trusted_approval(self):
        self.assertEqual(self.observe(), '9')

    def test_stale_or_unready_pr_is_not_approved(self):
        pr = self.data[self.root+'/pulls/42']
        for key, value in [('state', 'closed'), ('draft', True), ('head', {'sha': 'd'*40}),
                           ('base', {'ref': 'main', 'sha': 'd'*40})]:
            original = copy.deepcopy(pr)
            with self.subTest(key=key), self.assertRaises(ValueError):
                pr[key] = value
                self.observe()
            pr.clear()
            pr.update(original)

    def test_wrong_app_binding_or_own_workflow_check_cannot_approve(self):
        for key, value in [('app', {'id': 1}), ('external_id', None), ('head_sha', 'd'*40)]:
            with self.subTest(key=key):
                original = self.check[key]
                self.check[key] = value
                with self.assertRaises(gate.PendingReview):
                    self.observe()
                self.check[key] = original

    def test_pending_is_distinct_from_rejection(self):
        self.check['status'] = 'in_progress'
        with self.assertRaises(gate.PendingReview):
            self.observe()
        self.check.update(status='completed', conclusion='failure')
        with self.assertRaises(ValueError):
            self.observe()

    def test_newest_bound_review_wins(self):
        earlier = copy.deepcopy(self.check)
        earlier['id'] = 6
        self.check['conclusion'] = 'failure'
        self.data[self.root+'/commits/'+'a'*40+'/check-runs?per_page=100&page=1']['check_runs'].append(earlier)
        with self.assertRaises(ValueError):
            self.observe()

    def test_untrusted_or_failed_workflow_cannot_approve(self):
        for key, value in [('workflow_id', 99), ('path', 'other.yml'), ('event', 'pull_request'),
                           ('repository', {'full_name': 'attacker/repo'}), ('conclusion', 'failure')]:
            with self.subTest(key=key):
                original = self.run[key]
                self.run[key] = value
                with self.assertRaises(ValueError):
                    self.observe()
                self.run[key] = original

    def test_running_workflow_waits_for_artifact(self):
        self.run['status'] = 'in_progress'
        with self.assertRaises(gate.PendingReview):
            self.observe()

    def test_missing_duplicate_expired_wrong_attempt_or_oversized_artifact(self):
        key = self.root+'/actions/runs/9/artifacts?per_page=100'
        for artifacts in [[], [self.artifact, self.artifact], [dict(self.artifact, expired=True)],
                          [dict(self.artifact, name='ai-review-9-2')],
                          [dict(self.artifact, size_in_bytes=gate.LIMIT+1)]]:
            with self.subTest(artifacts=artifacts), self.assertRaises(ValueError):
                self.data[key]['artifacts'] = artifacts
                self.observe()

    def test_evidence_bindings_are_all_required(self):
        for key, value in [('repository', 'other/repo'), ('pr', 43), ('head', 'd'*40),
                           ('base', 'd'*40), ('workflow_sha', 'd'*40), ('run_id', '8'),
                           ('run_attempt', '2'), ('check_id', 8), ('status', 'failed'),
                           ('complete_diff', False), ('response_id', ''), ('input_sha256', '')]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                evidence = copy.deepcopy(self.evidence)
                evidence[key] = value
                gate.verify_evidence(evidence, self.expected, self.check, self.run)

    def newer_main_source(self, since_base='ahead', on_main='ahead', base_sha=None, main_base=None):
        source = 'e'*40
        self.evidence['workflow_sha'] = source
        self.data[self.root+'/compare/'+'b'*40+'...'+source+'?per_page=1'] = dict(
            status=since_base, base_commit={'sha': base_sha or 'b'*40})
        self.data[self.root+'/compare/'+source+'...main?per_page=1'] = dict(
            status=on_main, base_commit={'sha': main_base or source})

    def test_review_from_newer_main_commit_is_accepted(self):
        # pull_request_target runs the newest main workflow even when the PR
        # event still records an older base SHA.
        self.newer_main_source()
        self.assertEqual(self.observe(), '9')

    def test_review_source_off_main_or_older_than_base_is_rejected(self):
        for kwargs in [dict(since_base='behind'), dict(since_base='diverged'),
                       dict(on_main='behind'), dict(on_main='diverged'),
                       dict(base_sha='d'*40), dict(main_base='d'*40)]:
            with self.subTest(**kwargs), self.assertRaises(ValueError):
                self.newer_main_source(**kwargs)
                self.observe()

    def test_malformed_review_source_is_rejected_without_lookup(self):
        lookups = []
        check = gate.trusted_source(lambda path: lookups.append(path) or {}, self.expected)
        for source in (None, '', 'main', 'E'*40, 'e'*39):
            self.assertFalse(check(source))
        self.assertEqual(lookups, [])

    def test_provider_rejection_mismatch_and_blocking_findings_fail(self):
        for key, value in [('verdict', 'changes_requested'), ('head', 'd'*40),
                           ('base', 'd'*40), ('input_sha256', 'd'*64),
                           ('findings', [{'blocking': True}])]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                evidence = copy.deepcopy(self.evidence)
                evidence['review'][key] = value
                gate.verify_evidence(evidence, self.expected, self.check, self.run)

    def test_archive_paths_and_zip_bombs_are_rejected_without_extraction(self):
        with self.assertRaises(ValueError):
            gate.evidence_from_zip(self.archive(filename='../evidence.json'))
        with self.assertRaises(ValueError):
            gate.evidence_from_zip(self.archive({'padding': 'x'*(gate.LIMIT+1)}))
        with self.assertRaises(ValueError):
            gate.evidence_from_zip(b'x'*(gate.LIMIT+1))

    def test_real_evidence_round_trip(self):
        self.assertEqual(gate.evidence_from_zip(self.archive()), self.evidence)


if __name__ == '__main__':
    unittest.main()
