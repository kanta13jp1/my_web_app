# ADR: LP A/B テスト基盤として PostHog を選定し、割り付けは自前サービス + Supabase を正とする

Date: 2026-12-18
Status: Accepted

## Context

親 Issue #6801「LP A/B テスト基盤導入」は候補として「GrowthBook / Amplitude experiment」を
挙げていた。本 Issue #6973 は、その比較・選定と根拠の記録のみをスコープとする
(= 割り付けロジックの実装変更や新規 SDK 導入は本判断には含まない)。

判断時点 (origin/main `a31f19a2975ec7fa919737400374397a186b003d`) で、リポジトリには
既に次の LP 実験基盤が存在し、本番運用の前提になっている:

- **割り付け (自前)**: `lib/services/landing_conversion_experiment_service.dart` の
  `LandingConversionExperimentService` が仮説 h01〜h10 と control / treatment の
  2 バリアントを管理する。割り付けは `SharedPreferences` に永続化され、検証用に
  URL パラメータ `lp_hypothesis` / `lp_variant` による override も持つ。
- **イベント形式**: `lp_exp_hXX_{control|treatment}_{stage}` 形式の event key。
  stage は同サービスの `supportedStages` が所有し、成果指標は `signup_complete`。
- **正のデータ (source of truth)**: Supabase。`docs/LP_CONVERSION_ANALYTICS.md` が
  「LP views / 実験イベント / 登録完了の正は Supabase」と定めている。
- **分析ミラー (導入済み)**: PostHog。`pubspec.yaml` に `posthog_flutter: ^5.53.0` が
  既に入り、`lib/services/landing_conversion_analytics.dart` の
  `PostHogLandingConversionAnalytics` が同一イベントを `landing_conversion_stage`
  として PostHog へ送る。`POSTHOG_PROJECT_TOKEN` が無い場合は no-op になり、
  LP・認証・Supabase 計測を阻害しない。
- **プライバシー境界 (実装済み)**: PostHog へ送るプロパティは `path` / `viewport` /
  `utm_source` / `utm_medium` / `utm_campaign` / `referral_present` の allowlist のみ。
  `identify` は呼ばず、person profiles・autocapture・自動 page view・session replay・
  surveys・feature-flag イベントは無効化されている。
- **未導入**: GrowthBook / Amplitude / Firebase Analytics の SDK は `pubspec.yaml` に
  存在しない。Firebase は Hosting 配信のみに使っている。

つまり不足しているのは計測の仕組みではなく、「どのツールを標準とみなすか」の
決定記録だった。新規ツールを足す判断は、この既存構成との重複を正当化できる場合に限る。

## Decision

**LP A/B テストの実験基盤として PostHog を選定する。GrowthBook と Amplitude Experiment は導入しない。**

守るべきルール:

1. **分析・実験レポートの標準は PostHog** とする。ファネルは仮説 (`hypothesis_id`) と
   `variant` で絞り、成果は `signup_complete`、モバイル / デスクトップは分けて見る
   (= `docs/LP_CONVERSION_ANALYTICS.md` の Analysis 手順を正とする)。
2. **割り付けの正は当面、現行の `LandingConversionExperimentService` を維持する。**
   PostHog の feature flag による割り付けへは本 ADR では移行しない。現在の adapter は
   feature-flag イベントを無効化しており、これを有効化する場合は別 Issue + 別 ADR で
   プライバシー境界と割り付け一貫性を再審査する。
3. **勝敗確定の正は Supabase** とする。PostHog の結果だけで treatment の勝者を確定せず、
   採用前に Supabase 側の数値で裏取りする。
4. **新規 SDK を追加しない。** GrowthBook / Amplitude 用の依存・計測タグ・データ移行を
   本決定に基づく後続作業として起票しない。
5. **プライバシー境界を維持する。** プロパティ allowlist、`identify` 不使用、person profiles
   無効を崩す変更は本 ADR の対象外であり、別途レビューを要する。

### 比較表

| 観点 | PostHog (採用) | GrowthBook | Amplitude Experiment | 自前 + Supabase のみ |
|---|---|---|---|---|
| 既存構成との適合 | 既に SDK 導入済み・イベント送信済み。追加実装ほぼ 0 | 新規 SDK + 割り付け移行が必要で自前割り付けと二重管理になる | Amplitude Analytics 自体が未導入で、計測基盤ごと新規採用になる | 既存どおりだが分析は自前集計のまま |
| 運用負荷 (ソロ運用) | 既存の hosted 構成を継続。セルフホスト不要 | Cloud なら新規ベンダー管理、セルフホストならサーバー運用が増える | 新規ベンダーの契約・権限・請求管理が増える | 最小。ただし集計・可視化の手作業が残る |
| 分析機能 | ファネル / セグメント分析が既存イベントで即利用可能 | 実験統計に強いが、本プロジェクトの LP 規模では過剰 | 実験機能は強いが Analytics 前提でロックインが大きい | 統計検定・ファネル可視化を自前で賄う必要がある |
| プライバシー | allowlist + 無効化設定が実装・検証済み | 導入時に同等の境界を新規に設計・検証する必要がある | 新規にデータ送信範囲の設計・検証が必要 | 送信先が増えない点は最良だが、PostHog ミラーの利点も捨てることになる |
| ベンダーロックイン / 移行コスト | イベントの正は Supabase に残るため、分析先の差し替えが可能 | flag 定義が移行対象に増える | 計測基盤ごと依存し差し替えコストが高い | なし |

## Consequences

- 追加コスト・追加 SDK・データ移行なしに、LP 実験の分析基盤が「標準ツールあり」の
  状態になる。後続の LP 実験 Issue は本 ADR を前提に起票できる。
- 割り付け (自前) と分析 (PostHog) と正のデータ (Supabase) の役割分担が明文化され、
  「PostHog を入れたから割り付けも移す」といった無審査の拡張を止められる。
- GrowthBook の高度な実験管理 / feature flag 管理は得られない。同時実験数の増加や
  LP 以外への flag 管理拡大が現実になった時点で、本 ADR を Superseded とする
  再評価 ADR を起票する (下記トリガー)。
- Amplitude の実験機能は使わない。将来 Amplitude を別目的で採用する場合も、
  本 ADR の選定は自動では変わらない。
- 再評価トリガー: (1) 同時に回す実験が増え逐次検定・多変量実験が必要になった、
  (2) feature flag の管理対象が LP 以外に広がった、(3) PostHog の料金・利用条件が
  変わり継続が不利になった、(4) PostHog 障害が LP 計測の継続を妨げた。

## Alternatives considered

- **GrowthBook**: OSS でセルフホスト可能、実験 + feature flag に強い。却下理由 =
  新規 SDK と割り付け移行で自前割り付けと二重管理になり、ソロ運用の負荷に見合わない。
  flag 管理が LP 以外へ広がる局面で再評価する。
- **Amplitude Experiment**: 実験機能自体は強力。却下理由 = 前提となる Amplitude Analytics
  が未導入で、計測基盤の新規採用・データ移行・ベンダーロックインが発生する。
  既に動いている PostHog ミラーを置き換える根拠がない。
- **Firebase A/B Testing (Remote Config)**: Firebase は Hosting のみ利用で Analytics SDK は
  未導入。却下理由 = Web LP 向けに新規 SDK と計測体系を足すことになり、PostHog に対する
  優位が本プロジェクトの規模では確認できない。
- **自前 + Supabase のみで完結 (PostHog を使わない)**: 送信先を増らさない点は利点だが、
  既にプライバシー境界付きで導入済みのファネル分析を捨てることになるため却下。
  正のデータは引き続き Supabase に置くため、この利点の大半は採用案でも保たれる。

## Links

- WBS task: `3fe22123-f06a-4424-ab01-57a6dde2b599` (親 #6801 の WBS 連携)
- GitHub Issue: #6973 (親: #6801)
- 原則 docs: [`../LP_CONVERSION_ANALYTICS.md`](../LP_CONVERSION_ANALYTICS.md)
- 関連 ADR: [`2026-06-05-flutter-web-supabase-firebase-stack.md`](2026-06-05-flutter-web-supabase-firebase-stack.md)
- 実装の現状: `lib/services/landing_conversion_experiment_service.dart` /
  `lib/services/landing_conversion_analytics.dart` / `pubspec.yaml` (`posthog_flutter`)
