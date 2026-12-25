-- まいにち1本ゲーム全作品監査 (2026-12-22) の本番確認後クリーンアップ。
--
-- Day 5『すらいどパズル』のランキング実送信確認用に登録したテスト行
-- (client_version = 'day5-verify') を削除する。
-- anon には DELETE 権限がないため、確認用データの除去はマイグレーション
-- (管理者権限) で行う。対象を client_version で限定しており、再実行しても
-- 安全 (フェーズ1の PR #7116、Day 4 の PR #7151 と同じ手順)。

delete from public.game_scores
where client_version = 'day5-verify';
