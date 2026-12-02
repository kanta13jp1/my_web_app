---
title: "Preventing Double Counting When One Cross-Posted Report Touches Three Platforms"
tags: architecture,testing,automation,programming
published: false
---

## Why cross-posting corrupts daily quota metrics

Maintaining parallel publishing tracks across an owned blog, a long-form newsletter platform, and social feeds works well until you launch an overarching digest track. Whenever you publish one primary status report on your own domain and syndicate adapted summaries to external channels, naive per-platform counters inflate automatically. One piece of work ends up crediting three separate quotas on the same day. Within a week, daily streak dashboards show green while original content output quietly stalls.

Relying on manual adjustments or fuzzy title matching breaks down quickly because each platform reformats headlines, truncates URLs, or alters timestamps across time zones. Instead, the aggregation script itself needs an explicit, deterministic exclusion contract tied directly to canonical release logs.

## Derive exclusion IDs from a single release log

Start by giving the cross-cutting digest track its own structured release log containing canonical URLs for every primary post and every syndicated link. When your daily watcher evaluates the digest track, it reads only that log and credits the digest quota once per event. When the exact same watcher evaluates standard tracks such as your owned blog, external writing platforms, or microblog feeds, it first builds an exclusion set of normalized UUIDs, post slugs, and status IDs extracted from the digest log.

Filter each platform feed by exact identifier before counting today's posts rather than subtracting counts at the end. Subtracting totals fails whenever a post falls across a midnight UTC/JST boundary or when platform APIs paginate differently, whereas pre-count ID filtering remains idempotent across runs. Always back the exclusion function with unit tests simulating simultaneous live items across all three surfaces: verify the digest track reports one completed item while every standard track holds cleanly at zero until original work ships.
