# Cohort retention の集計 (#6985)

親 Issue: #6806「解約率 (Churn) 計測ダッシュボード」の分割タスク。
先行タスク #6984（月次 churn の定義と算出クエリ、`docs/CHURN_DEFINITION.md`）
の完了を受け、本書はコホート別 retention の定義を確定し、集計クエリ
(`public.get_cohort_retention(date, integer)`,
`supabase/migrations/20261225090000_cohort_retention.sql`) の仕様を固定する。
ダッシュボード表示そのものは本タスクの範囲外（#6986）。

## 定義

| 用語 | 定義 |
|---|---|
| 有料購読者 (paid subscriber) | `public.billing_subscriptions` の行で `tier IN ('pro', 'team')` のもの。月次 churn (`get_monthly_churn`) と同一の有料集合 |
| コホート月 C | 有料購読者が作成された UTC の暦月。`p_cohort_month` にはコホート月内の任意の日付を渡す |
| `cohort_size` | 月 C 内に作成された有料購読者数 |
| `month_offset` k | コホート月からの経過月数（0 = コホート月そのもの）。`p_max_months`（既定 12、0〜36 にクランプ）まで 1 行ずつ返す |
| `retained_subscribers` (k) | コホートのうち、月 C+k の末日時点で未解約の者。未解約とは `status <> 'canceled'`、または解約記録時刻 `updated_at` が月 C+k+1 の開始以降であること |
| `retention_rate` (k) | `retained_subscribers / cohort_size`。`cohort_size = 0` のときは NULL（0% ではなく「定義不能」） |

### 解約として数えないもの

月次 churn と同じ扱いとする。

- `past_due`（支払い失敗）: 解約ではないため retained に数える。
- `cancel_at_period_end = true`（期間末解約予約）: 実際に
  `status = 'canceled'` になるまでは retained に数える。
- `trialing` / `incomplete`: 有料 tier であればコホートに数え、
  `canceled` になるまでは retained に数える。
- コホート月内に加入して同月内に解約した者: `month_offset = 0` の
  retained には数えない（同月内離脱が retention 0 か月目に現れる）。

## 使い方

```sql
-- 2026年1月コホートの 0〜12 か月 retention
SELECT * FROM public.get_cohort_retention(DATE '2026-01-01');
-- 0〜3 か月だけ見る（p_cohort_month は月内の任意の日付でよい）
SELECT * FROM public.get_cohort_retention(DATE '2026-01-20', 3);
```

戻り値は `month_offset` 0 から `p_max_months` まで 1 行ずつ:

| 列 | 型 | 意味 |
|---|---|---|
| `cohort_month` | `date` | コホート月の初日 (UTC) |
| `cohort_size` | `integer` | コホート人数 |
| `month_offset` | `integer` | コホート月からの経過月数 |
| `retained_subscribers` | `integer` | 月 C+k 末時点で未解約の人数 |
| `retention_rate` | `numeric` | retained / cohort_size。コホート人数 0 の場合は NULL |

### 計算例

2026年1月コホートが有料 4 名で、うち 1 名が同月内、1 名が2月内に解約し、
残り 2 名が継続している場合:

| month_offset | retained_subscribers | retention_rate |
|---|---|---|
| 0 | 3 | 0.75 |
| 1 | 2 | 0.5 |
| 2 以降 | 2 | 0.5 |

この数値例は `test/sql/cohort_retention_test.sql` のフィクスチャで検証している。

## 権限

- 関数 `public.get_cohort_retention(date, integer)` は `SECURITY DEFINER` で、
  `public.is_user_admin((SELECT auth.uid()))` が true の管理者にのみ実数を返す。
- 非管理者には行レベルの課金情報を漏らさないため、全行 0 / 0 / NULL を返す
  （`get_monthly_churn()` と同じ方式）。
- `PUBLIC` からの EXECUTE は剥奪し、`authenticated` にのみ付与する。

## 既知の制限（定義ではなくデータモデルの制限）

- `billing_subscriptions` はユーザー 1 人につき 1 行の現在状態テーブルであり、
  履歴テーブルではない。そのため解約時刻は `updated_at`（Stripe webhook が
  `canceled` を記録した時刻）で近似する。
- 解約後に再加入すると行が上書きされ、過去の解約は遡って数えられない。
  retention は「現時点の行から再構成できる範囲」で算出する値であり、
  完全な履歴ベースの retention が必要になった場合は購読イベント履歴テーブルの
  追加が別途必要になる。
- 本番の Stripe 課金が go-live していない間（#3639）は有料購読者が存在しない
  ため、実データでは `cohort_size = 0` / `retention_rate = NULL` になる。
  これは定義・クエリの欠陥ではなく、入力データがまだ無い状態である。
  定義・クエリ・テストは本番データに依存せず本タスクで完結する。
