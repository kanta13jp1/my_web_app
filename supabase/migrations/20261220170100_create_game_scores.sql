-- まいにち1本ゲーム 共通スコア基盤 (フェーズ1)
-- 設計: ~/workspace/daily-games/RANKING_DESIGN.md (2026-12-20, ユーザー承認済み)
--
-- 内容:
--   1. 統合スコアテーブル public.game_scores (全ゲーム共通、1行 = 1プレイ)
--   2. 集計ビュー (security_invoker, Asia/Tokyo 基準)
--      - game_rankings_alltime / game_rankings_daily / game_rankings_weekly
--      - game_overall_rankings (総合ランキング = ゲーム別順位ポイント方式)
--      - game_streaks (登録日ベースの連続プレイ日数)
--   3. Day 1 の既存データ (hosikuzu_scores) の移行
--
-- プレイヤー識別はフェーズ1では (B) ニックネーム + 端末ローカルID
-- (player_id)。auth_user_id はフェーズ2 (ログイン引き継ぎ) 用に列だけ
-- 用意し、フェーズ1では INSERT ポリシーで「NULL か自分の uid のみ」に
-- 縛るため、anon から任意の値を書くことはできない。
--
-- ランキングは公開が前提 (Day 1 の hosikuzu_scores と同じ運用)。
-- 書き込みは INSERT のみで、登録済みスコアの改ざん・削除はクライアント
-- から不可能 (荒らし行の削除は service_role でのみ行う)。

create table if not exists public.game_scores (
  id bigint generated always as identity primary key,
  game_slug text not null,
  player_id uuid not null,
  auth_user_id uuid references auth.users(id) on delete set null,
  player_name text not null default 'ゲスト',
  score integer not null,
  level integer,
  play_seconds integer,
  client_version text,
  created_at timestamp with time zone not null default now(),
  constraint game_scores_player_name_len
    check (char_length(player_name) between 1 and 12),
  constraint game_scores_score_range
    check (score >= 0 and score <= 1000000),
  constraint game_scores_slug_format
    check (game_slug ~ '^[a-z0-9-]{1,40}$')
);

comment on table public.game_scores is
  'まいにち1本ゲームの統合スコア。1行 = ゲームオーバー時に登録された1プレイ。player_id は端末ローカルID (localStorage の UUID)、auth_user_id はフェーズ2のログイン引き継ぎ用 (フェーズ1は常に NULL)。';
comment on column public.game_scores.level is
  '到達レベル/ラウンド等の補助指標。意味はゲームごとに定義 (manekko-light = レベル, pittari-stop = ラウンド, hosikuzu = NULL)。';
comment on column public.game_scores.client_version is
  '登録元クライアントの版。スコア仕様が変わった日の切り分けと、動作確認用テスト行の識別に使う。';

create index if not exists game_scores_game_score_idx
  on public.game_scores (game_slug, score desc, created_at asc);
create index if not exists game_scores_game_created_idx
  on public.game_scores (game_slug, created_at desc);
create index if not exists game_scores_player_created_idx
  on public.game_scores (player_id, created_at desc);

alter table public.game_scores enable row level security;

revoke all privileges on table public.game_scores
from public, anon, authenticated;
grant all privileges on table public.game_scores to service_role;
grant select, insert on table public.game_scores to anon, authenticated;

drop policy if exists "game_scores_select_all" on public.game_scores;
drop policy if exists "game_scores_insert_only" on public.game_scores;

-- ランキングは公開仕様 (登録された全行が誰からでも読める) のため、
-- SELECT は NOT NULL 列の述語で全行を許可する (常に真になることが
-- スキーマで保証される)。
create policy "game_scores_select_all"
on public.game_scores for select
to anon, authenticated
using (player_id is not null);

create policy "game_scores_insert_only"
on public.game_scores for insert
to anon, authenticated
with check (auth_user_id is null or auth_user_id = (select auth.uid()));

-- ---- 集計ビュー (ゲーム別ランキング) ----
-- pillar_status_daily / meal_status_daily と同じく security_invoker で
-- 基テーブルの RLS を継承し、日付は Asia/Tokyo 基準に寄せる。

create or replace view public.game_rankings_alltime
with (security_invoker = true)
as
select
  game_slug,
  player_id,
  player_name,
  score,
  level,
  created_at,
  rank() over (
    partition by game_slug
    order by score desc, created_at asc
  ) as rank_no
from public.game_scores;

comment on view public.game_rankings_alltime is
  'ゲーム別・全期間ランキング。rank_no はゲーム内の順位 (同点は登録が早い方を上位)。';

create or replace view public.game_rankings_daily
with (security_invoker = true)
as
select
  game_slug,
  player_id,
  player_name,
  score,
  level,
  created_at,
  (created_at at time zone 'Asia/Tokyo')::date as play_date,
  rank() over (
    partition by game_slug, (created_at at time zone 'Asia/Tokyo')::date
    order by score desc, created_at asc
  ) as rank_no
from public.game_scores;

comment on view public.game_rankings_daily is
  'ゲーム別・日次ランキング。play_date は Asia/Tokyo 基準の日付。';

create or replace view public.game_rankings_weekly
with (security_invoker = true)
as
select
  game_slug,
  player_id,
  player_name,
  score,
  level,
  created_at,
  date_trunc('week', created_at at time zone 'Asia/Tokyo')::date as week_start,
  rank() over (
    partition by game_slug,
                 date_trunc('week', created_at at time zone 'Asia/Tokyo')::date
    order by score desc, created_at asc
  ) as rank_no
from public.game_scores;

comment on view public.game_rankings_weekly is
  'ゲーム別・週次ランキング。week_start は Asia/Tokyo 基準の月曜日。';

-- ---- 総合ランキング (順位ポイント方式) ----
-- ゲームごとにスコアの桁が違うため単純合計はせず、各ゲームでの
-- 「自分のベストスコアの順位」に応じてポイント (1位=10, 2位=8, 3位=6,
-- 4位=5, 5位=4, 6位=3, 7位=2, 8位=1, 9位以下=0) を付け、合計で競う。

create or replace view public.game_overall_rankings
with (security_invoker = true)
as
with best as (
  select game_slug, player_id, max(score) as best_score
  from public.game_scores
  group by game_slug, player_id
),
ranked as (
  select
    game_slug,
    player_id,
    rank() over (
      partition by game_slug
      order by best_score desc
    ) as game_rank
  from best
),
points as (
  select
    player_id,
    sum(
      case game_rank
        when 1 then 10
        when 2 then 8
        when 3 then 6
        when 4 then 5
        when 5 then 4
        when 6 then 3
        when 7 then 2
        when 8 then 1
        else 0
      end
    )::integer as total_points,
    count(*)::integer as games_played
  from ranked
  group by player_id
),
names as (
  select distinct on (player_id)
    player_id,
    player_name
  from public.game_scores
  order by player_id, created_at desc
)
select
  p.player_id,
  n.player_name,
  p.total_points,
  p.games_played,
  rank() over (
    order by p.total_points desc, p.games_played desc, n.player_name asc
  ) as rank_no
from points p
join names n on n.player_id = p.player_id;

comment on view public.game_overall_rankings is
  '全ゲーム総合ランキング (順位ポイント方式)。player_name はそのプレイヤーの最新登録時の名前。';

-- ---- ストリーク (登録日ベース) ----
-- フェーズ1では「スコア登録日 = プレイ日」と定義する。
-- current_streak は、最終登録日が今日または昨日 (JST) の連続区間の長さ
-- (昨日までに連続していれば今日まだ登録していなくても継続中とみなす)。

create or replace view public.game_streaks
with (security_invoker = true)
as
with days as (
  select distinct
    player_id,
    (created_at at time zone 'Asia/Tokyo')::date as play_date
  from public.game_scores
),
islands as (
  select
    player_id,
    play_date,
    play_date
      - (row_number() over (
          partition by player_id
          order by play_date
        ))::integer as island_key
  from days
),
runs as (
  select
    player_id,
    count(*)::integer as run_length,
    max(play_date) as run_end
  from islands
  group by player_id, island_key
),
day_counts as (
  select player_id, count(*)::integer as total_days
  from days
  group by player_id
)
select
  r.player_id,
  max(r.run_length) as longest_streak,
  coalesce(
    max(r.run_length) filter (
      where r.run_end >= (now() at time zone 'Asia/Tokyo')::date - 1
    ),
    0
  ) as current_streak,
  max(r.run_end) as last_play_date,
  dc.total_days
from runs r
join day_counts dc on dc.player_id = r.player_id
group by r.player_id, dc.total_days;

comment on view public.game_streaks is
  'プレイヤー別の連続登録日数 (Asia/Tokyo 基準)。current_streak / longest_streak / total_days / last_play_date。';

revoke all privileges on table public.game_rankings_alltime
from public, anon, authenticated;
revoke all privileges on table public.game_rankings_daily
from public, anon, authenticated;
revoke all privileges on table public.game_rankings_weekly
from public, anon, authenticated;
revoke all privileges on table public.game_overall_rankings
from public, anon, authenticated;
revoke all privileges on table public.game_streaks
from public, anon, authenticated;

grant all privileges on table public.game_rankings_alltime to service_role;
grant all privileges on table public.game_rankings_daily to service_role;
grant all privileges on table public.game_rankings_weekly to service_role;
grant all privileges on table public.game_overall_rankings to service_role;
grant all privileges on table public.game_streaks to service_role;

grant select on table public.game_rankings_alltime to anon, authenticated;
grant select on table public.game_rankings_daily to anon, authenticated;
grant select on table public.game_rankings_weekly to anon, authenticated;
grant select on table public.game_overall_rankings to anon, authenticated;
grant select on table public.game_streaks to anon, authenticated;

-- ---- Day 1 既存データの移行 ----
-- hosikuzu_scores の既存行を game_slug = 'hosikuzu' として取り込む。
-- 既存行には端末IDが無いため、行ごとに移行用 UUID を発行する
-- (名前とスコアと登録日時は保持)。client_version = 'legacy-import' の
-- 行が既にあれば再実行しても二重取り込みしない。
-- 開発環境など hosikuzu_scores が存在しない DB では何もしない。

do $$
begin
  if to_regclass('public.hosikuzu_scores') is not null then
    insert into public.game_scores (
      game_slug, player_id, player_name, score, created_at, client_version
    )
    select
      'hosikuzu',
      gen_random_uuid(),
      h.player_name,
      h.score,
      h.created_at,
      'legacy-import'
    from public.hosikuzu_scores h
    where not exists (
      select 1
      from public.game_scores g
      where g.client_version = 'legacy-import'
    );
  end if;
end $$;
