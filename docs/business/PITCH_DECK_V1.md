# Pitch Deck v1.0（日本語版・英語版）

Status: Approved
Approved: 2026-12-24（承認日）
GitHub issue: #6799（Issue番号）
Review trigger（見直し条件）: 売上が初めて発生したとき、調達額・使途を決定したとき、対象ユーザー像（#6745）が確定したとき、または四半期ごと
Scope: Sequoia template準拠の12スライド構成を文書化したもの。デザイン済みスライドファイルの制作と外部送付は含まない。

## 数値の扱い（最重要ルール）

- 本書の数値は、実測・既知の値（測定日を併記）か、「仮定」と明記したものだけを用いる。
- ユーザー数、継続率、市場規模などの未測定値を実績のように書かない。
- 創業者個人の財務状況を含むため、外部送付前に開示範囲を創業者が判断する。

## Slide 1: Title / 表紙

- JP: my_web_app — 個人の資産・タスク・学びを1か所で管理する、AIエージェントと共に毎日育てるWebアプリ。
- EN: my_web_app — a web app for personal assets, tasks, and learning, improved daily with AI agents.
- 現状の一言: 本番稼働中（v1.0.2779、2026-12-24朝時点）、売上はまだ0。

## Slide 2: Problem / 課題

- JP: 個人の資産、借入、タスク、学習記録は複数のアプリと紙に分散し、全体像を把握できない。
- JP: 特に負債を抱えた個人は、残高・返済日・目標までの距離を毎日確認する手段を持たない。
- EN: Personal assets, debts, tasks, and learning records are scattered across apps and paper.
- EN: People carrying debt have no daily view of balances, due dates, and distance to their goal.
- 注意: 課題の普遍性は仮定であり、対象ユーザー10名へのヒアリング（#6745）で検証する。

## Slide 3: Solution / 解決策

- JP: 資産管理、WBSタスク、選挙データ、ゲーム、電子書籍ストアを1つのWebアプリに統合する。
- JP: AIエージェントが毎日の記録・集計・改善提案を担い、利用者の手間を最小化する。
- EN: One web app unifying asset management, WBS tasks, election data, games, and an ebook store.
- EN: AI agents handle daily recording, aggregation, and improvement proposals.

## Slide 4: Product / プロダクト

- JP: 資産管理（口座・負債・純資産の推移）、WBS/Issue連携、選挙データ、毎日1本のゲーム、電子書籍ストアを本番提供中。
- JP: ほぼ毎日更新しており、修正は本番確認後にプロモーション動画とX投稿で公開している。
- EN: Live in production: asset management, WBS/issue tracking, election data, a daily game, and an ebook store.
- EN: Updated almost daily; fixes are verified in production and announced publicly.

## Slide 5: Market / 市場

- JP: 市場規模は未算定。市場規模の3階層（全体・対象・獲得可能）は対象ユーザー像の確定後に、出典付きで算定する。
- JP: 仮定: 「資産とタスクをAIと一緒に管理したい個人開発者・副業層」を初期市場とする。
- EN: Market size is not yet calculated; the three market-size layers (total, serviceable, obtainable) will be derived with sources after persona validation.
- EN: Assumption: the initial market is solo developers and side-business operators who want AI-assisted self-management.

## Slide 6: Business Model / 収益モデル

- JP: 仮定の収益源は、サポーター課金、電子書籍販売、将来のサブスクリプションの3つ。
- JP: 現時点の売上は0円。電子書籍は5冊を出品済みだが、有料販売は0冊（2026-12-23時点）。
- EN: Hypothesized revenue: supporter payments, ebook sales, and a future subscription.
- EN: Revenue to date is zero; five ebooks are listed with no paid sales yet (as of 2026-12-23).

## Slide 7: Traction / 実績（実測のみ）

- JP: 本番バージョン v1.0.2779（2026-12-24朝時点）。open Issueは236件（2026-12-23、Batch 15完了時点）。
- JP: X（@kanta13jp1）認証済みフォロワー506人（2026-12-21時点）、直近28日インプレッション約120万。
- JP: ユーザー数・継続率は未測定であり、本書では主張しない。
- EN: Production v1.0.2779 (2026-12-24); 236 open issues (2026-12-23).
- EN: 506 verified X followers (2026-12-21) and roughly 1.2M impressions in 28 days.
- EN: User counts and retention are not yet measured and are not claimed here.

## Slide 8: Competition / 競合

- JP: 競合カテゴリは、家計簿・資産管理アプリ、タスク管理ツール、ノートアプリの3つ。
- JP: 差別化の仮定は「AIエージェントが記録と改善を毎日回す」運用そのものであり、検証はこれから。
- EN: Competitor categories: household-budget/asset apps, task managers, and note apps.
- EN: Hypothesized differentiation is the daily AI-agent operating loop itself; still to be validated.

## Slide 9: Team / チーム

- JP: 創業者1名（個人開発者）が、複数のAIエージェント（Muse、Antigravity、Codex、Claude Code）と分担して開発・運用する。
- JP: CTO / VPoE等の採用要件は別文書（#6887）で定義済み。現時点で従業員はいない。
- EN: A solo founder-developer working with multiple AI agents (Muse, Antigravity, Codex, Claude Code).
- EN: Hiring requirements for CTO/VPoE are defined separately (#6887); there are no employees yet.

## Slide 10: Financials / 財務（正直な開示）

- JP: 会社としての財務諸表は未整備。売上0円のため、損益の実績は存在しない。
- JP: 創業者個人の純資産は −7,553,903円（総資産193,338円／総負債7,747,241円、2026-12-23時点）。
- JP: 創業者の目標は純資産1,000万円であり、目標まで17,553,903円。資産管理機能はこの実体験から生まれた。
- EN: No company financial statements exist yet; revenue is zero.
- EN: The founder's personal net assets are −¥7,553,903 as of 2026-12-23, against a ¥10,000,000 goal.
- EN: The asset-management product was born from this firsthand experience.

## Slide 11: The Ask / 調達希望

- JP: 調達額は未決定。決定前に、使途（開発継続、インフラ、法務・会計整備）と到達マイルストーンを数値化する。
- JP: Seed投資家候補リストは別文書（#6807）で整理する。接点のない先への一斉送付はしない。
- EN: The raise amount is undecided; use of funds and milestones will be quantified before any outreach.
- EN: Seed investor candidates are tracked separately (#6807); no mass unsolicited outreach.

## Slide 12: Roadmap / ロードマップとリスク

- JP: 直近のマイルストーンは、最初の有料ユーザー1名の獲得（#6745）と、売上発生の証跡確認。
- JP: 主要リスクは、単独開発者への依存、売上ゼロの継続、個人負債の返済負担である。
- JP: 各リスクへの対策は、AIエージェントによる運用自動化、毎日の改善ループ、返済計画の可視化とする。
- EN: The next milestone is the first paying user (#6745) with verified payment evidence.
- EN: Key risks: solo-founder dependency, continued zero revenue, and personal debt burden.

## 運用ルール

- スライド化する際は、本書の数値と「仮定」表記をそのまま引き継ぐ。
- 実測値が更新されたら、測定日とともに本書を改訂してから外部に出す。
- 英語版は日本語版の翻訳であり、英語版だけに強い主張を足さない。
