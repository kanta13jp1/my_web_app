-- Monthly churn for paid billing subscriptions (#6984, split from #6806).
--
-- Definition (docs/CHURN_DEFINITION.md):
--   * Paid subscriber: a public.billing_subscriptions row whose tier is
--     'pro' or 'team' (the same paid set as
--     public.get_billing_paid_conversion_summary()).
--   * Subscribers at start of month M: paid rows created before M and not
--     already canceled before M (status = 'canceled' with updated_at
--     before M means the subscription had already churned earlier).
--   * Churned in month M: subscribers at start of M whose status is
--     'canceled' and whose updated_at (the moment the cancellation was
--     recorded by the Stripe webhook) falls inside M.
--   * Monthly churn rate = churned / subscribers_at_start, or NULL when
--     subscribers_at_start is 0 (the rate is undefined, not 0%).
--   * Months are calendar months in UTC. p_month may be any date inside
--     the target month.
--
-- billing_subscriptions is a current-state table (one row per user), so
-- updated_at is the cancellation-time proxy and a later re-subscription
-- overwrites the canceled state. That limitation is documented in
-- docs/CHURN_DEFINITION.md; it does not change the definition above.
--
-- Admin-only: row-level billing data stays behind RLS. Non-admin callers
-- receive a zeroed row (0 subscribers, 0 churned, NULL rate), mirroring
-- public.get_billing_paid_conversion_summary().

CREATE INDEX IF NOT EXISTS billing_subscriptions_churn_idx
  ON public.billing_subscriptions (tier, status, updated_at);

CREATE OR REPLACE FUNCTION public.get_monthly_churn(p_month date)
RETURNS TABLE (
  month_start date,
  subscribers_at_start integer,
  churned_subscribers integer,
  churn_rate numeric
)
LANGUAGE sql
SECURITY DEFINER
STABLE
SET search_path = public
AS $$
  WITH bounds AS (
    SELECT
      date_trunc('month', p_month)::date AS m_start,
      (date_trunc('month', p_month) + interval '1 month')::date AS m_end
  ),
  admin AS (
    SELECT public.is_user_admin((SELECT auth.uid())) AS ok
  ),
  counted AS (
    SELECT
      COUNT(*) FILTER (
        WHERE bs.created_at < (b.m_start::timestamp AT TIME ZONE 'UTC')
          AND (
            bs.status <> 'canceled'
            OR bs.updated_at >= (b.m_start::timestamp AT TIME ZONE 'UTC')
          )
      )::integer AS at_start,
      COUNT(*) FILTER (
        WHERE bs.created_at < (b.m_start::timestamp AT TIME ZONE 'UTC')
          AND bs.status = 'canceled'
          AND bs.updated_at >= (b.m_start::timestamp AT TIME ZONE 'UTC')
          AND bs.updated_at < (b.m_end::timestamp AT TIME ZONE 'UTC')
      )::integer AS churned
    FROM public.billing_subscriptions bs
    CROSS JOIN bounds b
    WHERE bs.tier IN ('pro', 'team')
  )
  SELECT
    b.m_start AS month_start,
    CASE WHEN a.ok THEN c.at_start ELSE 0 END AS subscribers_at_start,
    CASE WHEN a.ok THEN c.churned ELSE 0 END AS churned_subscribers,
    CASE
      WHEN a.ok AND c.at_start > 0
        THEN c.churned::numeric / c.at_start::numeric
      ELSE NULL
    END AS churn_rate
  FROM bounds b
  CROSS JOIN admin a
  CROSS JOIN counted c;
$$;

REVOKE ALL ON FUNCTION public.get_monthly_churn(date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_monthly_churn(date) TO authenticated;
