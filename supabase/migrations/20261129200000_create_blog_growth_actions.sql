-- 公式ブログ成長ループの施策ログ（2026-11-29 利用者承認: 記事は自動・コードは承認）
-- 3時間ごとのループが打った一手（新規記事・タイトル修正・本文修正・改善PR）を記録する。
-- 1日あたりの上限と、同じ記事を72時間は再修正しない判定、修正前の内容の保全に使う。
-- 書き込みは GitHub Actions の service role のみ（RLS 有効・ポリシーなし）。

CREATE TABLE IF NOT EXISTS public.blog_growth_actions (
  id          bigserial   PRIMARY KEY,
  day_jst     date        NOT NULL DEFAULT (timezone('Asia/Tokyo', now()))::date,
  kind        text        NOT NULL
              CHECK (kind IN ('new_post', 'rewrite_title', 'rewrite_body', 'code_pr')),
  post_id     uuid        REFERENCES public.blog_posts(id) ON DELETE SET NULL,
  metric      text,
  score       numeric,
  detail      jsonb       NOT NULL DEFAULT '{}'::jsonb,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS blog_growth_actions_day_kind_idx
  ON public.blog_growth_actions (day_jst, kind);
CREATE INDEX IF NOT EXISTS blog_growth_actions_post_idx
  ON public.blog_growth_actions (post_id, created_at DESC);
ALTER TABLE public.blog_growth_actions ENABLE ROW LEVEL SECURITY;
-- ポリシーなし = anon / authenticated からは読み書き不可。
