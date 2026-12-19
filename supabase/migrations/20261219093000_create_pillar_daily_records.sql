-- 生活系柱 実施記録テーブル (pillar_daily_records / pillar_status_daily)
--
-- 生活系8柱 (第19/28/29/36/37/67/99/100柱) は外部指標が無く、実施の事実は
-- 本人の21:30チェックイン報告でしか発生しないため、従来は Antigravity の
-- 監視で常に「未実施」に見えていた。本マイグレーションは実施記録の正本と
-- なるテーブルと、柱別に集計するビューを用意する。
--
-- 状態は3値: 'done' / 'not_done' / NULL (未報告)。未報告を未実施と混同しない。
-- ルート直下の create_pillar_records_tables.sql と同一内容 (冪等)。
-- どちらを先に適用してもよい。

begin;

--
-- 目的: 生活系8柱 (第19/28/29/36/37/67/99/100柱) の実施記録を保持し、
-- 21:30 チェックインの報告を即時に反映できるようにする。
-- Antigravity は pillar_status_daily ビュー (フェーズ3で MCP 経由) を読む。
--
-- 状態は3値で持つ: 'done' (実施の報告あり) / 'not_done' (未達の報告あり) /
-- NULL (未報告)。行が無い場合も未報告であり、未報告を未実施と混同しない。
-- 未報告の日を推測で達成扱いにすることはしない。

create table if not exists public.pillar_daily_records (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  record_date date not null,
  item_key text not null,
  pillar_no integer,
  status text,
  detail jsonb not null default '{}'::jsonb,
  note text,
  source text not null default 'claude_checkin',
  reported_at timestamp with time zone,
  created_at timestamp with time zone not null default now(),
  updated_at timestamp with time zone not null default now(),
  unique (user_id, record_date, item_key),
  constraint pillar_daily_records_item_key_check
    check (item_key in (
      'floor_zero', 'unknown_bag', 'housework', 'no_smoking', 'debt',
      'spending', 'guitar', 'time_use', 'sleep_health'
    )),
  constraint pillar_daily_records_pillar_no_check
    check (pillar_no is null or pillar_no in (19, 28, 29, 36, 37, 67, 99, 100)),
  constraint pillar_daily_records_status_check
    check (status in ('done', 'not_done')),
  constraint pillar_daily_records_source_check
    check (source in ('claude_checkin', 'app', 'backfill'))
);

comment on table public.pillar_daily_records is
  '生活系柱の実施記録。1行 = 1日 x 1チェックイン項目。status NULL は未報告 (未実施とは別)。';
comment on column public.pillar_daily_records.item_key is
  'floor_zero / unknown_bag / housework / no_smoking / debt / spending / guitar / time_use / sleep_health';
comment on column public.pillar_daily_records.pillar_no is
  '主対応の柱番号。横断項目 (time_use) は NULL。副対応 (第100柱) はビュー側で展開する。';
comment on column public.pillar_daily_records.status is
  'done = 実施の報告あり / not_done = 未達の報告あり / NULL = 未報告。';
comment on column public.pillar_daily_records.source is
  'claude_checkin = 21:30チェックイン経由 / app = ページから手入力 / backfill = 過去分の移行';

create index if not exists idx_pillar_daily_records_user_date
  on public.pillar_daily_records (user_id, record_date);

create or replace function public.set_daily_status_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_pillar_daily_records_updated_at on public.pillar_daily_records;
create trigger trg_pillar_daily_records_updated_at
before update on public.pillar_daily_records
for each row execute function public.set_daily_status_updated_at();

alter table public.pillar_daily_records enable row level security;

revoke all privileges on table public.pillar_daily_records
from public, anon, authenticated;
grant all privileges on table public.pillar_daily_records to service_role;
grant select, insert, update, delete
  on table public.pillar_daily_records to authenticated;

drop policy if exists "pillar_daily_records_select_own" on public.pillar_daily_records;
drop policy if exists "pillar_daily_records_insert_own" on public.pillar_daily_records;
drop policy if exists "pillar_daily_records_update_own" on public.pillar_daily_records;
drop policy if exists "pillar_daily_records_delete_own" on public.pillar_daily_records;

create policy "pillar_daily_records_select_own"
on public.pillar_daily_records for select
to authenticated
using ((select auth.uid()) = user_id);

create policy "pillar_daily_records_insert_own"
on public.pillar_daily_records for insert
to authenticated
with check ((select auth.uid()) = user_id);

create policy "pillar_daily_records_update_own"
on public.pillar_daily_records for update
to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

create policy "pillar_daily_records_delete_own"
on public.pillar_daily_records for delete
to authenticated
using ((select auth.uid()) = user_id);

-- 柱別の日次ステータス (Antigravity・ページ共用)。
-- 行: 日付 x 柱 (8柱)。日付は記録のある最古日から当日までを補完し、
-- 報告が1件もない日も status NULL (未報告) の行として返す。
-- 柱の status: 対応項目に done が1つでもあれば done、done がなく
-- not_done の報告があれば not_done、報告が無ければ NULL。
-- floor_zero は第99柱 (主) と第100柱 (副)、housework は第19柱 (主) と
-- 第100柱 (副) に展開する。time_use は柱に紐付けないため含めない。
create or replace view public.pillar_status_daily
with (security_invoker = true)
as
with pillar_items (pillar_no, item_key) as (
  values
    (19, 'housework'),
    (28, 'no_smoking'),
    (29, 'debt'),
    (36, 'spending'),
    (37, 'guitar'),
    (67, 'sleep_health'),
    (99, 'floor_zero'),
    (99, 'unknown_bag'),
    (100, 'floor_zero'),
    (100, 'housework')
),
pillars (pillar_no) as (
  values (19), (28), (29), (36), (37), (67), (99), (100)
),
ranges as (
  select
    user_id,
    min(record_date) as first_date,
    greatest(max(record_date), current_date) as last_date
  from public.pillar_daily_records
  group by user_id
),
spine as (
  select
    r.user_id,
    d.record_date,
    p.pillar_no
  from ranges r
  cross join lateral generate_series(r.first_date, r.last_date, interval '1 day') as d(record_date)
  cross join pillars p
),
agg as (
  select
    r.user_id,
    r.record_date,
    pi.pillar_no,
    case
      when bool_or(r.status = 'done') then 'done'
      when bool_or(r.status = 'not_done') then 'not_done'
      else null
    end as status,
    jsonb_agg(
      jsonb_build_object(
        'item_key', r.item_key,
        'status', r.status,
        'detail', r.detail,
        'note', r.note
      )
      order by r.item_key
    ) as items,
    max(r.updated_at) as updated_at
  from public.pillar_daily_records r
  join pillar_items pi on pi.item_key = r.item_key
  group by r.user_id, r.record_date, pi.pillar_no
)
select
  s.user_id,
  s.record_date,
  s.pillar_no,
  a.status,
  coalesce(a.items, '[]'::jsonb) as items,
  a.updated_at
from spine s
left join agg a
  on a.user_id = s.user_id
  and a.record_date = s.record_date
  and a.pillar_no = s.pillar_no;

comment on view public.pillar_status_daily is
  '日付 x 柱 (生活系8柱) の実施ステータス。status NULL は未報告。security_invoker で基テーブルの RLS を継承する。';

revoke all privileges on table public.pillar_status_daily
from public, anon, authenticated;
grant all privileges on table public.pillar_status_daily to service_role;
grant select on table public.pillar_status_daily to authenticated;

insert into public.feature_releases (
  feature_route,
  feature_label,
  description,
  released_at,
  category
)
select
  '/pillar-records',
  '生活系柱の実施記録',
  '生活系8柱の実施記録を日別に記録し、未報告と未実施を区別して表示する',
  now(),
  'productivity'
where not exists (
  select 1
  from public.feature_releases
  where feature_route = '/pillar-records'
);

commit;
