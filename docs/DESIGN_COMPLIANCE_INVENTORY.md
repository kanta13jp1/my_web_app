# DESIGN.md 全ページ準拠 棚卸し

Issue #6925（親 #6739「DESIGN.md全ページ準拠 100%達成」）の成果物。準拠判定は `docs/DESIGN.md` の7要素（`lib/data/design_compliance_data.dart` の審査レジストリ）に基づく。

調査日: 2026-12-13 / 対象: main ブランチ

## 概要（実測）

- アプリの named route は `lib/main.dart` の `generateAppRoute` で **402 件**（うち旧URLエイリアス 21 件）。親 Issue の「226ページ」は作成時点の数で、現行は 402 件に増加している。
- 準拠審査レジストリ（`lib/data/design_compliance_data.dart`）に登録があるのは **157 レコード（154 ルート）**のみ。現行ルートのうち **251 件はレジストリ未登録**で、準拠状況が未管理。
- 逆に、レジストリには現行ルートに存在しない **3 件**（`/booking-sync`, `/ci-cd-pipeline`, `/landing`）が残っており、陳腐化している。また 3 ルート（`/gantt-timeline`, `/ai-image-generator`, `/horse-racing`）はレジストリに重複登録されている。
- 登録済み 157 件のうち審査済みは **79 件**、未審査（compliance = null）は **78 件**。
- 審査済みのうち 7要素すべて準拠は **3 件**（/ui-design-status, /note-comments, /public-guitar-gallery）。残り 76 件は部分準拠。

## 7要素と未準拠の発生数（審査済み79件中）

| # | 要素 | 未準拠ページ数 |
|---|---|---|
| 0 | darkBg（ダーク背景） | 0 |
| 1 | orangeAccent（CTAオレンジ） | 7 |
| 2 | jaTypo（日本語タイポ） | 18 |
| 3 | spacing（4pxグリッド） | 46 |
| 4 | cardStyle（カード規格） | 2 |
| 5 | withValues（withOpacity不使用） | 0 |
| 6 | a11y（tooltip/Semantics） | 64 |

## ページ別準拠状況（審査レジストリ登録済み 157 件）

判定: ◎ 全準拠（7/7） / △ 部分準拠 / － 未審査。未準拠要素は要素番号で示す。

| route | 画面名 | カテゴリ | 判定 | スコア | 未準拠要素 | 審査日 |
|---|---|---|---|---|---|---|
| `/access-control` | アクセス制御 | 管理・開発 | － 未審査 | - | - | - |
| `/ai-status` | AI ステータス | 管理・開発 | △ 部分準拠 | 5/7 | 3,6 | 2026-03-25 |
| `/analytics-export` | 分析エクスポート | 管理・開発 | △ 部分準拠 | 5/7 | 3,6 | 2026-04-04 |
| `/api-playground` | APIプレイグラウンド | 管理・開発 | － 未審査 | - | - | - |
| `/changelog` | チェンジログ | 管理・開発 | － 未審査 | - | - | - |
| `/ci-cd-pipeline` | CI/CDパイプライン管理 | 管理・開発 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/edge-functions` | Edge Function 一覧 | 管理・開発 | △ 部分準拠 | 5/7 | 3,6 | 2026-04-04 |
| `/feature-flags` | フィーチャーフラグ | 管理・開発 | － 未審査 | - | - | - |
| `/form-builder` | フォームビルダー | 管理・開発 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/password-vault` | パスワード金庫 | 管理・開発 | － 未審査 | - | - | - |
| `/profile-settings` | プロフィール設定 | 管理・開発 | △ 部分準拠 | 4/7 | 2,3,6 | 2026-03-26 |
| `/settings` | 設定 | 管理・開発 | △ 部分準拠 | 4/7 | 2,3,6 | 2026-03-20 |
| `/sitemap-analytics` | サイトマップ分析 | 管理・開発 | － 未審査 | - | - | - |
| `/two-factor-auth` | 二要素認証管理 | 管理・開発 | － 未審査 | - | - | - |
| `/agents` | AI エージェント組織 | AI機能 | － 未審査 | - | - | - |
| `/ai-image-generator` | AI画像生成 | AI機能 | － 未審査 | - | - | - |
| `/ai-search` | AI全文検索 | AI機能 | △ 部分準拠 | 4/7 | 2,3,6 | 2026-03-28 |
| `/ai-secretary` | AI秘書 | AI機能 | △ 部分準拠 | 3/7 | 1,2,3,6 | 2026-03-25 |
| `/ai-suggest-tags` | AIタグ提案 | AI機能 | － 未審査 | - | - | - |
| `/ai-writing-assistant` | AI文章・要約アシスタント | AI機能 | △ 部分準拠 | 4/7 | 2,3,6 | 2026-04-03 |
| `/elearning` | eラーニング | AI機能 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/embedding-lab` | Embedding ラボ | AI機能 | △ 部分準拠 | 6/7 | 6 | 2026-03-31 |
| `/horse-racing` | 競馬予測 AI | AI機能 | － 未審査 | - | - | - |
| `/horse-racing` | 競馬予測 | AI機能 | － 未審査 | - | - | - |
| `/language-learning` | 語学学習 | AI機能 | － 未審査 | - | - | - |
| `/morning-briefing` | モーニングブリーフィング | AI機能 | △ 部分準拠 | 5/7 | 3,6 | 2026-03-25 |
| `/news-rss` | ニュース・RSSアグリゲーター | AI機能 | － 未審査 | - | - | - |
| `/semantic-search` | セマンティック検索 | AI機能 | － 未審査 | - | - | - |
| `/smart-inbox` | スマート受信トレイ | AI機能 | △ 部分準拠 | 5/7 | 3,6 | 2026-04-03 |
| `/voice-memo` | 音声メモ文字起こし | AI機能 | － 未審査 | - | - | - |
| `/workflow-automation` | AIワークフロー自動化 | AI機能 | － 未審査 | - | - | - |
| `/appointment-scheduler` | 予約スケジューラー | ビジネス・成長 | － 未審査 | - | - | - |
| `/asset-management` | 資産管理 | ビジネス・成長 | △ 部分準拠 | 4/7 | 2,3,6 | 2026-03-25 |
| `/auction-marketplace` | オークションマーケット | ビジネス・成長 | － 未審査 | - | - | - |
| `/booking-sync` | ブッキング同期 | ビジネス・成長 | － 未審査 | - | - | - |
| `/budget-financial-planner` | 予算・財務プランナー | ビジネス・成長 | － 未審査 | - | - | - |
| `/cfo-office` | CFO室 | ビジネス・成長 | △ 部分準拠 | 4/7 | 2,3,6 | 2026-03-25 |
| `/crm-pipeline` | CRM営業パイプライン | ビジネス・成長 | － 未審査 | - | - | - |
| `/customer-feedback` | 顧客フィードバック | ビジネス・成長 | － 未審査 | - | - | - |
| `/digital-wallet` | デジタルウォレット | ビジネス・成長 | － 未審査 | - | - | - |
| `/document-esignature` | 電子署名 | ビジネス・成長 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/donation` | 寄付管理 | ビジネス・成長 | － 未審査 | - | - | - |
| `/election-strategy` | 選挙戦略ページ | ビジネス・成長 | △ 部分準拠 | 5/7 | 3,6 | 2026-03-25 |
| `/event-ticketing` | イベントチケット管理 | ビジネス・成長 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/financial-report` | 財務レポート | ビジネス・成長 | △ 部分準拠 | 4/7 | 2,3,6 | 2026-03-25 |
| `/gantt-timeline` | ガントチャート | ビジネス・成長 | △ 部分準拠 | 6/7 | 6 | 2026-04-02 |
| `/growth-achievement-summary` | 成長実績サマリー | ビジネス・成長 | △ 部分準拠 | 5/7 | 3,6 | 2026-03-25 |
| `/growth-command-center` | Growth 指揮センター | ビジネス・成長 | △ 部分準拠 | 5/7 | 3,6 | 2026-03-25 |
| `/growth-mission` | 成長ミッション | ビジネス・成長 | △ 部分準拠 | 5/7 | 3,6 | 2026-03-25 |
| `/growth-weekly-digest` | 週次グロースダイジェスト | ビジネス・成長 | △ 部分準拠 | 5/7 | 3,6 | 2026-03-25 |
| `/inventory-barcode` | 在庫・バーコード管理 | ビジネス・成長 | － 未審査 | - | - | - |
| `/legal-compliance` | 法務・コンプライアンス | ビジネス・成長 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/local-election-700` | 統一地方選 700人目標 | ビジネス・成長 | △ 部分準拠 | 5/7 | 3,6 | 2026-03-31 |
| `/loyalty-points` | ロイヤルティポイント | ビジネス・成長 | － 未審査 | - | - | - |
| `/meeting-manager` | ミーティング管理 | ビジネス・成長 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/parking-reservation` | 駐車場予約 | ビジネス・成長 | － 未審査 | - | - | - |
| `/real-estate` | 不動産管理 | ビジネス・成長 | △ 部分準拠 | 6/7 | 6 | 2026-04-03 |
| `/recruitment` | 採用管理 | ビジネス・成長 | － 未審査 | - | - | - |
| `/subscription-billing` | サブスクリプション管理 | ビジネス・成長 | － 未審査 | - | - | - |
| `/team-workspace` | チームワークスペース | ビジネス・成長 | △ 部分準拠 | 6/7 | 6 | 2026-03-30 |
| `/vehicle-fleet` | 車両フリート管理 | ビジネス・成長 | － 未審査 | - | - | - |
| `/video-meeting` | ビデオミーティング | ビジネス・成長 | － 未審査 | - | - | - |
| `/ai-image-generator` | AI画像生成 | クリエイティブ | － 未審査 | - | - | - |
| `/ar-navigation` | ARナビゲーション | クリエイティブ | － 未審査 | - | - | - |
| `/code-playground` | コードプレイグラウンド | クリエイティブ | △ 部分準拠 | 6/7 | 6 | 2026-04-03 |
| `/guitar-recording-studio` | ギタースタジオ | クリエイティブ | △ 部分準拠 | 6/7 | 6 | 2026-04-05 |
| `/music-collaboration` | 音楽コラボ | クリエイティブ | － 未審査 | - | - | - |
| `/music-playlist-manager` | 音楽プレイリスト管理 | クリエイティブ | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/photo-gallery` | フォトギャラリー | クリエイティブ | － 未審査 | - | - | - |
| `/podcast-manager` | ポッドキャスト管理 | クリエイティブ | － 未審査 | - | - | - |
| `/public-guitar-gallery` | 公開ギャラリー | クリエイティブ | ◎ 全準拠 | 7/7 | - | 2026-04-06 |
| `/qr-code-generator` | QRコード生成 | クリエイティブ | － 未審査 | - | - | - |
| `/screen-recorder` | スクリーンレコーダー | クリエイティブ | － 未審査 | - | - | - |
| `/video-ad-generator` | 動画広告生成 | クリエイティブ | － 未審査 | - | - | - |
| `/viral-ad-generator` | バイラル広告生成 | クリエイティブ | － 未審査 | - | - | - |
| `/virtual-pet` | バーチャルペット | クリエイティブ | － 未審査 | - | - | - |
| `/virtual-whiteboard` | バーチャルホワイトボード | クリエイティブ | △ 部分準拠 | 6/7 | 6 | 2026-04-03 |
| `/admin` | 管理者ダッシュボード | ホーム・ダッシュボード | △ 部分準拠 | 6/7 | 6 | 2026-03-26 |
| `/home` | ホーム (メインハブ) | ホーム・ダッシュボード | △ 部分準拠 | 4/7 | 2,3,6 | 2026-04-06 |
| `/home-insights` | 成長・支援ダッシュボード | ホーム・ダッシュボード | △ 部分準拠 | 5/7 | 3,6 | 2026-03-28 |
| `/ui-design-status` | UIデザインステータス (本ページ) | ホーム・ダッシュボード | ◎ 全準拠 | 7/7 | - | 2026-04-07 |
| `/work-menu` | 業務メニュー | ホーム・ダッシュボード | △ 部分準拠 | 5/7 | 3,6 | 2026-03-28 |
| `/affiliate-marketing` | アフィリエイト管理 | マーケティング | － 未審査 | - | - | - |
| `/enterprise` | エンタープライズLP | マーケティング | △ 部分準拠 | 6/7 | 6 | 2026-03-30 |
| `/feature-requests` | 機能リクエスト | マーケティング | △ 部分準拠 | 6/7 | 6 | 2026-03-25 |
| `/landing` | ランディングページ | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-04-05 |
| `/referral` | リファラルプログラム | マーケティング | △ 部分準拠 | 5/7 | 3,6 | 2026-03-25 |
| `/social-scheduler` | SNSスケジューラー | マーケティング | － 未審査 | - | - | - |
| `/vs-amazon` | Amazon 比較ページ | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-26 |
| `/vs-animaworks` | Animaworks 比較 | マーケティング | － 未審査 | - | - | - |
| `/vs-chatwork` | Chatwork 比較 | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-26 |
| `/vs-claude-code` | Claude Code 比較 | マーケティング | － 未審査 | - | - | - |
| `/vs-claude-cowork` | Claude Cowork 比較 | マーケティング | － 未審査 | - | - | - |
| `/vs-codex` | Codex 比較 | マーケティング | － 未審査 | - | - | - |
| `/vs-discord` | Discord 比較 | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-31 |
| `/vs-evernote` | Evernote 比較ページ | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-26 |
| `/vs-facebook` | Facebook 比較 | マーケティング | － 未審査 | - | - | - |
| `/vs-github` | GitHub 比較ページ | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-31 |
| `/vs-google` | Google 比較ページ | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-31 |
| `/vs-jobcan` | ジョブカン 比較 | マーケティング | － 未審査 | - | - | - |
| `/vs-line` | LINE 比較ページ | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-31 |
| `/vs-liven` | Liven 比較 | マーケティング | － 未審査 | - | - | - |
| `/vs-microsoft` | Microsoft 比較 | マーケティング | － 未審査 | - | - | - |
| `/vs-moneyforward` | MoneyForward 比較 | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-26 |
| `/vs-netkeiba` | netkeiba 比較 | マーケティング | － 未審査 | - | - | - |
| `/vs-notion` | Notion 比較ページ | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-26 |
| `/vs-openclaw` | OpenClaw 比較 | マーケティング | － 未審査 | - | - | - |
| `/vs-slack` | Slack 比較ページ | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-26 |
| `/vs-x` | X (Twitter) 比較 | マーケティング | △ 部分準拠 | 6/7 | 3 | 2026-03-26 |
| `/activity-feed` | アクティビティフィード | ノート・知識 | － 未審査 | - | - | - |
| `/gantt-timeline` | ガントチャート | ノート・知識 | △ 部分準拠 | 6/7 | 6 | 2026-04-02 |
| `/kanban` | カンバンボード | ノート・知識 | △ 部分準拠 | 6/7 | 6 | 2026-03-28 |
| `/knowledge-base` | ナレッジベース | ノート・知識 | － 未審査 | - | - | - |
| `/mind-map` | マインドマップ | ノート・知識 | △ 部分準拠 | 4/7 | 2,3,6 | 2026-03-25 |
| `/note-comments` | ノートコメント | ノート・知識 | ◎ 全準拠 | 7/7 | - | 2026-03-30 |
| `/note-editor` | ノートエディタ | ノート・知識 | △ 部分準拠 | 4/7 | 2,3,6 | 2026-03-30 |
| `/public-memos` | 公開メモ一覧 | ノート・知識 | △ 部分準拠 | 5/7 | 3,6 | 2026-03-25 |
| `/social-feed` | ソーシャルフィード | ノート・知識 | － 未審査 | - | - | - |
| `/spreadsheet-database` | 表計算 | ノート・知識 | － 未審査 | - | - | - |
| `/table-data` | テーブルDB (Notion Database相当) | ノート・知識 | △ 部分準拠 | 6/7 | 6 | 2026-03-28 |
| `/tech-blog-tracker` | 技術ブログ管理 | ノート・知識 | △ 部分準拠 | 5/7 | 3,6 | 2026-03-25 |
| `/templates` | テンプレート広場 (18種) | ノート・知識 | △ 部分準拠 | 6/7 | 6 | 2026-03-28 |
| `/wiki-database` | Wikiデータベース | ノート・知識 | － 未審査 | - | - | - |
| `/address-book` | アドレスブック | 個人・健康 | － 未審査 | - | - | - |
| `/behavior-review` | 行動振り返り | 個人・健康 | △ 部分準拠 | 3/7 | 1,2,3,6 | 2026-03-20 |
| `/bookmark-sync` | ブックマーク同期 | 個人・健康 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/calendar-events` | カレンダー (TableCalendar) | 個人・健康 | △ 部分準拠 | 6/7 | 6 | 2026-04-06 |
| `/carbon-footprint` | カーボンフットプリント | 個人・健康 | － 未審査 | - | - | - |
| `/daily-habits` | 毎日の習慣 | 個人・健康 | △ 部分準拠 | 3/7 | 1,2,3,6 | 2026-03-20 |
| `/digital-danshari` | 断捨離ガイド | 個人・健康 | － 未審査 | - | - | - |
| `/emergency-contacts` | 緊急連絡先 | 個人・健康 | － 未審査 | - | - | - |
| `/expense-tracker` | 支出トラッカー | 個人・健康 | △ 部分準拠 | 2/7 | 1,2,3,4,6 | 2026-03-20 |
| `/family-sharing` | ファミリー共有 | 個人・健康 | － 未審査 | - | - | - |
| `/fitness-health-tracker` | フィットネス・健康トラッカー | 個人・健康 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/focus-timer` | フォーカスタイマー | 個人・健康 | － 未審査 | - | - | - |
| `/gift-registry` | ギフトレジストリ | 個人・健康 | － 未審査 | - | - | - |
| `/goal-tracker` | 目標トラッカー | 個人・健康 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/habit-gamification` | 習慣ゲーミフィケーション | 個人・健康 | △ 部分準拠 | 6/7 | 6 | 2026-04-03 |
| `/health` | 健康管理 | 個人・健康 | △ 部分準拠 | 3/7 | 1,2,3,6 | 2026-03-20 |
| `/home-iot` | ホームIoT管理 | 個人・健康 | △ 部分準拠 | 6/7 | 6 | 2026-04-04 |
| `/memory-drill` | 記憶ドリル | 個人・健康 | △ 部分準拠 | 4/7 | 2,3,6 | 2026-03-25 |
| `/mental-check` | メンタルチェック | 個人・健康 | △ 部分準拠 | 3/7 | 1,2,3,6 | 2026-03-20 |
| `/mindless-task` | 思考停止タスク | 個人・健康 | － 未審査 | - | - | - |
| `/pet-care` | ペットケア | 個人・健康 | － 未審査 | - | - | - |
| `/reading-list` | 読書リスト | 個人・健康 | － 未審査 | - | - | - |
| `/real-world-danshari` | リアル断捨離 | 個人・健康 | － 未審査 | - | - | - |
| `/reality-check` | リアリティチェック | 個人・健康 | － 未審査 | - | - | - |
| `/recipe-meal-planner` | レシピ・献立プランナー | 個人・健康 | △ 部分準拠 | 6/7 | 6 | 2026-04-03 |
| `/rewards` | 実績・リワード | 個人・健康 | － 未審査 | - | - | - |
| `/shopping-list` | 買い物リスト | 個人・健康 | △ 部分準拠 | 2/7 | 1,2,3,4,6 | 2026-03-20 |
| `/stock-tasks` | 週末ストックタスク | 個人・健康 | － 未審査 | - | - | - |
| `/thought-anchor` | アンカー思考 | 個人・健康 | － 未審査 | - | - | - |
| `/thought-capture` | 思考キャプチャ | 個人・健康 | － 未審査 | - | - | - |
| `/time-tracker` | 時間トラッカー | 個人・健康 | － 未審査 | - | - | - |
| `/travel-itinerary` | 旅行プランナー | 個人・健康 | △ 部分準拠 | 6/7 | 6 | 2026-04-03 |
| `/wardrobe` | ワードローブ管理 | 個人・健康 | － 未審査 | - | - | - |
| `/wip-limit` | WIP制限管理 | 個人・健康 | － 未審査 | - | - | - |

## レジストリ未登録のルート（251 件）

準拠審査の対象にまだ入っていないルート。後続の移行バッチ（#6926 / #6927）で扱う前に、まずレジストリ登録と審査が必要。エイリアスは旧URLで、正規ルート側で審査する。

- `/`
- `/ab-testing-manager`
- `/abstinence-guard`
- `/account-deletion`
- `/admin-feedback`
- `/admin-notifications`
- `/admin/analytics`
- `/admin/artifact-publishing`
- `/admin/blog/edit`
- `/admin/blog/new`
- `/admin/maintenance`
- `/aero-lab`
- `/agent-board`
- `/agent-department-manager`
- `/agent-gpa-dashboard`
- `/agent-hub`
- `/agent-performance-monitor`
- `/agent-tool-policy-preview`
- `/agi-fireworks`
- `/ai-assistant-chat`
- `/ai-company-builder`
- `/ai-dev-principles`
- `/ai-observability`
- `/ai-presentation-builder`
- `/ai-provider-status`
- `/ai-router-cost-dashboard`
- `/ai-summarizer`（エイリアス）
- `/ai-university`
- `/ai-university-badges`
- `/ai-university-content`
- `/ai-university-department`
- `/ai-university-faculty`
- `/ai-university-ranking`
- `/ai-university-streaks`
- `/ai-university-toeic`
- `/ai-university-video`
- `/ai-university-voice`
- `/ai-workflow-automation`
- `/analyze-reality`
- `/app-analytics-dashboard`
- `/app-hub`
- `/art-museums`
- `/asset-chat-history`
- `/audio-effects-processor`
- `/autonomous-ops`（エイリアス）
- `/autonomous-ops-console`
- `/beatles-guitar-tabs`
- `/behavior-log`
- `/billing`（エイリアス）
- `/blog`
- `/blog-management`
- `/blog/analytics`
- `/blog/compose`
- `/blog/post`
- `/bookmark-folders`
- `/brain-dump`
- `/business-card-manager`
- `/career-monthly-kpi`
- `/categories`
- `/cfo-cost-ledger`
- `/cho-office`
- `/chro-office`
- `/cmo`
- `/cmo-office`
- `/compatibility`
- `/competitor-feature-sync`
- `/competitors`
- `/content-calendar`
- `/content-dubbing`
- `/conveni-store`
- `/corporate-bank-account-cost`
- `/corporate-site-readiness`
- `/custom-task-list`
- `/daily-judgment`
- `/danshari`
- `/data-backup`
- `/deadline-weight`
- `/decision-check`
- `/deployment-monitoring`
- `/dev/claude-design-importer`
- `/development-achievements`
- `/diet-debates`
- `/digest-queue`
- `/discord-notifications`
- `/dns-domain-manager`
- `/echo-pump`
- `/edge-llm-playground`
- `/election-dashboard`
- `/email-cleanup`
- `/email-templates`
- `/emergency-meeting`
- `/english-reading-curriculum`
- `/english-reading-dashboard`
- `/english-reading-practice`
- `/eval-approval`
- `/family-calendar`
- `/feedback`
- `/flow-city`
- `/focus-capture`
- `/freelance-manager`
- `/gemini-university`（エイリアス）
- `/github-pr`
- `/google-calendar-sync`
- `/growth-acquisition`
- `/growth-acquisition-report`
- `/growth-acquisition-signal`
- `/growth-automation`
- `/growth-share-signal`
- `/habit-tracker`
- `/health-check`
- `/health-coach`
- `/home-budget-planner`
- `/horse-provider-leaderboard`
- `/horse-racing-analysis`
- `/horse-racing-analytics`
- `/horse-racing-bets`
- `/horse-racing/accuracy`
- `/horse-racing/analysis`
- `/horse-racing/bets`
- `/horse-racing/history`
- `/horse-racing/prediction-history`
- `/horse-racing/predictions`
- `/horse-racing/race`
- `/horse-racing/tickets`
- `/horse-racing/today`
- `/import`
- `/invoice-generator`
- `/iq-test`
- `/iq-test-questions`
- `/iq-test-result`
- `/iq-training`
- `/iq-training-drill`
- `/jev-mario-lab`
- `/jibun-api`
- `/jwenv-lab`
- `/kinetic-forge`
- `/knowledge-graph`
- `/krisp-audio-quality`
- `/landing-ab-test`
- `/leave-management`
- `/life-goals`
- `/life-goals-kpi`
- `/line-notifications`
- `/local-business-map`
- `/local-election-schedule`（エイリアス）
- `/local-smart-cleanup`
- `/login`
- `/lumen-path`
- `/maintenance`
- `/manual`
- `/market-intelligence`
- `/mcp-file-search`
- `/meal-log`
- `/medical-notes`
- `/memo-reactions`
- `/memory-search`
- `/mental-health-tracker`
- `/micro-mentors`
- `/mindmap`（エイリアス）
- `/money-forward`
- `/monthly-kpi-dashboard`
- `/musubi`（エイリアス）
- `/my-ai-agent`
- `/my-knowledge-graph`
- `/my-skills`
- `/my-struggle`
- `/neon-showcase`
- `/note-collections`
- `/note-list`
- `/note-navigation`
- `/note-tags`
- `/note-tasks`
- `/notes`（エイリアス）
- `/notification-digest`
- `/notifications`
- `/notion-migration`
- `/offline-secure-mode`
- `/one-in-two-out`（エイリアス）
- `/one-in-two-out-assist`
- `/palm-reading`
- `/payment-channel-ledger`
- `/payment-reminders`
- `/pdf-document-analyzer`（エイリアス）
- `/people-help`
- `/performance-review`
- `/personal-dashboard`
- `/personality-test`
- `/personality-test-result`
- `/philosophy`
- `/platform-release-checklist`
- `/poll-survey`
- `/pomodoro-timer`（エイリアス）
- `/price-tracker`
- `/prison-mode`
- `/privacy`
- `/proactive-form-check`
- `/process-quality-dashboard`
- `/procrastination-reset`
- `/project-gantt`
- `/public-memo`
- `/public/local-election-700`
- `/purchase-log`
- `/quota-dashboard`
- `/referral-program`（エイリアス）
- `/release-notes`
- `/revenue-forecaster`
- `/sea-shelter`
- `/self-touch-tracker`
- `/settings/ai-form-assistant`
- `/settings/ai-share-button`
- `/settings/theme`
- `/shop`
- `/shop/downloads`
- `/shop/hexciv`
- `/shop/product`
- `/site-guide-ai`
- `/slack-notifications`
- `/sobriety-campaign`
- `/social-media-scheduler`（エイリアス）
- `/sound-bloom`
- `/space-sharing`
- `/stats`（エイリアス）
- `/support-tickets`
- `/task-budget-assistant`
- `/team-chat`
- `/terms`
- `/thought-interrupt-diagnosis`
- `/tiger-course-reviews`
- `/tiger-feature-reviews`
- `/tiger-review-status`
- `/tiger-reviewers`
- `/tiger-site-reviews`
- `/tokusho`
- `/tome-deck-studio`
- `/travel-planner`
- `/typing-game`
- `/u`
- `/user-manual`
- `/user-tasks`
- `/vibe-sim-lab`
- `/video-studio`
- `/viral-ad-campaign`
- `/viral-video-generator`（エイリアス）
- `/virtual-organization`
- `/vision-benchmark`
- `/wbs-user-tasks`
- `/weather-widget`
- `/weekly-slip-report`
- `/windows-app`
- `/workflow-templates`
- `/youtube-stats`

## 後続タスクへの接続

- 未準拠ページのトークン移行 第1バッチ: #6926
- 未準拠ページのトークン移行 残りバッチ: #6927
- 準拠チェックのCI組み込み: #6928
- 本棚卸しで判明した「レジストリ未登録 251 件」は、上記バッチの前提として登録・審査を先行させる必要がある。
