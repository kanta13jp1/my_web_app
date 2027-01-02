-- ブログ記事の見出し画像 (カバー画像)
--
-- blog_posts に画像 URL と代替テキストを持たせ、記事ページ冒頭・一覧カード・
-- OGP (core-hub blog_view.ts) で表示する。画像が無い記事は NULL のままで、
-- 表示は従来と変わらない。
--
-- 画像本体は公開バケット blog-heading-images に置く。公開記事の OGP 画像として
-- 外部 (X / Facebook のクローラー) から署名なしで取得できる必要があるため public。
-- 書き込みは認証ユーザーが自分の uid フォルダ配下にだけ行える。
-- /blog/compose は PostgREST で blog_posts を直接更新するため、EF を経由しない
-- 経路でも不正値が入らないよう、CHECK 制約でも URL の形と長さを縛る:
--   https:// + ホスト (英数字とハイフン・アンダースコアのラベルを . でつないだ
--   ホスト名 / IPv4 / [IPv6]) + 任意の数値ポート (:1〜5 桁) + 任意の
--   パス・クエリ・フラグメント (空白・制御文字なし)、2048 文字以内。
--   userinfo (user@) や空ホスト (https://:443/ https://@/)、数値でないポート
--   (https://example.com:x/) は拒否する。EF (blog_cover_image.ts) は new URL()
--   で検証しており、DB のほうが厳しい (例: 非 ASCII のホスト名は DB だけが拒否)。
--   文字数はどちらもコードポイントで数える。

ALTER TABLE public.blog_posts ADD COLUMN IF NOT EXISTS cover_image_url text;
ALTER TABLE public.blog_posts ADD COLUMN IF NOT EXISTS cover_image_alt text;

ALTER TABLE public.blog_posts
  DROP CONSTRAINT IF EXISTS blog_posts_cover_image_url_check;
ALTER TABLE public.blog_posts
  ADD CONSTRAINT blog_posts_cover_image_url_check CHECK (
    cover_image_url IS NULL
    OR (
      char_length(cover_image_url) <= 2048
      AND cover_image_url ~
        '^https://([A-Za-z0-9]([A-Za-z0-9_-]*[A-Za-z0-9])?([.][A-Za-z0-9]([A-Za-z0-9_-]*[A-Za-z0-9])?)*|\[[0-9A-Fa-f:.]+\])(:[0-9]{1,5})?([/?#][^[:space:][:cntrl:]]*)?$'
    )
  );

ALTER TABLE public.blog_posts
  DROP CONSTRAINT IF EXISTS blog_posts_cover_image_alt_check;
ALTER TABLE public.blog_posts
  ADD CONSTRAINT blog_posts_cover_image_alt_check CHECK (
    cover_image_alt IS NULL OR char_length(cover_image_alt) <= 300
  );

COMMENT ON COLUMN public.blog_posts.cover_image_url IS
  '見出し画像の公開 URL (https://、最大 2048 文字)。NULL = 画像なし';
COMMENT ON COLUMN public.blog_posts.cover_image_alt IS
  '見出し画像の代替テキスト (最大 300 文字)。NULL/空はタイトルで代替';

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'blog-heading-images',
  'blog-heading-images',
  true,
  10485760,
  ARRAY['image/png', 'image/jpeg', 'image/webp', 'image/gif']
)
ON CONFLICT (id) DO UPDATE SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- 読み取り: 公開 URL (/storage/v1/object/public/...) は公開バケットの機能で
-- RLS を通らずに配信されるため、匿名向けの SELECT ポリシーは作らない
-- (debt-progress-cards と同じ形)。バケット全体の SELECT を開くと匿名でも
-- オブジェクト一覧 (未公開記事や差し替え前の画像) を取得できてしまう。
-- 本人フォルダの SELECT だけを許可する (Storage の削除・上書きは対象行の
-- SELECT も必要なため)。
DROP POLICY IF EXISTS "blog_heading_images_public_read" ON storage.objects;
DROP POLICY IF EXISTS "blog_heading_images_select_own" ON storage.objects;
CREATE POLICY "blog_heading_images_select_own"
  ON storage.objects FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'blog-heading-images'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

DROP POLICY IF EXISTS "blog_heading_images_insert_own" ON storage.objects;
CREATE POLICY "blog_heading_images_insert_own"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'blog-heading-images'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

DROP POLICY IF EXISTS "blog_heading_images_update_own" ON storage.objects;
CREATE POLICY "blog_heading_images_update_own"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'blog-heading-images'
    AND (storage.foldername(name))[1] = auth.uid()::text
  )
  WITH CHECK (
    bucket_id = 'blog-heading-images'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

DROP POLICY IF EXISTS "blog_heading_images_delete_own" ON storage.objects;
CREATE POLICY "blog_heading_images_delete_own"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'blog-heading-images'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );
