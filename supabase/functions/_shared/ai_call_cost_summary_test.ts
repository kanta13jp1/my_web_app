import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  type AiCallCostRecord,
  aggregateAiCallCostsByAgent,
  resolveAiCallCostSummaryQuery,
  summarizeAiCallCosts,
} from "./ai_call_cost_middleware.ts";

function rec(
  partial: Partial<AiCallCostRecord> & { recorded_at: string },
): AiCallCostRecord {
  return {
    agent_name: "ai-hub",
    action: "provider.chat_auto",
    provider: "gemini",
    model: "gemini-2.5-flash",
    user_id: null,
    input_tokens: 0,
    output_tokens: 0,
    total_tokens: 0,
    estimated_cost_usd: 0,
    known_pricing: true,
    latency_ms: 0,
    ...partial,
  };
}

const records: AiCallCostRecord[] = [
  rec({
    action: "provider.chat_auto",
    provider: "gemini",
    input_tokens: 100,
    output_tokens: 50,
    total_tokens: 150,
    estimated_cost_usd: 0.01,
    recorded_at: "2026-12-15T01:15:00.000Z",
  }),
  rec({
    action: "provider.chat_auto",
    provider: "gemini",
    input_tokens: 80,
    output_tokens: 0,
    total_tokens: 80,
    estimated_cost_usd: 0.004,
    recorded_at: "2026-12-15T01:45:00.000Z",
  }),
  rec({
    action: "edge_llm.invoke",
    provider: "openai",
    input_tokens: 200,
    output_tokens: 120,
    total_tokens: 320,
    // コスト未記録の呼び出し: 金額 0 で合算し、カバレッジから除外する。
    estimated_cost_usd: null,
    known_pricing: false,
    recorded_at: "2026-12-15T02:05:00.000Z",
  }),
  rec({
    action: "provider.chat",
    provider: "anthropic",
    input_tokens: 300,
    output_tokens: 150,
    total_tokens: 450,
    estimated_cost_usd: 0.03,
    recorded_at: "2026-12-14T23:30:00.000Z",
  }),
];

Deno.test("summarizeAiCallCosts: totals count every call with recorded-cost coverage", () => {
  const summary = summarizeAiCallCosts(records, "day");
  assertEquals(summary.totals.key, "total");
  assertEquals(summary.totals.calls, 4);
  // ai_call_cost_records に記録されるのは完了した呼び出しのみ。
  assertEquals(summary.totals.success_calls, 4);
  assertEquals(summary.totals.failure_calls, 0);
  assertEquals(summary.totals.input_tokens, 680);
  assertEquals(summary.totals.output_tokens, 320);
  assertEquals(summary.totals.estimated_cost_usd, 0.044);
  assertEquals(summary.totals.cost_recorded_calls, 3);
});

Deno.test("summarizeAiCallCosts: totals stay consistent with the #6835 aggregate", () => {
  const summary = summarizeAiCallCosts(records, "day");
  const byAgent = aggregateAiCallCostsByAgent(records);
  assertEquals(byAgent.length, 1);
  assertEquals(summary.totals.calls, byAgent[0].call_count);
  assertEquals(summary.totals.input_tokens, byAgent[0].input_tokens);
  assertEquals(summary.totals.output_tokens, byAgent[0].output_tokens);
  assertEquals(summary.totals.estimated_cost_usd, byAgent[0].estimated_cost_usd);
});

Deno.test("summarizeAiCallCosts: aggregates by action and by provider in cost-descending order", () => {
  const summary = summarizeAiCallCosts(records, "day");
  assertEquals(
    summary.by_action.map((b) => b.key),
    ["provider.chat", "provider.chat_auto", "edge_llm.invoke"],
  );
  const chatAuto = summary.by_action.find((b) =>
    b.key === "provider.chat_auto"
  );
  assertEquals(chatAuto?.calls, 2);
  assertEquals(chatAuto?.input_tokens, 180);
  assertEquals(chatAuto?.estimated_cost_usd, 0.014);
  assertEquals(chatAuto?.cost_recorded_calls, 2);
  assertEquals(
    summary.by_provider.map((b) => b.key),
    ["anthropic", "gemini", "openai"],
  );
  const openai = summary.by_provider.find((b) => b.key === "openai");
  assertEquals(openai?.calls, 1);
  assertEquals(openai?.estimated_cost_usd, 0);
  assertEquals(openai?.cost_recorded_calls, 0);
});

Deno.test("summarizeAiCallCosts: buckets by day and by hour in chronological order with ISO bucket starts", () => {
  const byDay = summarizeAiCallCosts(records, "day");
  assertEquals(
    byDay.by_time.map((b) => b.key),
    ["2026-12-14T00:00:00.000Z", "2026-12-15T00:00:00.000Z"],
  );
  assertEquals(byDay.by_time[1].calls, 3);
  const byHour = summarizeAiCallCosts(records, "hour");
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

Deno.test("summarizeAiCallCosts: empty input returns a zeroed totals bucket and empty groups", () => {
  const summary = summarizeAiCallCosts([], "day");
  assertEquals(summary.totals, {
    key: "total",
    calls: 0,
    success_calls: 0,
    failure_calls: 0,
    input_tokens: 0,
    output_tokens: 0,
    estimated_cost_usd: 0,
    cost_recorded_calls: 0,
  });
  assertEquals(summary.by_action, []);
  assertEquals(summary.by_provider, []);
  assertEquals(summary.by_time, []);
});

Deno.test("resolveAiCallCostSummaryQuery: defaults, clamping and granularity", () => {
  assertEquals(resolveAiCallCostSummaryQuery({}), {
    days: 30,
    granularity: "day",
  });
  assertEquals(
    resolveAiCallCostSummaryQuery({ days: 7, granularity: "hour" }),
    { days: 7, granularity: "hour" },
  );
  assertEquals(resolveAiCallCostSummaryQuery({ days: 0 }).days, 1);
  assertEquals(resolveAiCallCostSummaryQuery({ days: 120 }).days, 90);
  assertEquals(resolveAiCallCostSummaryQuery({ days: 45.9 }).days, 45);
  assertEquals(resolveAiCallCostSummaryQuery({ days: "abc" }).days, 30);
  assertEquals(
    resolveAiCallCostSummaryQuery({ granularity: "week" }).granularity,
    "day",
  );
});
