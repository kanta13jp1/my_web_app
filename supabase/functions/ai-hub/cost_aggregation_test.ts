import {
  type CostLogRow,
  summarizeCosts,
  timeBucketKey,
} from "./cost_aggregation.ts";

function assertEquals<T>(actual: T, expected: T, message?: string): void {
  const actualJson = JSON.stringify(actual);
  const expectedJson = JSON.stringify(expected);
  if (actual !== expected && actualJson !== expectedJson) {
    throw new Error(
      `${message ? `${message}: ` : ""}expected ${expectedJson}, got ${actualJson}`,
    );
  }
}

const rows: CostLogRow[] = [
  {
    action: "provider.chat_auto",
    provider: "groq",
    success: true,
    input_tokens: 100,
    output_tokens: 50,
    estimated_cost_usd: 0.01,
    created_at: "2026-12-15T01:15:00Z",
  },
  {
    action: "provider.chat_auto",
    provider: "groq",
    success: false,
    input_tokens: 80,
    output_tokens: 0,
    estimated_cost_usd: 0.004,
    created_at: "2026-12-15T01:45:00Z",
  },
  {
    action: "edge_llm.invoke",
    provider: "google",
    success: true,
    input_tokens: 200,
    output_tokens: 120,
    // コスト未記録の呼び出し: 金額 0 で合算し、カバレッジから除外する。
    estimated_cost_usd: null,
    created_at: "2026-12-15T02:05:00Z",
  },
  {
    action: "provider.chat",
    provider: "anthropic",
    success: true,
    input_tokens: 300,
    output_tokens: 150,
    estimated_cost_usd: 0.03,
    created_at: "2026-12-14T23:30:00Z",
  },
];

Deno.test("summarizeCosts totals count every call with recorded-cost coverage", () => {
  const summary = summarizeCosts(rows, "day");
  assertEquals(summary.totals.calls, 4);
  assertEquals(summary.totals.success_calls, 3);
  assertEquals(summary.totals.failure_calls, 1);
  assertEquals(summary.totals.input_tokens, 680);
  assertEquals(summary.totals.output_tokens, 320);
  assertEquals(summary.totals.cost_recorded_calls, 3);
  const cost = summary.totals.estimated_cost_usd;
  if (Math.abs(cost - 0.044) > 1e-9) {
    throw new Error(`expected total cost 0.044, got ${cost}`);
  }
});

Deno.test("summarizeCosts aggregates by agent (action) and by provider", () => {
  const summary = summarizeCosts(rows, "day");
  const chatAuto = summary.by_action.find((b) => b.key === "provider.chat_auto");
  assertEquals(chatAuto?.calls, 2);
  assertEquals(chatAuto?.failure_calls, 1);
  assertEquals(chatAuto?.input_tokens, 180);
  const groq = summary.by_provider.find((b) => b.key === "groq");
  assertEquals(groq?.calls, 2);
  // コスト降順: anthropic (0.03) が groq (0.014) より先に来る。
  assertEquals(summary.by_provider[0].key, "anthropic");
});

Deno.test("summarizeCosts buckets by day and by hour in chronological order", () => {
  const byDay = summarizeCosts(rows, "day");
  assertEquals(
    byDay.by_time.map((b) => b.key),
    ["2026-12-14T00:00:00.000Z", "2026-12-15T00:00:00.000Z"],
  );
  assertEquals(byDay.by_time[1].calls, 3);
  const byHour = summarizeCosts(rows, "hour");
  assertEquals(
    byHour.by_time.map((b) => b.key),
    [
      "2026-12-14T23:00:00.000Z",
      "2026-12-15T01:00:00.000Z",
      "2026-12-15T02:00:00.000Z",
    ],
  );
  assertEquals(byHour.by_time[1].calls, 2);
});

Deno.test("summarizeCosts tolerates malformed rows without dropping valid ones", () => {
  const summary = summarizeCosts([
    ...rows,
    { action: "", provider: null, success: "yes", created_at: "not-a-date" },
    null as unknown as CostLogRow,
  ], "day");
  assertEquals(summary.totals.calls, 5);
  assertEquals(summary.by_action.some((b) => b.key === "unknown"), true);
  // 時刻不正の行は by_time に入らない。
  assertEquals(
    summary.by_time.reduce((sum, b) => sum + b.calls, 0),
    4,
  );
});

Deno.test("timeBucketKey rounds to the UTC bucket start", () => {
  assertEquals(
    timeBucketKey("2026-12-15T01:45:30Z", "hour"),
    "2026-12-15T01:00:00.000Z",
  );
  assertEquals(
    timeBucketKey("2026-12-15T01:45:30Z", "day"),
    "2026-12-15T00:00:00.000Z",
  );
  assertEquals(timeBucketKey("garbage", "day"), null);
  assertEquals(timeBucketKey(undefined, "day"), null);
});
