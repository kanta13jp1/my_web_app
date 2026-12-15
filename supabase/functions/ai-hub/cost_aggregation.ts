// コスト集計ミドルウェアの集計層 (Issue #6835).
//
// 呼び出し単位の記録は ai_hub_chat_logs が担う (provider.chat /
// provider.chat_auto / edge_llm.invoke / 各種ハブアクションが
// provider・model・推定トークン・estimated_cost_usd・action を記録済み)。
// 本モジュールはその記録を「エージェント別 (action)」「プロバイダ別」
// 「時間別 (hour / day バケット)」に集計する純関数群で、
// ai_hub.cost_summary アクションから利用する。
//
// - コスト未記録 (estimated_cost_usd が null) の呼び出しは金額 0 として
//   合算しつつ cost_recorded_calls と分けて数え、記録カバレッジを
//   集計結果から読み取れるようにする。
// - 集計は呼び出し側が取得した行だけを対象とする (取得上限は呼び出し側
//   の責務)。行の欠けたフィールドは安全側 (0 / unknown) に倒す。

/** 集計対象の 1 呼び出し分の記録 (ai_hub_chat_logs の必要列)。 */
export interface CostLogRow {
  action?: unknown;
  provider?: unknown;
  success?: unknown;
  input_tokens?: unknown;
  output_tokens?: unknown;
  estimated_cost_usd?: unknown;
  created_at?: unknown;
}

export interface CostBucket {
  /** action 名 / provider 名 / 時刻バケット (ISO) のいずれか。 */
  key: string;
  calls: number;
  success_calls: number;
  failure_calls: number;
  input_tokens: number;
  output_tokens: number;
  /** estimated_cost_usd の合計 (未記録は 0 として合算)。 */
  estimated_cost_usd: number;
  /** コストが記録されていた呼び出し数 (カバレッジ把握用)。 */
  cost_recorded_calls: number;
}

export interface CostSummary {
  totals: CostBucket;
  by_action: CostBucket[];
  by_provider: CostBucket[];
  by_time: CostBucket[];
}

export type TimeGranularity = "hour" | "day";

const UNKNOWN_KEY = "unknown";

function asCount(value: unknown): number {
  return typeof value === "number" && Number.isFinite(value) && value > 0
    ? value
    : 0;
}

function asCost(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) && value >= 0
    ? value
    : null;
}

function asKey(value: unknown): string {
  return typeof value === "string" && value.length > 0 ? value : UNKNOWN_KEY;
}

/** created_at を hour / day バケットの開始時刻 (ISO) に丸める。不正値は null。 */
export function timeBucketKey(
  createdAt: unknown,
  granularity: TimeGranularity,
): string | null {
  if (typeof createdAt !== "string") return null;
  const date = new Date(createdAt);
  if (Number.isNaN(date.getTime())) return null;
  if (granularity === "hour") {
    date.setUTCMinutes(0, 0, 0);
  } else {
    date.setUTCHours(0, 0, 0, 0);
  }
  return date.toISOString();
}

function emptyBucket(key: string): CostBucket {
  return {
    key,
    calls: 0,
    success_calls: 0,
    failure_calls: 0,
    input_tokens: 0,
    output_tokens: 0,
    estimated_cost_usd: 0,
    cost_recorded_calls: 0,
  };
}

function addRow(bucket: CostBucket, row: CostLogRow): void {
  bucket.calls += 1;
  if (row.success === true) bucket.success_calls += 1;
  else if (row.success === false) bucket.failure_calls += 1;
  bucket.input_tokens += asCount(row.input_tokens);
  bucket.output_tokens += asCount(row.output_tokens);
  const cost = asCost(row.estimated_cost_usd);
  if (cost !== null) {
    bucket.estimated_cost_usd += cost;
    bucket.cost_recorded_calls += 1;
  }
}

function sortedBuckets(map: Map<string, CostBucket>): CostBucket[] {
  return [...map.values()].sort((a, b) =>
    b.estimated_cost_usd - a.estimated_cost_usd || b.calls - a.calls ||
    a.key.localeCompare(b.key)
  );
}

/**
 * ai_hub_chat_logs の行をエージェント別・プロバイダ別・時間別に集計する。
 * 時刻が不正な行は by_time からだけ除外し、他の集計には含める。
 */
export function summarizeCosts(
  rows: readonly CostLogRow[],
  granularity: TimeGranularity = "day",
): CostSummary {
  const totals = emptyBucket("total");
  const byAction = new Map<string, CostBucket>();
  const byProvider = new Map<string, CostBucket>();
  const byTime = new Map<string, CostBucket>();

  for (const row of rows) {
    if (!row || typeof row !== "object") continue;
    addRow(totals, row);

    const actionKey = asKey(row.action);
    if (!byAction.has(actionKey)) byAction.set(actionKey, emptyBucket(actionKey));
    addRow(byAction.get(actionKey)!, row);

    const providerKey = asKey(row.provider);
    if (!byProvider.has(providerKey)) {
      byProvider.set(providerKey, emptyBucket(providerKey));
    }
    addRow(byProvider.get(providerKey)!, row);

    const bucketKey = timeBucketKey(row.created_at, granularity);
    if (bucketKey !== null) {
      if (!byTime.has(bucketKey)) byTime.set(bucketKey, emptyBucket(bucketKey));
      addRow(byTime.get(bucketKey)!, row);
    }
  }

  return {
    totals,
    by_action: sortedBuckets(byAction),
    by_provider: sortedBuckets(byProvider),
    // 時間バケットはコスト順ではなく時系列順に返す。
    by_time: [...byTime.values()].sort((a, b) => a.key.localeCompare(b.key)),
  };
}
