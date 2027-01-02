-- R643 まいにち1本ゲーム Day 15『おせちタワー』ランキング実送信確認後クリーンアップ。
--
-- 本番ゲームの正規操作（プレイ→ゲームオーバー→「ランキングに登録」）で
-- 2027-01-02 11:00:17 JST に登録したテスト行1件を削除する。
--   id = 39 / game_slug = 'osechi-tower' / player_name = '検証R643'
--   score = 460 / level = 1 / play_seconds = 12
--   client_version = 'ranking-phase1'
-- 送信前照合: osechi-tower の既存行1件（id=36）、player_name='検証R643' は0件。
-- 送信後照合: 対象行1件、全期間ランキング2位、日次（2027-01-02）1位。
--
-- client_version は共通基盤の固定値で一般利用者と共有されるため、単独では
-- 削除条件にしない。id・game_slug・player_name・score・level・play_seconds・
-- client_version の完全一致で限定し、対象件数が1件でなければ例外で停止する。
-- anon には DELETE 権限がないため、除去はマイグレーション（管理者権限）で行う。

do $$
declare
  target_count integer;
  deleted_count integer;
begin
  select count(*) into target_count
  from public.game_scores
  where id = 39
    and game_slug = 'osechi-tower'
    and player_name = '検証R643'
    and score = 460
    and level = 1
    and play_seconds = 12
    and client_version = 'ranking-phase1';

  if target_count <> 1 then
    raise exception 'R643 cleanup target count is % (expected 1)', target_count;
  end if;

  delete from public.game_scores
  where id = 39
    and game_slug = 'osechi-tower'
    and player_name = '検証R643'
    and score = 460
    and level = 1
    and play_seconds = 12
    and client_version = 'ranking-phase1';

  get diagnostics deleted_count = row_count;

  if deleted_count <> 1 then
    raise exception 'R643 cleanup deleted count is % (expected 1)', deleted_count;
  end if;
end $$;
