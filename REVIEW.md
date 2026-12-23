# Code Review Guide

Claude Code v2.1.333 で追加された root `REVIEW.md` 対応を採用し、ローカル
`/code-review` と人間・AIレビューの共通基準として本書を用いる。

## Review priorities

1. Correctness: 仕様、境界条件、エラー処理、後方互換性を確認する。
2. Security and privacy: 認証、認可、RLS、秘密情報、個人情報、外部送信を確認する。
3. Data safety: migration、冪等性、再試行、ロールバック、既存データへの影響を確認する。
4. Verification: 変更範囲に見合うテスト、CI、実機または本番確認の証跡を確認する。
5. Operability: ログ、監視、アラート、障害時の切り戻し手順を確認する。
6. Maintainability: 重複、過剰な抽象化、命名、文書との整合を確認する。

## Required PR evidence

- 変更目的と対象Issueを明記する。
- テスト結果は、実行したコマンドまたはCIジョブと結果を具体的に書く。
- 高リスク変更では Security、Rollback、Data migration、Prod smoke、
  Observability、Verification を記載し、Blocking findings は `0` または
  `none` のどちらかで明記する。
- E2Eを追加しない場合は、対象外である理由と代替検証を明記する。
- 未確認事項を完了扱いせず、残作業と担当を明記する。

## Review conduct

- 指摘は、再現条件、影響、修正案をセットで書く。
- スタイルだけの指摘と、動作・安全性に影響する指摘を区別する。
- 既存の失敗と本PRで導入された失敗を切り分ける。
- 承認は、必須チェックが成功し、未解決のblocking findingがない場合に行う。
- ゲートを回避するために、テスト削除、閾値緩和、例外追加を行わない。

## Adoption decision

- Decision: adopt
- Source: Claude Code v2.1.333, `docs/ai-tool-changelog/2026-12.md`
- GitHub issue: #6549
- Cross-instance PR candidate: 本PRで root `REVIEW.md` を追加するため、追加の
  cross-instance PR は不要。
- CLAUDE.md routing matrix: 本書はレビュー専用であり、既存の役割分担を変更しないため
  routing matrix の更新は不要。
