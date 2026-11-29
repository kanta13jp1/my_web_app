---
title: "Claude Code Schedule Supabase Edge Functions で技術ブログを毎日自動生成・Qiita/dev.to に自動投稿する仕組みを作った"
tags: [testing, devto, automation]
published: false
---

# Claude Code Schedule Supabase Edge Functions で技術ブログを毎日自動生成・Qiita/dev.to に自動投稿する仕組みを作った

## Purpose of this fixture

This file is a test fixture for the dev.to duplicate publish guard added in PR #6515. It reuses the exact title of an article that is already live on dev.to (article id 3486908, published in April 2026). The blog-publish workflow is dispatched once with this file as draft_path_en. The expected result is that schedule-hub reads every article on the account, including unpublished ones, finds the same normalized title, and refuses to call POST /articles. The workflow then fails with the error code devto_duplicate and prints the existing article id and URL.

## Why the fixture lives outside docs/blog-drafts

The scheduled publisher and the batch publisher only scan docs/blog-drafts. Keeping the fixture under test/fixtures means no automation will pick it up on its own. The pre-publish quality gate compares titles against docs/blog-drafts, so a title that already exists there would be stopped before the Edge Function is reached. The chosen title exists on dev.to but not in the drafts folder, which lets the test reach the Edge Function guard itself.

## What success looks like

The workflow run ends in failure on purpose. The Step 4 log shows the devto_duplicate error with matched_by set to title, the article list on dev.to has the same number of entries before and after the run, and no draft file is rewritten to published true. If an article were created anyway, it must be unpublished at once and the guard must be fixed before any further dispatch.

## Cleanup

After the single verification run, this fixture and its Japanese counterpart are removed from main in a follow-up pull request so that nobody dispatches it again by mistake.

## How the guard decides

The guard asks dev.to for the account's full article list through the authenticated endpoint that includes drafts and unpublished posts. It reads every page until a short page arrives, then removes repeated rows by article id, because the list endpoint can return the same article on two neighbouring pages. Titles are compared after Unicode normalization, case folding, quote trimming and whitespace collapsing. When the Edge Function also knows the canonical URL of the post, that URL is compared as well, so an edited title cannot slip past the check. If the list cannot be read, for example because of a rate limit or an unexpected response shape, the guard refuses to publish rather than guessing.

## Side effects of the test run

The workflow still records one row through blog.create before the publish step, as every dispatch does. That row stays in draft state because no platform URL comes back. The draft files are not marked as published, and no pull request is opened by the status step, since that step only runs after a successful publish.
