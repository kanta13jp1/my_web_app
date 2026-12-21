-- まいにち1本ゲーム共通スコア基盤 (フェーズ1) の本番確認後クリーンアップ。
-- 対象 PR: #7115 (game_scores 導入) の Prod smoke に伴う後始末。
--
-- 1. 動作確認用に登録したテスト行 (client_version = 'phase1-verify') を
--    削除する。anon には DELETE 権限がないため、確認用データの除去は
--    マイグレーション (管理者権限) で行う。
-- 2. Day 1 既存データの移行行 (client_version = 'legacy-import') は、
--    移行時に行ごとに UUID を発行したため、総合ランキングで同一人物が
--    複数行に分かれて表示されていた。全行を単一のレガシー用 player_id
--    ('00000000-0000-4000-8000-000000000101') に寄せ、1人のプレイヤー
--    として集計されるようにする。名前・スコア・登録日時は変更しない。
-- いずれも対象を client_version で限定しており、再実行しても安全。

delete from public.game_scores
where client_version = 'phase1-verify';

update public.game_scores
set player_id = '00000000-0000-4000-8000-000000000101'
where client_version = 'legacy-import'
  and player_id <> '00000000-0000-4000-8000-000000000101';
