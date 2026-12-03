---
title: "Calculating Japanese National Holidays Without External APIs in a 27.7 KB WordPress Plugin"
tags: wordpress,php,seo,opensource
published: false
---

Showing an accurate **"Open Now" / "Closed"** badge for Japanese shops, clinics, and restaurants is trickier than standard weekday schedules look. You need to handle national holidays, substitute holidays (*furikae kyūjitsu*), citizen's holidays (*kokumin no kyūjitsu*), Nth-weekday closures (e.g., closed 2nd and 4th Wednesdays), split lunch/dinner shifts, last-order cutoffs, and cached pages.

We built and open-sourced **[open-now-japan](https://github.com/kanta13jp1/open-now-japan)** so WordPress sites can evaluate all of these rules locally with zero external runtime API calls.

## Key Engineering Choices

1. **Primary Data + Statutory Fallback (`includes/class-onj-holidays.php`)**:
   - Embeds all **55 official dates (2025–2027)** verified against Japan's Cabinet Office `syukujitsu.csv`, including edge cases like `2026-05-06` (substitute), `2026-09-22` (citizen's holiday), and `2027-03-22` (substitute).
   - Automatically calculates 2028+ national holidays in pure PHP (fixed holidays, Happy Monday, Vernal/Autumnal Equinox approximation, substitute holidays, and citizen's holidays).
2. **Deterministic Precedence (`includes/class-onj-evaluator.php`)**:
   Special date/range overrides > national holidays > Nth-weekday closures > regular weekly two-shift schedule with last-order cutoff.
3. **Structured Data & Cache Safety**:
   - Emits `LocalBusiness` JSON-LD (8 subtypes) with `openingHoursSpecification` and 60-day `specialOpeningHoursSpecification` (`includes/class-onj-jsonld.php`).
   - Ships `view.js` (`Intl.DateTimeFormat` in `Asia/Tokyo`) so statically cached pages re-evaluate the live badge client-side without stale state.

## Verified Test & Archive Footprint

- **CI ([Run 46825545722](https://github.com/kanta13jp1/open-now-japan/actions/runs/46825545722))**: `php-lint-and-test` (**20/20 assertions passed, 0 failures** matching Cabinet Office CSV), `build-and-lint`, and `plugin-check` all passed.
- **WordPress Playground Check**: Verified live `Open Now` badge rendering, special-date notice, weekly table highlight, `LocalBusiness` JSON-LD output, and `0` console/network errors.
- **Distribution ZIP**: `open-now-japan.zip` is **27,771 bytes** (20 entries).

Repository: https://github.com/kanta13jp1/open-now-japan

If you maintain local-business sites on WordPress, how do you currently keep special holiday hours and `LocalBusiness` JSON-LD in sync?
