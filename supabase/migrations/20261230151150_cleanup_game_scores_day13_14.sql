-- まいにち1本ゲーム Day 13『ちがうゆきだるま』+ Day 14『おおそうじぶんべつ』
-- (PR #7268) の本番確認後クリーンアップ。
--
-- 動作確認用に登録したテスト行 (player_name = '検証テスト',
-- client_version = 'verify-day13-14-20261230', 4360点 / 5410点) を削除する。
-- anon には DELETE 権限がないため、確認用データの除去はマイグレーション
-- (管理者権限) で行う。対象を game_slug と client_version で限定しており、
-- 再実行しても安全 (Day 12 と同じ手順)。

delete from public.game_scores
where game_slug in ('chigau-yukidaruma', 'osouji-bunbetsu')
  and client_version = 'verify-day13-14-20261230';
