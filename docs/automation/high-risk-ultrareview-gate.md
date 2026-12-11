# 高リスクPRの検証記録

高リスクPRでは、必須の AI Review Gate と通常CIに加え、PR本文に変更の影響と確認方法を記録する。2026-11-30の所有者指示により、有料のClaude UltraReview実行ジョブと手動起動の入力欄を廃止した。このチェックではPR本文を検査する。

高リスクの判定には変更ファイル、ラベル、PRタイトルと本文を使用する。DBマイグレーション、認証、決済、公開設定、デプロイ、権限などが対象。認証、DB/RLS、課金、外部公開、権限、秘密情報、一括実行の変更に必要な人間の確認は AGENTS.md に従って記録する。

## PR本文の例

各欄は実際の変更に合わせて書く。対象外の欄には、その理由を書く。未解決のブロッキング指摘がある場合は解決後に更新する。

```markdown
## High-risk review evidence
- Security: 既存の認証とアクセス制御を対象ルートで検証した。
- Rollback: このPRをrevertして直前の配信手順を実行する。
- Data migration: この変更にDBスキーマの更新はない。
- Prod smoke: 配信後、ログアウト状態で対象ページにアクセスする。
- Observability: 配信ログと対象ルートのエラー件数を確認する。
- Verification: 実行したテスト名と結果、または検証ログのURLを記載する。
- Blocking findings: none
```

PR本文の下書きはテスト実行前にも検査できる。

```bash
python -B scripts/check_high_risk_ultrareview_gate.py --body-file pr.md --changed-files changed-files.txt
```

実装のファイル名は既存のレビュー入力分類から参照される。通常の構造化レビューについては [AI Review Gate](solo-ai-review-gate.md) を参照。
