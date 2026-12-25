# Delegation Packet 形式定義 — 3レーン設計レビュー引継ぎ契約 (#6899)

## 1. 概要

親 Issue #6718「3レーン協調によるクロスエージェント設計レビュー自動化」は、
L1（企画/UI探索）・L2（実装/テスト）・L3（設計/アーキレビュー）の間で
作業を引き継ぐ際の契約（Delegation Packet）と、レーン間インターフェースの
整合性を担保することを求める。本書はその分割子タスク #6899 として、
Delegation Packet のスキーマと必須項目を確定する。

- 機械可読スキーマ: `docs/schemas/delegation_packet.schema.json`
  （JSON Schema draft 2020-12）
- 検証可能な例: `docs/schemas/examples/delegation_packet.example.json`
- 既存定義との関係: `docs/AGENT_DELEGATION_PROTOCOL.md`（Issue #1568）が
  定める2インスタンス運用の Delegation Packet を正とし、本書はその項目の
  意味を変えずに、3レーンの引継ぎで必要になる項目（レーン識別・種別・
  受け入れ条件・インターフェース契約・TBD の機械可読表現）を追加する。

### レーンの定義

| レーン | 役割 | 主な成果物 |
| --- | --- | --- |
| L1 | 企画 / UI探索 | 企画メモ、UI探索結果、インターフェース契約の初版 |
| L2 | 実装 / テスト | 実装 PR、テスト結果、検証ログ |
| L3 | 設計 / アーキテクチャレビュー | 設計判断、レビュー結果、差し戻し条件 |

レーンはレビューと引継ぎの役割であり、新しいトップレベルインスタンスでは
ない。実行主体は引き続き `docs/AGENT_DELEGATION_PROTOCOL.md` の
2インスタンス（Claude Code #1 / Codex #1）と、その配下の guarded subagent
に限る。保護対象の判断（決済・セキュリティ・権限・本番データ等）は同文書の
ルーティングゲートに従い、L3 のレビューを経る。

### 本書の範囲外（後続の子タスク）

- Packet の不整合を自動検出するチェックの実装: #6900
  （前提として本書の検証ルール V-01〜V-11 を実装対象とする）
- 3レーン設計レビューの自動実行フロー: #6901

## 2. パケットの表現形式

Delegation Packet は次の2形式を持ち、両者は同一の項目集合を表す。

1. **JSON 形式**（機械可読）: `docs/schemas/delegation_packet.schema.json`
   に準拠する JSON オブジェクト。自動チェック（#6900）と自動実行
   フロー（#6901）はこちらを入力とする。
2. **Markdown 形式**（人間可読）: Issue コメントや PR 本文に貼る形式。
   項目名は `docs/AGENT_DELEGATION_PROTOCOL.md` の既存テンプレートを
   そのまま使い、本書で追加した項目を足したもの（§6）。

未知の項目を含むパケットは無効とする（JSON 形式では
`additionalProperties: false`）。未知の値がある項目は空欄にせず、
§5 の TBD ルールに従う。

## 3. フィールド定義

必須 = パケット発行時点で必ず存在すること。条件付き必須 = 特定の
種別・レーンでのみ必須になること（§4）。

| # | フィールド (JSON) | Markdown 項目名 | 型 | 必須 | 説明 |
| --- | --- | --- | --- | --- | --- |
| 1 | `packetVersion` | Packet version | string (semver) | 必須 | 本形式定義のバージョン。1.x のパケットは 1.x のスキーマで検証できること |
| 2 | `packetId` | Packet ID | string (UUID) | 必須 | パケットの一意識別子。引継ぎ1回につき1パケット。差し戻し・訂正は新しいパケットを発行し `supersedesPacketId` で前任を指す |
| 3 | `createdAt` | —（発行日時） | string (date-time) | 必須 | 送信レーンが発行した ISO 8601 日時 |
| 4 | `kind` | Kind | enum | 必須 | `handoff` / `review_request` / `review_result` / `rework_request`（§4） |
| 5 | `fromLane` | From lane | enum `L1`/`L2`/`L3` | 必須 | 送信レーン |
| 6 | `toLane` | To lane | enum `L1`/`L2`/`L3` | 必須 | 受信レーン。`fromLane` と異なること |
| 7 | `issueNumber` | WBS / Issue | integer (>= 1) | 必須 | 対象 GitHub Issue 番号 |
| 8 | `wbsTaskId` | WBS / Issue | string | 任意 | WBS 連携 Issue の場合の WBS タスク ID |
| 9 | `objective` | Objective | string | 必須 | 受信レーンが達成すべきことを、検証可能な1文で |
| 10 | `currentOwner` | Current owner | string | 必須 | 引継ぎ後の責任主体（Claude Code #1 / Codex #1 / User / Automation） |
| 11 | `dueDate` | Due date | string (date) | 必須 | 期限（YYYY-MM-DD）。未定の扱いは §5 |
| 12 | `branch` | Branch | string | 必須 | 作業ブランチ |
| 13 | `worktree` | Worktree | string | 必須 | 作業 worktree のパスまたは識別子 |
| 14 | `allowedWriteSet` | Allowed write set | string[] (1件以上) | 必須 | 書き込みを許可するパス・領域 |
| 15 | `prohibitedWriteSet` | Prohibited write set | string[] | 必須 | 書き込みを禁止するパス・領域。禁止が無くても空配列で必ず置く |
| 16 | `requiredValidation` | Required validation | string[] (1件以上) | 必須 | 返却前に実行し結果を報告する検証コマンド・確認 |
| 17 | `expectedOutput` | Expected output | string | 必須 | 送信レーンが期待する成果物（PR、設計メモ、レビュー結果等） |
| 18 | `acceptanceCriteria` | Acceptance criteria | string[] (1件以上) | 必須 | 成果物を受け入れる検証可能な条件。受信側の自己申告ではなく、送信側・レビュー側が判定できる形で書く |
| 19 | `artifacts` | Artifacts | object[] | 必須 | 受信レーンが必要とする入力・参照（種別 `type` と `uri`）。無くても空配列で必ず置く |
| 20 | `interfaceContracts` | Interface contracts | object[] | 条件付き必須 | レーン間で合意するインターフェース（名称 `name`、内容 `description`、任意で `version`）。L1 発のパケットでは1件以上必須 |
| 21 | `riskTriggers` | Risk triggers that must return to Claude Code | string[] | 必須 | 受信レーン内で決めず L3 レビューまたは判断責任者へ戻す条件。既知の条件が無ければ空配列とし、項目自体は省略しない |
| 22 | `subagentPlan` | Subagent plan | string | 任意 | `none`、または guarded subagent の役割・範囲・予算・返却契約（`docs/SUBAGENT_ORCHESTRATION_POLICY.md`） |
| 23 | `memoryHygiene` | Memory/disk hygiene action for this session | string | 任意 | このセッションで期待するメモリ/ディスク衛生アクション |
| 24 | `tbdFields` | TBD fields | object[] | 条件付き必須 | 値が未定の項目がある場合に必須（§5）。各要素は `field` と `decisionOwner` を持ち、任意で `dueDate`（判断期限）を持つ |
| 25 | `supersedesPacketId` | Supersedes packet | string (UUID) | 任意 | このパケットが置き換える前任パケットの `packetId` |
| 26 | `result` | Result Contract | object | 条件付き必須 | 作業の返却内容。内訳は §7。`kind` が `review_result` の場合と、L3 発のパケットでは必須 |

`allowedWriteSet` と `prohibitedWriteSet` は重なってはならない
（検証ルール V-07）。書込み境界の運用（片方のタスクを両インスタンスに
分ける場合は書込み集合を互いに素にする等）は
`docs/AGENT_DELEGATION_PROTOCOL.md` の Write Boundary に従う。

## 4. 種別（kind）とレーン遷移の必須要件

| kind | 用途 | 追加の必須要件 |
| --- | --- | --- |
| `handoff` | 次レーンへ作業を渡す | なし（§3 の必須項目のみ） |
| `review_request` | L3 へ設計/アーキレビューを依頼する | `artifacts` にレビュー対象（PR・設計メモ等）を1件以上含める |
| `review_result` | レビュー結果を依頼元へ返す | `result` 必須 |
| `rework_request` | 修正を求めて差し戻す | `supersedesPacketId` で対象パケットを指し、`acceptanceCriteria` に修正後に満たすべき条件を書く |

レーン遷移ごとの要点:

- **L1 → L2**: `interfaceContracts` 1件以上必須。UI の入力/出力、
  対象ルート、データ契約など、実装が依存する合意を L1 が明示する。
- **L2 → L3**: `kind` は通常 `review_request`。レビュー対象の PR を
  `artifacts` に含め、`requiredValidation` に実施済み・実施予定の
  検証を書く。
- **L3 → L1 / L3 → L2**: `result` 必須。設計判断と根拠を
  `result.validationResult` に、残るリスクを `result.remainingRisk`
  に書く。差し戻しは `kind: rework_request` を併用するのではなく、
  新しいパケットとして発行する。
- **L2 → L1**: 実装で判明した企画・UI 上の不整合を戻す場合に使う。
  不整合の内容を `artifacts`（種別 `other` 等）で参照できるようにする。
- **L1 → L3**: 実装前の設計レビュー依頼。`kind: review_request` とし、
  企画メモを `artifacts` に含める。

同一レーン宛のパケット（`fromLane` == `toLane`）は無効とする。
レーン内の作業分担は Delegation Packet ではなく、guarded subagent の
運用（`docs/SUBAGENT_ORCHESTRATION_POLICY.md`）で扱う。

## 5. TBD ルール

既存プロトコルの規則「未知の項目は `TBD` と書き、その判断の責任者を
割り当てる」を、本形式では次のように表現する。

- **Markdown 形式**: 値の代わりに `TBD` と書き、判断責任者を併記する。
- **JSON 形式**: 対象フィールドにはプレースホルダを入れず、
  `tbdFields` に `{field, decisionOwner}` を1件追加する。期限のある
  判断は `dueDate` も付ける。必須フィールド自体を欠落させることは
  TBD の表現として認めない（検証ルール V-10）。

## 6. Markdown 形式テンプレート

既存テンプレート（`docs/AGENT_DELEGATION_PROTOCOL.md`）に、本書の
追加項目（Packet version / Packet ID / Kind / From lane / To lane /
Acceptance criteria / Artifacts / Interface contracts / TBD fields /
Supersedes packet）を加えた完全形:

```markdown
## Delegation Packet

- Packet version: 1.0.0
- Packet ID: ce2a0c1a-efab-414a-8444-ca33388978b4
- Kind: handoff
- From lane: L1
- To lane: L2
- WBS / Issue: #6899
- Due date: 2026-12-20
- Current owner: Codex #1
- Objective: Delegation Packet の形式定義を確定する。
- Branch: feat/issue-6899-delegation-packet-schema
- Worktree: C:\tmp\mwa-issue6899
- Allowed write set: docs/DELEGATION_PACKET_SCHEMA_SPEC.md, docs/schemas/
- Prohibited write set: lib/, supabase/, .github/workflows/
- Required validation: JSON Schema 検証（例示パケット）
- Expected output: スキーマ文書と JSON Schema を含む docs-only PR
- Acceptance criteria: スキーマ文書が確定すること; 例示パケットが検証を通過すること
- Artifacts: #6899, docs/AGENT_DELEGATION_PROTOCOL.md
- Interface contracts: Delegation Packet JSON form v1.0.0
- Risk triggers that must return to Claude Code: 既存プロトコルの項目の意味を変える必要が生じた場合
- Memory/disk hygiene action for this session: 専用 worktree のみ使用
- Subagent plan: none
- TBD fields: none
- Supersedes packet: 261ed6df-d304-4918-a88e-f2103c6e54b1
```

## 7. Result Contract（返却形式）

作業の返却は `result` オブジェクトで行う。項目は既存プロトコルの
Result Contract と同一とする。

| フィールド (JSON) | Markdown 項目名 | 型 | 説明 |
| --- | --- | --- | --- |
| `changedFiles` | Changed files | string[] | 変更したファイル。レビュー結果など変更が無い場合は空配列 |
| `validationResult` | Validation result | string | `requiredValidation` の実施結果。実施した事実だけでなく結果を書く |
| `links` | PR / Issue links | string[] | 成果物の PR / Issue リンク |
| `remainingRisk` | Remaining risk | string | 次の担当が知るべき未解決リスク。無い場合はその旨を明記する |
| `nextOwner` | Next owner | string | 返却後の責任主体 |
| `subagentEvidence` | Subagent evidence | string | subagent の証跡。使っていない場合は `none` |

受領側の確認手順（パケットと Issue/WBS の一致、許可された書込み集合の
範囲内か、検証が実際に走ったか、未解決リスクが明示されているか）は
`docs/AGENT_DELEGATION_PROTOCOL.md` の Intake, Review, And Discard
に従う。本書はその手順を置き換えない。

## 8. 検証ルール（#6900 の実装対象）

実装: `scripts/check_delegation_packet.py`（#6900）。Packet JSON を引数に取り、V-01〜V-11 の不整合を `[V-xx]` 付きで報告して終了コード 1 を返す。引数なしでは例示パケット `docs/schemas/examples/delegation_packet.example.json` を検証する。テストは `test/scripts/test_check_delegation_packet.py`。

| ID | ルール | 機械検証 |
| --- | --- | --- |
| V-01 | 必須フィールドがすべて存在し、空でない | JSON Schema |
| V-02 | 未知のフィールドを含まない | JSON Schema (`additionalProperties: false`) |
| V-03 | `fromLane` != `toLane` | JSON Schema |
| V-04 | `packetVersion` が 1.x で、検証に使うスキーマのメジャーと一致する | JSON Schema + チェッカー |
| V-05 | `kind` が `review_result`、または `fromLane` が `L3` のとき `result` がある | JSON Schema |
| V-06 | L1 発のパケットは `interfaceContracts` を1件以上持つ | JSON Schema |
| V-07 | `allowedWriteSet` と `prohibitedWriteSet` が重ならない | チェッカー（JSON Schema では表現不可） |
| V-08 | `kind` が `review_request` のとき `artifacts` が1件以上ある | チェッカー |
| V-09 | `kind` が `rework_request` のとき `supersedesPacketId` がある | チェッカー |
| V-10 | TBD の項目は欠落ではなく `tbdFields`（Markdown では `TBD` + 判断責任者）で表現されている | チェッカー |
| V-11 | `packetId` が一意で、置き換えは新しい `packetId` + `supersedesPacketId` で行われる | チェッカー |

## 9. バージョニング

- 本形式のバージョンは `packetVersion` が持ち、セマンティック
  バージョニングに従う。
- 必須フィールドの追加・列挙値の削除・意味の変更はメジャーを上げる。
  任意フィールドの追加はマイナー、説明文の修正のみはパッチを上げる。
- 1.x の間、既存パケットは 1.x スキーマで検証できる状態を保つ。
  破壊的変更が必要な場合は新メジャーのスキーマを別ファイルとして
  追加し、移行期間は両方を残す。

## 10. 例

有効な L1 → L2 ハンドオフの完全な例は
`docs/schemas/examples/delegation_packet.example.json` に置き、
`docs/schemas/delegation_packet.schema.json` で検証できる。

`review_result` の `result` 部分の例:

```json
{
  "changedFiles": [],
  "validationResult": "設計判断: JSON Schema を正とし、Markdown 形式はその写しとする。根拠は docs/MCP_WHY_LOG_SCHEMA_SPEC.md の先行例。",
  "links": ["https://github.com/kanta13jp1/my_web_app/issues/6899"],
  "remainingRisk": "none",
  "nextOwner": "Codex #1",
  "subagentEvidence": "none"
}
```

無効な例と理由:

- `fromLane` と `toLane` が両方 `L2`: V-03 違反。
- `kind: review_result` で `result` が無い: V-05 違反。
- `allowedWriteSet` と `prohibitedWriteSet` の両方に `lib/` がある:
  V-07 違反。
- 期限が未定で `dueDate` を欠落させた: V-01 / V-10 違反
  （`tbdFields` に `dueDate` の判断責任者を書くのが正しい表現）。

## 11. 受け入れ条件との対応

Issue #6899 の受け入れ条件「スキーマ文書が確定すること」に対し:

- 本書がフィールド定義・必須要件・検証ルールを確定する。
- 機械可読スキーマ `docs/schemas/delegation_packet.schema.json` と
  検証可能な例 `docs/schemas/examples/delegation_packet.example.json`
  を併せて確定し、後続の #6900 がそのまま実装対象にできる。
