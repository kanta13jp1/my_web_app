-- 食事の写真記録テーブル (meal_records) + 写真バケット (meal-photos)
-- Run this script in Supabase SQL Editor (または通常のマイグレーション運用で適用).
--
-- 目的: 食べたものを写真付きで記録する。1件 = 日時 (eaten_at) / 区分
-- (朝食・昼食・夕食・間食) / タイトル / メモ / 写真1枚 (任意)。
-- 写真の実体は Storage バケット `meal-photos` (非公開) に置き、テーブルには
-- パス (photo_path) だけを持つ。表示は署名付き URL で行う。
--
-- 監視 (MCP) 対応: 生活系柱の pillar_daily_records / pillar_status_daily と
-- 同じ構成にする。Antigravity は読み取り専用 MCP 経由でビュー
-- `meal_status_daily` を読む (柱側の pillar_status_daily と同じ
-- security_invoker + 権限付与のパターン)。ビューは写真そのものではなく
-- has_photo (有無) と photo_path を返す。

create table if not exists public.meal_records (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  eaten_at timestamp with time zone not null default now(),
  meal_type text not null,
  title text not null default '',
  memo text,
  photo_path text,
  created_at timestamp with time zone not null default now(),
  updated_at timestamp with time zone not null default now(),
  constraint meal_records_meal_type_check
    check (meal_type in ('breakfast', 'lunch', 'dinner', 'snack'))
);

comment on table public.meal_records is
  '食事の写真記録。1行 = 1食。写真の実体は Storage バケット meal-photos、ここにはパスだけを持つ。';
comment on column public.meal_records.meal_type is
  'breakfast = 朝食 / lunch = 昼食 / dinner = 夕食 / snack = 間食';
comment on column public.meal_records.photo_path is
  'バケット meal-photos 内のパス (<user_id>/<record_id>.<ext>)。写真なしは NULL。';

create index if not exists idx_meal_records_user_eaten
  on public.meal_records (user_id, eaten_at desc);

create or replace function public.set_meal_records_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_meal_records_updated_at on public.meal_records;
create trigger trg_meal_records_updated_at
before update on public.meal_records
for each row execute function public.set_meal_records_updated_at();

alter table public.meal_records enable row level security;

revoke all privileges on table public.meal_records
from public, anon, authenticated;
grant all privileges on table public.meal_records to service_role;
grant select, insert, update, delete
  on table public.meal_records to authenticated;

drop policy if exists "meal_records_select_own" on public.meal_records;
drop policy if exists "meal_records_insert_own" on public.meal_records;
drop policy if exists "meal_records_update_own" on public.meal_records;
drop policy if exists "meal_records_delete_own" on public.meal_records;

create policy "meal_records_select_own"
on public.meal_records for select
to authenticated
using ((select auth.uid()) = user_id);

create policy "meal_records_insert_own"
on public.meal_records for insert
to authenticated
with check ((select auth.uid()) = user_id);

create policy "meal_records_update_own"
on public.meal_records for update
to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

create policy "meal_records_delete_own"
on public.meal_records for delete
to authenticated
using ((select auth.uid()) = user_id);

-- 写真バケット (非公開)。パス先頭セグメントを user_id にし、Storage の
-- ポリシーで本人のフォルダだけを読み書きできるようにする。
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'meal-photos',
  'meal-photos',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/heic', 'image/heif']
)
on conflict (id) do nothing;

drop policy if exists "meal_photos_select_own" on storage.objects;
drop policy if exists "meal_photos_insert_own" on storage.objects;
drop policy if exists "meal_photos_update_own" on storage.objects;
drop policy if exists "meal_photos_delete_own" on storage.objects;

create policy "meal_photos_select_own"
on storage.objects for select
to authenticated
using (
  bucket_id = 'meal-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

create policy "meal_photos_insert_own"
on storage.objects for insert
to authenticated
with check (
  bucket_id = 'meal-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

create policy "meal_photos_update_own"
on storage.objects for update
to authenticated
using (
  bucket_id = 'meal-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
)
with check (
  bucket_id = 'meal-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

create policy "meal_photos_delete_own"
on storage.objects for delete
to authenticated
using (
  bucket_id = 'meal-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

-- 監視用ビュー (Antigravity が読み取り専用 MCP で取得する対象)。
-- pillar_status_daily と同じく security_invoker で基テーブルの RLS を継承し、
-- 日付は Asia/Tokyo 基準に寄せる。写真そのものは返さず、有無とパスだけを返す。
create or replace view public.meal_status_daily
with (security_invoker = true)
as
select
  user_id,
  (eaten_at at time zone 'Asia/Tokyo')::date as record_date,
  meal_type,
  title,
  memo,
  (photo_path is not null) as has_photo,
  photo_path,
  eaten_at,
  updated_at
from public.meal_records;

comment on view public.meal_status_daily is
  '食事記録の監視用ビュー。Antigravity が読み取り専用 MCP 経由で取得する (pillar_status_daily と同構成)。has_photo は写真の有無、photo_path はバケット meal-photos 内のパス。';

revoke all privileges on table public.meal_status_daily
from public, anon, authenticated;
grant all privileges on table public.meal_status_daily to service_role;
grant select on table public.meal_status_daily to authenticated;
