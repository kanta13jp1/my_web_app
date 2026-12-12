-- 公式ブログの成長ループ用の計測（2026-11-29 利用者承認）
--   1. 一覧での記事カード表示（インプレッション）を blog_post_events に記録できるようにする
--   2. ブログの CTA から登録したユーザーを記事に紐付ける（ブログ経由の売上の算出用）
--   3. 5指標（インプレッション・ページビュー・スキ・コメント・売上）を JST 日単位で返す
-- 生IP・金額の推測値は保存しない。既存テーブルの行は変更しない。

-- ─── 1. インプレッション ─────────────────────────────────────────
ALTER TABLE public.blog_post_events
  DROP CONSTRAINT IF EXISTS blog_post_events_event_check;
ALTER TABLE public.blog_post_events
  ADD CONSTRAINT blog_post_events_event_check
  CHECK (event IN ('view', 'share', 'cta_click', 'impression'));

-- ─── 2. 記事 → 登録ユーザーの紐付け（初回接点のみ） ─────────────
CREATE TABLE IF NOT EXISTS public.blog_post_attributions (
  user_id        uuid        PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  post_id        uuid        NOT NULL REFERENCES public.blog_posts(id) ON DELETE CASCADE,
  cta_clicked_at timestamptz NOT NULL,
  claimed_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS blog_post_attributions_post_idx
  ON public.blog_post_attributions (post_id);
ALTER TABLE public.blog_post_attributions ENABLE ROW LEVEL SECURITY;
-- ポリシーなし = 直接の読み書き不可。紐付けは下の関数からのみ行う。

-- CTA を押した後に新規登録したユーザーだけを、その記事の成果として紐付ける。
-- 既存ユーザーや30日より前のクリックは対象外（後から都合よく付け替えられない）。
CREATE OR REPLACE FUNCTION public.blog_claim_attribution(
  p_post_id uuid,
  p_clicked_at timestamptz
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_created timestamptz;
BEGIN
  IF v_user IS NULL OR p_post_id IS NULL OR p_clicked_at IS NULL THEN
    RETURN false;
  END IF;
  IF p_clicked_at > now() + interval '5 minutes'
     OR p_clicked_at < now() - interval '30 days' THEN
    RETURN false;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.blog_posts p
    WHERE p.id = p_post_id AND p.status = 'posted'
  ) THEN
    RETURN false;
  END IF;
  SELECT u.created_at INTO v_created FROM auth.users u WHERE u.id = v_user;
  IF v_created IS NULL OR v_created < p_clicked_at - interval '5 minutes' THEN
    RETURN false;
  END IF;
  INSERT INTO public.blog_post_attributions (user_id, post_id, cta_clicked_at)
  VALUES (v_user, p_post_id, p_clicked_at)
  ON CONFLICT (user_id) DO NOTHING;
  RETURN FOUND;
END;
$$;
REVOKE ALL ON FUNCTION public.blog_claim_attribution(uuid, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.blog_claim_attribution(uuid, timestamptz) TO authenticated;

-- ─── 3. 5指標の日次集計（JST） ──────────────────────────────────
-- sales_jpy: ブログ経由ユーザーのショップ購入（paid）の実額。
-- paid_conversions: ブログ経由ユーザーのうち、その日に有料プランへ更新された人数。
--   billing_subscriptions は金額を持たないため件数のみ（金額は推測しない）。
CREATE OR REPLACE FUNCTION public.blog_growth_daily(p_day date)
RETURNS TABLE (
  day date,
  impressions bigint,
  page_views bigint,
  likes bigint,
  comments bigint,
  sales_jpy bigint,
  paid_conversions bigint,
  signups bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_from timestamptz := (p_day::timestamp AT TIME ZONE 'Asia/Tokyo');
  v_to timestamptz := ((p_day + 1)::timestamp AT TIME ZONE 'Asia/Tokyo');
BEGIN
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'service_role'
     AND NOT public.blog_is_admin() THEN
    RAISE EXCEPTION 'admin only' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
  SELECT
    p_day,
    (SELECT count(*) FROM public.blog_post_events e
      WHERE e.day_jst = p_day AND e.event = 'impression'),
    (SELECT count(*) FROM public.blog_post_events e
      WHERE e.day_jst = p_day AND e.event = 'view'),
    (SELECT count(*) FROM public.blog_post_likes l
      WHERE l.created_at >= v_from AND l.created_at < v_to),
    (SELECT count(*) FROM public.blog_post_comments c
      WHERE c.status = 'visible' AND c.created_at >= v_from AND c.created_at < v_to),
    (SELECT COALESCE(sum(sp.amount_jpy), 0)::bigint
       FROM public.shop_purchases sp
       JOIN public.blog_post_attributions a ON a.user_id = sp.user_id
      WHERE sp.status = 'paid'
        AND sp.purchased_at >= v_from AND sp.purchased_at < v_to
        AND sp.purchased_at >= a.cta_clicked_at),
    (SELECT count(*) FROM public.billing_subscriptions bs
       JOIN public.blog_post_attributions a ON a.user_id = bs.user_id
      WHERE bs.tier <> 'free'
        AND bs.status IN ('active', 'trialing')
        AND bs.updated_at >= v_from AND bs.updated_at < v_to),
    (SELECT count(*) FROM public.blog_post_attributions a
      WHERE a.claimed_at >= v_from AND a.claimed_at < v_to);
END;
$$;
REVOKE ALL ON FUNCTION public.blog_growth_daily(date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.blog_growth_daily(date) TO authenticated, service_role;

-- ─── 定期集計（GitHub Actions の service role）からも解析関数を呼べるようにする ──
CREATE OR REPLACE FUNCTION public.blog_is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(auth.jwt() ->> 'role', '') = 'service_role'
    OR EXISTS (
      SELECT 1 FROM public.user_profiles up
      WHERE up.user_id = auth.uid() AND up.is_admin = true
    );
$$;
REVOKE ALL ON FUNCTION public.blog_is_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.blog_is_admin() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.blog_analytics_daily(integer) TO service_role;

-- 記事別の解析にインプレッションを追加（戻り値の型が変わるため作り直す）。
DROP FUNCTION IF EXISTS public.blog_analytics_posts(integer);
CREATE OR REPLACE FUNCTION public.blog_analytics_posts(p_days integer DEFAULT 7)
RETURNS TABLE (
  post_id uuid,
  title text,
  posted_at timestamptz,
  views bigint,
  impressions bigint,
  likes bigint,
  comments bigint,
  bookmarks bigint,
  shares bigint,
  cta_clicks bigint,
  top_referrer text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_days integer := LEAST(GREATEST(COALESCE(p_days, 7), 1), 365);
  v_from date := (timezone('Asia/Tokyo', now()))::date - (v_days - 1);
  v_from_ts timestamptz := (v_from::timestamp AT TIME ZONE 'Asia/Tokyo');
BEGIN
  IF NOT public.blog_is_admin() THEN
    RAISE EXCEPTION 'admin only' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
  SELECT
    p.id,
    p.title,
    p.posted_at,
    (SELECT count(*) FROM public.blog_post_events e
      WHERE e.post_id = p.id AND e.event = 'view' AND e.day_jst >= v_from),
    (SELECT count(*) FROM public.blog_post_events e
      WHERE e.post_id = p.id AND e.event = 'impression' AND e.day_jst >= v_from),
    (SELECT count(*) FROM public.blog_post_likes l
      WHERE l.post_id = p.id AND l.created_at >= v_from_ts),
    (SELECT count(*) FROM public.blog_post_comments c
      WHERE c.post_id = p.id AND c.created_at >= v_from_ts),
    (SELECT count(*) FROM public.blog_post_bookmarks b
      WHERE b.post_id = p.id AND b.created_at >= v_from_ts),
    (SELECT count(*) FROM public.blog_post_events e
      WHERE e.post_id = p.id AND e.event = 'share' AND e.day_jst >= v_from),
    (SELECT count(*) FROM public.blog_post_events e
      WHERE e.post_id = p.id AND e.event = 'cta_click' AND e.day_jst >= v_from),
    (SELECT e.referrer_host FROM public.blog_post_events e
      WHERE e.post_id = p.id AND e.event = 'view' AND e.day_jst >= v_from
        AND e.referrer_host <> ''
      GROUP BY e.referrer_host ORDER BY count(*) DESC, e.referrer_host LIMIT 1)
  FROM public.blog_posts p
  WHERE p.status = 'posted'
  ORDER BY p.posted_at DESC NULLS LAST
  LIMIT 200;
END;
$$;
REVOKE ALL ON FUNCTION public.blog_analytics_posts(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.blog_analytics_posts(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.blog_analytics_posts(integer) TO service_role;
