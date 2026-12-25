-- Cohort retention for paid billing subscriptions (#6985, split from #6806).
--
-- Definition (docs/COHORT_RETENTION.md):
--   * Cohort month C: the UTC calendar month in which a paid subscriber
--     (public.billing_subscriptions row with tier 'pro' or 'team', the same
--     paid set as public.get_monthly_churn(date)) was created.
--   * cohort_size: paid rows created inside C.
--   * retained_subscribers at month offset k (k = 0..p_max_months):
--     cohort members who had not churned by the end of month C + k, i.e.
--     status <> 'canceled', or the cancellation was recorded
--     (updated_at) at or after the start of month C + k + 1.
--   * retention_rate = retained_subscribers / cohort_size, or NULL when
--     cohort_size is 0 (undefined, not 0%).
--   * p_cohort_month may be any date inside the cohort month.
--     p_max_months is clamped to 0..36.
--
-- billing_subscriptions is a current-state table (one row per user), so
-- updated_at is the cancellation-time proxy and a later re-subscription
-- overwrites the canceled state. That limitation is documented in
-- docs/COHORT_RETENTION.md; it does not change the definition above.
--
-- Admin-only: row-level billing data stays behind RLS. Non-admin callers
-- receive zeroed rows (0 cohort, 0 retained, NULL rate), mirroring
-- public.get_monthly_churn(date).

CREATE OR REPLACE FUNCTION public.get_cohort_retention(
  p_cohort_month date,
  p_max_months integer DEFAULT 12
)
RETURNS TABLE (
  cohort_month date,
  cohort_size integer,
  month_offset integer,
  retained_subscribers integer,
  retention_rate numeric
)
LANGUAGE sql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
  WITH bounds AS (
    SELECT
      date_trunc('month', p_cohort_month)::date AS c_start,
      (date_trunc('month', p_cohort_month) + interval '1 month')::date
        AS c_end,
      LEAST(GREATEST(COALESCE(p_max_months, 12), 0), 36) AS max_k
  ),
  admin AS (
    SELECT public.is_user_admin((SELECT auth.uid())) AS ok
  ),
  cohort AS (
    SELECT bs.status, bs.updated_at
    FROM public.billing_subscriptions bs
    CROSS JOIN bounds b
    WHERE bs.tier IN ('pro', 'team')
      AND bs.created_at >= (b.c_start::timestamp AT TIME ZONE 'UTC')
      AND bs.created_at < (b.c_end::timestamp AT TIME ZONE 'UTC')
  ),
  sized AS (
    SELECT COUNT(*)::integer AS cohort_size FROM cohort
  )
  SELECT
    b.c_start AS cohort_month,
    CASE WHEN a.ok THEN s.cohort_size ELSE 0 END AS cohort_size,
    k.month_offset,
    CASE
      WHEN a.ok THEN (
        SELECT COUNT(*)::integer
        FROM cohort c
        WHERE c.status <> 'canceled'
          OR c.updated_at >= (
            (b.c_start + ((k.month_offset + 1) || ' months')::interval)
              ::timestamp AT TIME ZONE 'UTC'
          )
      )
      ELSE 0
    END AS retained_subscribers,
    CASE
      WHEN a.ok AND s.cohort_size > 0 THEN (
        SELECT COUNT(*)::numeric
        FROM cohort c
        WHERE c.status <> 'canceled'
          OR c.updated_at >= (
            (b.c_start + ((k.month_offset + 1) || ' months')::interval)
              ::timestamp AT TIME ZONE 'UTC'
          )
      ) / s.cohort_size::numeric
      ELSE NULL
    END AS retention_rate
  FROM bounds b
  CROSS JOIN admin a
  CROSS JOIN sized s
  CROSS JOIN LATERAL generate_series(0, b.max_k) AS k(month_offset)
  ORDER BY k.month_offset;
$$;

REVOKE ALL ON FUNCTION public.get_cohort_retention(date, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_cohort_retention(date, integer)
  TO authenticated;
