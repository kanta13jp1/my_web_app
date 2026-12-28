-- まいにち1本ゲーム Day 12『ゆきだま的あて』(PR #7252 / 修正 PR #7253)
-- の本番確認後クリーンアップ。
--
-- 動作確認用に登録したテスト行 (player_name = '検証テスト', 3530点) を削除する。
-- anon には DELETE 権限がないため、確認用データの除去はマイグレーション
-- (管理者権限) で行う。対象を game_slug と player_name で限定しており、
-- 再実行しても安全 (Day 11 の PR #7237 と同じ手順)。

delete from public.game_scores
where game_slug = 'yukidama-mato'
  and player_name = '検証テスト';
