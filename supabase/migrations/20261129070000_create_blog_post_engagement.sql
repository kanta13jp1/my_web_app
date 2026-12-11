-- 自社公開ブログ (blog_posts status='posted') の読者エンゲージメント
--   blog_post_likes      : いいね（ログイン不要・IPハッシュで1人1回）。書き込みは core-hub(service role) のみ
--   blog_post_bookmarks  : 保存（ログイン必須・本人のみ）
--   blog_post_comments   : コメント（ログイン必須・公開・本人削除可・管理者が非表示化）
--   blog_post_events     : 閲覧/シェア/CTAクリック（IPハッシュ×JST日でユニーク）。書き込みは core-hub のみ
-- 生IPは保存しない。既存テーブル（blog_posts / blog_engagement 等）は変更しない。

-- ─── likes ──────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.blog_post_likes (
  post_id     uuid        NOT NULL REFERENCES public.blog_posts(id) ON DELETE CASCADE,
  ip_hash     text        NOT NULL CHECK (char_length(ip_hash) BETWEEN 16 AND 128),
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, ip_hash)
);
ALTER TABLE public.blog_post_likes ENABLE ROW LEVEL SECURITY;
-- ポリシーなし = anon / authenticated から直接読み書き不可（service role のみ）

-- ─── bookmarks ──────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.blog_post_bookmarks (
  user_id     uuid        NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  post_id     uuid        NOT NULL REFERENCES public.blog_posts(id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, post_id)
);
CREATE INDEX IF NOT EXISTS blog_post_bookmarks_post_idx
  ON public.blog_post_bookmarks (post_id);
ALTER TABLE public.blog_post_bookmarks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS blog_post_bookmarks_select_own ON public.blog_post_bookmarks;
CREATE POLICY blog_post_bookmarks_select_own ON public.blog_post_bookmarks
  FOR SELECT TO authenticated USING (user_id = auth.uid());

DROP POLICY IF EXISTS blog_post_bookmarks_insert_own ON public.blog_post_bookmarks;
CREATE POLICY blog_post_bookmarks_insert_own ON public.blog_post_bookmarks
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.blog_posts p
      WHERE p.id = post_id AND p.status = 'posted'
    )
  );

DROP POLICY IF EXISTS blog_post_bookmarks_delete_own ON public.blog_post_bookmarks;
CREATE POLICY blog_post_bookmarks_delete_own ON public.blog_post_bookmarks
  FOR DELETE TO authenticated USING (user_id = auth.uid());

-- ─── comments ───────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.blog_post_comments (
  id           uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  post_id      uuid        NOT NULL REFERENCES public.blog_posts(id) ON DELETE CASCADE,
  user_id      uuid        NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id) ON DELETE CASCADE,
  author_name  text        NOT NULL DEFAULT 'ユーザー',
  body         text        NOT NULL CHECK (char_length(btrim(body)) BETWEEN 1 AND 500),
  status       text        NOT NULL DEFAULT 'visible' CHECK (status IN ('visible', 'hidden')),
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS blog_post_comments_post_idx
  ON public.blog_post_comments (post_id, created_at DESC);
ALTER TABLE public.blog_post_comments ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.blog_is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_profiles up
    WHERE up.user_id = auth.uid() AND up.is_admin = true
  );
$$;
REVOKE ALL ON FUNCTION public.blog_is_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.blog_is_admin() TO authenticated;

-- 表示名・投稿者・状態はサーバー側で確定させ、なりすましや非表示の回避を防ぐ。
CREATE OR REPLACE FUNCTION public.blog_post_comments_before_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  NEW.user_id := auth.uid();
  NEW.status := 'visible';
  NEW.created_at := now();
  NEW.body := btrim(NEW.body);
  SELECT COALESCE(NULLIF(btrim(up.display_name), ''), 'ユーザー')
    INTO NEW.author_name
    FROM public.user_profiles up
   WHERE up.user_id = auth.uid();
  NEW.author_name := left(COALESCE(NEW.author_name, 'ユーザー'), 40);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS blog_post_comments_before_insert ON public.blog_post_comments;
CREATE TRIGGER blog_post_comments_before_insert
  BEFORE INSERT ON public.blog_post_comments
  FOR EACH ROW EXECUTE FUNCTION public.blog_post_comments_before_insert();

DROP POLICY IF EXISTS blog_post_comments_select ON public.blog_post_comments;
CREATE POLICY blog_post_comments_select ON public.blog_post_comments
  FOR SELECT TO anon, authenticated
  USING (
    (status = 'visible' AND EXISTS (
      SELECT 1 FROM public.blog_posts p
      WHERE p.id = post_id AND p.status = 'posted'
    ))
    OR user_id = auth.uid()
    OR public.blog_is_admin()
  );

DROP POLICY IF EXISTS blog_post_comments_insert_own ON public.blog_post_comments;
CREATE POLICY blog_post_comments_insert_own ON public.blog_post_comments
  FOR INSERT TO authenticated
  WITH CHECK (
    auth.uid() IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.blog_posts p
      WHERE p.id = post_id AND p.status = 'posted'
    )
  );

DROP POLICY IF EXISTS blog_post_comments_delete ON public.blog_post_comments;
CREATE POLICY blog_post_comments_delete ON public.blog_post_comments
  FOR DELETE TO authenticated
  USING (user_id = auth.uid() OR public.blog_is_admin());

DROP POLICY IF EXISTS blog_post_comments_update_admin ON public.blog_post_comments;
CREATE POLICY blog_post_comments_update_admin ON public.blog_post_comments
  FOR UPDATE TO authenticated
  USING (public.blog_is_admin())
  WITH CHECK (public.blog_is_admin());

-- ─── events (view / share / cta_click) ─────────────────────────
CREATE TABLE IF NOT EXISTS public.blog_post_events (
  id             bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  post_id        uuid        NOT NULL REFERENCES public.blog_posts(id) ON DELETE CASCADE,
  event          text        NOT NULL CHECK (event IN ('view', 'share', 'cta_click')),
  channel        text        NOT NULL DEFAULT '' CHECK (char_length(channel) <= 32),
  ip_hash        text        NOT NULL CHECK (char_length(ip_hash) BETWEEN 16 AND 128),
  day_jst        date        NOT NULL DEFAULT (timezone('Asia/Tokyo', now()))::date,
  referrer_host  text        NOT NULL DEFAULT '' CHECK (char_length(referrer_host) <= 255),
  created_at     timestamptz NOT NULL DEFAULT now()
);
-- 同じ人・同じ日・同じ操作は1件として数え、連打による水増しを防ぐ。
CREATE UNIQUE INDEX IF NOT EXISTS blog_post_events_dedup
  ON public.blog_post_events (post_id, event, channel, ip_hash, day_jst);
CREATE INDEX IF NOT EXISTS blog_post_events_day_idx
  ON public.blog_post_events (day_jst, event);
ALTER TABLE public.blog_post_events ENABLE ROW LEVEL SECURITY;
-- ポリシーなし = service role のみ

-- ─── 公開集計（一覧・記事の数値表示用） ─────────────────────────
CREATE OR REPLACE FUNCTION public.blog_post_public_stats(p_post_ids uuid[])
RETURNS TABLE (post_id uuid, likes bigint, comments bigint, views bigint)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  WITH ids AS (
    SELECT p.id
      FROM public.blog_posts p
     WHERE p.status = 'posted'
       AND p.id = ANY (p_post_ids[1:200])
  )
  SELECT
    ids.id,
    (SELECT count(*) FROM public.blog_post_likes l WHERE l.post_id = ids.id),
    (SELECT count(*) FROM public.blog_post_comments c
      WHERE c.post_id = ids.id AND c.status = 'visible'),
    (SELECT count(*) FROM public.blog_post_events e
      WHERE e.post_id = ids.id AND e.event = 'view')
  FROM ids;
$$;
REVOKE ALL ON FUNCTION public.blog_post_public_stats(uuid[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.blog_post_public_stats(uuid[]) TO anon, authenticated;

-- ─── 管理者向け解析（記事別） ───────────────────────────────────
CREATE OR REPLACE FUNCTION public.blog_analytics_posts(p_days integer DEFAULT 7)
RETURNS TABLE (
  post_id uuid,
  title text,
  posted_at timestamptz,
  views bigint,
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

-- ─── 管理者向け解析（日別推移） ─────────────────────────────────
CREATE OR REPLACE FUNCTION public.blog_analytics_daily(p_days integer DEFAULT 7)
RETURNS TABLE (
  day date,
  views bigint,
  likes bigint,
  comments bigint,
  bookmarks bigint,
  shares bigint,
  cta_clicks bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_days integer := LEAST(GREATEST(COALESCE(p_days, 7), 1), 365);
  v_today date := (timezone('Asia/Tokyo', now()))::date;
BEGIN
  IF NOT public.blog_is_admin() THEN
    RAISE EXCEPTION 'admin only' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
  SELECT
    d::date,
    (SELECT count(*) FROM public.blog_post_events e
      WHERE e.day_jst = d::date AND e.event = 'view'),
    (SELECT count(*) FROM public.blog_post_likes l
      WHERE (timezone('Asia/Tokyo', l.created_at))::date = d::date),
    (SELECT count(*) FROM public.blog_post_comments c
      WHERE (timezone('Asia/Tokyo', c.created_at))::date = d::date),
    (SELECT count(*) FROM public.blog_post_bookmarks b
      WHERE (timezone('Asia/Tokyo', b.created_at))::date = d::date),
    (SELECT count(*) FROM public.blog_post_events e
      WHERE e.day_jst = d::date AND e.event = 'share'),
    (SELECT count(*) FROM public.blog_post_events e
      WHERE e.day_jst = d::date AND e.event = 'cta_click')
  FROM generate_series(v_today - (v_days - 1), v_today, interval '1 day') AS d
  ORDER BY 1;
END;
$$;
REVOKE ALL ON FUNCTION public.blog_analytics_daily(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.blog_analytics_daily(integer) TO authenticated;

-- 匿名閲覧者には投稿者の user_id を返さない（列単位の権限）。
REVOKE SELECT ON public.blog_post_comments FROM anon;
GRANT SELECT (id, post_id, author_name, body, status, created_at)
  ON public.blog_post_comments TO anon;
