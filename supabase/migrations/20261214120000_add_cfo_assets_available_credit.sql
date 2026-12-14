-- Add display-only available credit (利用可能額) to cfo_assets observations.
--
-- available_credit is the credit line still usable on the account at the
-- time the balance was recorded (e.g. a card loan's 利用可能額). It is
-- ancillary display information only: it is never summed into total
-- assets, total liabilities, or net worth, which are computed from
-- `amount` alone. Accounts that share one credit frame (e.g. Acom
-- shopping / card loan) record the same shared value on each account;
-- consumers display it per account and never aggregate it.

ALTER TABLE public.cfo_assets
  ADD COLUMN IF NOT EXISTS available_credit numeric;

COMMENT ON COLUMN public.cfo_assets.available_credit IS
  'Display-only available credit (利用可能額) observed together with the balance. Never included in asset/liability/net-worth totals.';

-- The bounded history RPC must project the new column so the asset page
-- can show the latest available credit per account. Changing the return
-- type requires dropping the previous function first.
DROP FUNCTION IF EXISTS public.asset_management_recent_cfo_assets(integer);

CREATE FUNCTION public.asset_management_recent_cfo_assets(
  p_lookback_days integer DEFAULT 400
)
RETURNS TABLE (
  id bigint,
  title text,
  amount numeric,
  created_at timestamp with time zone,
  available_credit numeric
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  WITH cutoff AS (
    SELECT now() - make_interval(
      days => LEAST(GREATEST(COALESCE(p_lookback_days, 400), 1), 3650)
    ) AS value
  ),
  recent_rows AS (
    SELECT
      asset.id,
      asset.title,
      asset.amount,
      asset.created_at,
      asset.available_credit
    FROM public.cfo_assets AS asset
    CROSS JOIN cutoff
    WHERE asset.user_id = auth.uid()
      AND asset.created_at >= cutoff.value
  ),
  account_anchors AS (
    SELECT DISTINCT ON (asset.title)
      asset.id,
      asset.title,
      asset.amount,
      asset.created_at,
      asset.available_credit
    FROM public.cfo_assets AS asset
    CROSS JOIN cutoff
    WHERE asset.user_id = auth.uid()
      AND asset.created_at < cutoff.value
    ORDER BY
      asset.title,
      asset.created_at DESC NULLS LAST,
      asset.id DESC
  )
  SELECT
    result_rows.id,
    result_rows.title,
    result_rows.amount,
    result_rows.created_at,
    result_rows.available_credit
  FROM (
    SELECT * FROM recent_rows
    UNION ALL
    SELECT * FROM account_anchors
  ) AS result_rows
  ORDER BY
    result_rows.created_at ASC,
    result_rows.title ASC,
    result_rows.id ASC;
$function$;

REVOKE ALL ON FUNCTION public.asset_management_recent_cfo_assets(integer)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.asset_management_recent_cfo_assets(integer)
TO authenticated;

COMMENT ON FUNCTION public.asset_management_recent_cfo_assets(integer) IS
  'Returns projected cfo_assets rows (including display-only available_credit) for a bounded chart window plus one pre-window anchor per account.';
