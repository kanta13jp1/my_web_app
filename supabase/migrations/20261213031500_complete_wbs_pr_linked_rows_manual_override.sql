-- WBS cleanup (owner-delegated decision, 2026-12-13): three WBS rows carry
-- merged PR numbers (#2457 / #2458 / #2459) in github_issue_number. Because
-- the numbers are PRs, not Issues, github_issue_state never becomes CLOSED
-- and the Issue #4956 completion guard
-- (wbs_open_github_issue_completion_guard) blocks these rows permanently
-- despite the work being merged. Close them with an explicit manual
-- override, following the precedent of
-- 20260502193500_complete_bypass_rules_manual_review.sql.
--
-- Apply via the normal migration/deploy pipeline, or run directly with the
-- service role. Verified merge evidence (GitHub API, 2026-12-13):
--   PR #2457 merged 2026-05-15T22:50:01Z
--   PR #2458 merged 2026-05-15T23:12:35Z
--   PR #2459 merged 2026-05-16T00:07:21Z

UPDATE public.wbs_tasks
SET
  status = 'completed',
  progress = 100,
  ai_review_status = 'manual_override',
  ai_review_notes = concat_ws(
    E'\n\n',
    nullif(ai_review_notes, ''),
    'Manual override (owner-delegated WBS cleanup decision, 2026-12-13): linked number is PR #2457, MERGED 2026-05-15T22:50:01Z (verified via GitHub API). A PR number never yields github_issue_state=CLOSED, so the Issue #4956 guard blocks this row permanently; the merged PR is the completion evidence.'
  ),
  ai_reviewed_at = now(),
  updated_at = now()
WHERE id = 'b7aaed6a-26dc-4696-aee5-4ffbb95c8900'
  AND COALESCE(status, '') <> 'completed';

UPDATE public.wbs_tasks
SET
  status = 'completed',
  progress = 100,
  ai_review_status = 'manual_override',
  ai_review_notes = concat_ws(
    E'\n\n',
    nullif(ai_review_notes, ''),
    'Manual override (owner-delegated WBS cleanup decision, 2026-12-13): linked number is PR #2458, MERGED 2026-05-15T23:12:35Z (verified via GitHub API). A PR number never yields github_issue_state=CLOSED, so the Issue #4956 guard blocks this row permanently; the merged PR is the completion evidence.'
  ),
  ai_reviewed_at = now(),
  updated_at = now()
WHERE id = '25ce02f9-2f9e-4a71-ab06-a0f0e54bdc6a'
  AND COALESCE(status, '') <> 'completed';

UPDATE public.wbs_tasks
SET
  status = 'completed',
  progress = 100,
  ai_review_status = 'manual_override',
  ai_review_notes = concat_ws(
    E'\n\n',
    nullif(ai_review_notes, ''),
    'Manual override (owner-delegated WBS cleanup decision, 2026-12-13): linked number is PR #2459, MERGED 2026-05-16T00:07:21Z (verified via GitHub API). A PR number never yields github_issue_state=CLOSED, so the Issue #4956 guard blocks this row permanently; the merged PR is the completion evidence.'
  ),
  ai_reviewed_at = now(),
  updated_at = now()
WHERE id = '19159676-0658-4929-b657-b709d986fffa'
  AND COALESCE(status, '') <> 'completed';
