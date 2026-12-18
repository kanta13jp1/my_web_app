# Churn 定義と月次 churn 算出 (#6984)

親 Issue: #6806「解約率 (Churn) 計測ダッシュボード」の分割タスク。
本書は churn の定義を確定し、月次 churn を算出するクエリ
(`public.get_monthly_churn(date)`,
`supabase/migrations/20261218020000_monthly_churn.sql`) の仕様を固定する。
ダッシュボード表示そのものは本タスクの範囲外（別分割タスク）。

## 定義

| 用語 | 定義 |
|---|---|
| 有料購読者 (paid subscriber) | `public.billing_subscriptions` の行で `tier IN ('pro', 'team')` のもの。`public.get_billing_paid_conversion_summary()` が MRR 集計に使う有料集合と同一 |
| 月 M | UTC の暦月。`p_month` には対象月内の任意の日付を渡す |
| 月初購読者数 `subscribers_at_start` | 月 M の開始時点より前に作成され (`created_at < M月初`), かつ M より前に解約済みでない有料購読者。解約済みとは `status = 'canceled'` かつ `updated_at < M月初` |
| 月内解約者数 `churned_subscribers` | 月初購読者のうち、`status = 'canceled'` で、解約が記録された時刻 `updated_at` が月 M の範囲内 (`M月初 <= updated_at < 翌月初`) にある者 |
| 月次 churn 率 `churn_rate` | `churned_subscribers / subscribers_at_start`。`subscribers_at_start = 0` のときは NULL（0% ではなく「定義不能」） |

### 解約として数えないもの

- `past_due`（支払い失敗）: まだ解約ではないので月初購読者に数え、解約には数えない。
- `cancel_at_period_end = true`（期間末解約予約）: 実際に `status = 'canceled'`
  になるまでは解約に数えない。
- `trialing` / `incomplete`: 有料 tier であれば月初購読者に数えるが、
  `canceled` になるまでは解約に数えない。
- 月内に加入して同月内に解約した者: 月初購読者ではないため分子・分母の
  どちらにも数えない（同月内離脱は月次 churn とは別指標であり、本定義には含めない）。

## 使い方

```sql
-- 2026年1月の月次 churn
SELECT * FROM public.get_monthly_churn(DATE '2026-01-01');
-- p_month は月内の任意の日付でよい（同じ結果になる）
SELECT * FROM public.get_monthly_churn(DATE '2026-01-20');
```

戻り値は常に行 1 件:

| 列 | 型 | 意味 |
|---|---|---|
| `month_start` | `date` | 対象月の初日 (UTC) |
| `subscribers_at_start` | `integer` | 月初購読者数 |
| `churned_subscribers` | `integer` | 月内解約者数 |
| `churn_rate` | `numeric` | 月次 churn 率。月初購読者数が 0 の場合は NULL |

### 計算例

月初有料購読者 5 名、そのうち 2 名が月内に `canceled` になった場合:
`subscribers_at_start = 5`, `churned_subscribers = 2`, `churn_rate = 0.4` (40%)。
この数値例は `test/sql/monthly_churn_test.sql` のフィクスチャで検証している。

## 権限

- 関数 `public.get_monthly_churn(date)` は `SECURITY DEFINER` で、
  `public.is_user_admin((SELECT auth.uid()))` が true の管理者にのみ実数を返す。
- 非管理者には行レベルの課金情報を漏らさないため、0 / 0 / NULL の行を返す
  （`get_billing_paid_conversion_summary()` と同じ方式）。
- `PUBLIC` からの EXECUTE は剥奪し、`authenticated` にのみ付与する。

## 既知の制限（定義ではなくデータモデルの制限）

- `billing_subscriptions` はユーザー 1 人につき 1 行の現在状態テーブルであり、
  履歴テーブルではない。そのため解約時刻は `updated_at`（Stripe webhook が
  `canceled` を記録した時刻）で近似する。
- 解約後に再加入すると行が上書きされ、過去の解約は遡って数えられない。
  churn は「現時点の行から再構成できる範囲」で算出する値であり、
  完全な履歴ベースの churn が必要になった場合は購読イベント履歴テーブルの
  追加が別途必要になる。
- 本番の Stripe 課金が go-live していない間（#3639）は有料購読者が存在しない
  ため、実データでは `subscribers_at_start = 0` / `churn_rate = NULL` になる。
  これは定義・クエリの欠陥ではなく、入力データがまだ無い状態である。
  定義・クエリ・テストは本番データに依存せず本タスクで完結する。
