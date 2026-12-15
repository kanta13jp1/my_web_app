import {
  assertEquals,
  assertRejects,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  aggregateAiCallCostsByAgent,
  aggregateAiCallCostsByTimeBucket,
  type AiCallCostRecord,
  type AiCallCostStore,
  buildAiCallCostRecord,
  recordAiCallCost,
  withAiCallCostRecording,
} from "./ai_call_cost_middleware.ts";

function fakeStore(): AiCallCostStore & { inserted: AiCallCostRecord[] } {
  const inserted: AiCallCostRecord[] = [];
  return {
    inserted,
    insert(record) {
      inserted.push(record);
      return Promise.resolve();
    },
  };
}

function failingStore(): AiCallCostStore {
  return {
    insert() {
      return Promise.reject(new Error("db unavailable"));
    },
  };
}

Deno.test("buildAiCallCostRecord: per-call record carries agent/provider/model/tokens/cost", () => {
  const record = buildAiCallCostRecord({
    agentName: "asset-chat",
    action: "provider.chat_auto",
    provider: "google",
    model: "gemini-2.5-flash",
    userId: "user-1",
    inputTokens: 1_000_000,
    outputTokens: 200_000,
    latencyMs: 123.9,
    recordedAt: "2026-12-15T01:02:03Z",
  });
  assertEquals(record.agent_name, "asset-chat");
  assertEquals(record.action, "provider.chat_auto");
  assertEquals(record.provider, "gemini");
  assertEquals(record.model, "gemini-2.5-flash");
  assertEquals(record.user_id, "user-1");
  assertEquals(record.input_tokens, 1_000_000);
  assertEquals(record.output_tokens, 200_000);
  assertEquals(record.total_tokens, 1_200_000);
  // gemini-2.5-flash: $0.30/1M input + $2.50/1M output
  // = 0.30 + 0.2 * 2.50 = 0.80 USD
  assertEquals(record.estimated_cost_usd, 0.8);
  assertEquals(record.known_pricing, true);
  assertEquals(record.latency_ms, 123);
  assertEquals(record.recorded_at, "2026-12-15T01:02:03.000Z");
});

Deno.test("buildAiCallCostRecord: unknown model keeps cost null instead of faking 0", () => {
  const record = buildAiCallCostRecord({
    agentName: "  ",
    provider: "mystery",
    model: "no-such-model",
    inputTokens: -5,
    outputTokens: 10,
  });
  assertEquals(record.agent_name, "unknown");
  assertEquals(record.provider, "unknown");
  assertEquals(record.estimated_cost_usd, null);
  assertEquals(record.known_pricing, false);
  assertEquals(record.input_tokens, 0);
  assertEquals(record.total_tokens, 10);
  assertEquals(record.user_id, null);
});

Deno.test("recordAiCallCost: one call produces exactly one stored record", async () => {
  const store = fakeStore();
  const result = await recordAiCallCost(store, {
    agentName: "ai-hub",
    provider: "openai",
    model: "gpt-4o-mini",
    inputTokens: 500,
    outputTokens: 100,
    recordedAt: "2026-12-15T00:00:00Z",
  });
  assertEquals(result.recorded, true);
  assertEquals(store.inserted.length, 1);
  assertEquals(store.inserted[0].agent_name, "ai-hub");
  assertEquals(store.inserted[0].total_tokens, 600);
});

Deno.test("recordAiCallCost: store failure is swallowed and reported, never thrown", async () => {
  const result = await recordAiCallCost(failingStore(), {
    agentName: "ai-hub",
    provider: "openai",
    model: "gpt-4o-mini",
    inputTokens: 1,
    outputTokens: 1,
  });
  assertEquals(result.recorded, false);
  assertEquals(result.reason, "db unavailable");
  const noStore = await recordAiCallCost(null, {
    agentName: "ai-hub",
    provider: "openai",
    model: "gpt-4o-mini",
    inputTokens: 1,
    outputTokens: 1,
  });
  assertEquals(noStore.recorded, false);
  assertEquals(noStore.reason, "missing_store");
});

Deno.test("withAiCallCostRecording: wrapped call result passes through and is recorded", async () => {
  const store = fakeStore();
  const result = await withAiCallCostRecording(
    store,
    {
      agentName: "ai-hub",
      action: "provider.chat_auto",
      provider: "gemini",
      model: "gemini-2.5-flash",
      now: new Date("2026-12-15T03:04:05Z"),
    },
    () =>
      Promise.resolve({
        text: "ok",
        usageMetadata: {
          promptTokenCount: 100,
          candidatesTokenCount: 40,
          totalTokenCount: 140,
        },
      }),
  );
  assertEquals(result.text, "ok");
  assertEquals(store.inserted.length, 1);
  assertEquals(store.inserted[0].input_tokens, 100);
  assertEquals(store.inserted[0].output_tokens, 40);
  assertEquals(store.inserted[0].total_tokens, 140);
  assertEquals(store.inserted[0].recorded_at, "2026-12-15T03:04:05.000Z");
});

Deno.test("withAiCallCostRecording: logging failure does not break the wrapped call", async () => {
  const result = await withAiCallCostRecording(
    failingStore(),
    {
      agentName: "ai-hub",
      provider: "openai",
      model: "gpt-4o-mini",
      extractUsage: () => ({ inputTokens: 10, outputTokens: 5 }),
    },
    () => Promise.resolve("answer"),
  );
  assertEquals(result, "answer");
});

Deno.test("withAiCallCostRecording: wrapped call failure still propagates", async () => {
  const store = fakeStore();
  await assertRejects(
    () =>
      withAiCallCostRecording(
        store,
        { agentName: "ai-hub", provider: "openai", model: "gpt-4o-mini" },
        () => Promise.reject(new Error("provider down")),
      ),
    Error,
    "provider down",
  );
  assertEquals(store.inserted.length, 0);
});

function sampleRecords(): AiCallCostRecord[] {
  return [
    buildAiCallCostRecord({
      agentName: "agent-a",
      provider: "openai",
      model: "gpt-4o-mini", // $0.15/1M in, $0.60/1M out
      inputTokens: 1_000_000,
      outputTokens: 1_000_000,
      recordedAt: "2026-12-15T01:15:00Z",
    }),
    buildAiCallCostRecord({
      agentName: "agent-a",
      provider: "openai",
      model: "gpt-4o-mini",
      inputTokens: 1_000_000,
      outputTokens: 0,
      recordedAt: "2026-12-15T01:45:00Z",
    }),
    buildAiCallCostRecord({
      agentName: "agent-b",
      provider: "gemini",
      model: "gemini-2.5-flash", // $0.30/1M in, $2.50/1M out
      inputTokens: 1_000_000,
      outputTokens: 0,
      recordedAt: "2026-12-15T02:05:00Z",
    }),
    buildAiCallCostRecord({
      agentName: "agent-b",
      provider: "gemini",
      model: "gemini-2.5-flash",
      inputTokens: 0,
      outputTokens: 1_000_000,
      recordedAt: "2026-12-16T02:05:00Z",
    }),
  ];
}

Deno.test("aggregateAiCallCostsByAgent: totals per agent", () => {
  const byAgent = aggregateAiCallCostsByAgent(sampleRecords());
  assertEquals(byAgent.length, 2);
  assertEquals(byAgent[0].key, "agent-a");
  assertEquals(byAgent[0].call_count, 2);
  assertEquals(byAgent[0].input_tokens, 2_000_000);
  assertEquals(byAgent[0].output_tokens, 1_000_000);
  assertEquals(byAgent[0].total_tokens, 3_000_000);
  // (0.15 + 0.60) + 0.15 = 0.90 USD
  assertEquals(byAgent[0].estimated_cost_usd, 0.9);
  assertEquals(byAgent[1].key, "agent-b");
  assertEquals(byAgent[1].call_count, 2);
  // 0.30 + 2.50 = 2.80 USD
  assertEquals(byAgent[1].estimated_cost_usd, 2.8);
});

Deno.test("aggregateAiCallCostsByTimeBucket: totals per hour and per day", () => {
  const records = sampleRecords();
  const byHour = aggregateAiCallCostsByTimeBucket(records, "hour");
  assertEquals(
    byHour.map((a) => [a.key, a.call_count, a.total_tokens]),
    [
      ["2026-12-15T01", 2, 3_000_000],
      ["2026-12-15T02", 1, 1_000_000],
      ["2026-12-16T02", 1, 1_000_000],
    ],
  );
  const byDay = aggregateAiCallCostsByTimeBucket(records, "day");
  assertEquals(
    byDay.map((a) => [a.key, a.call_count, a.estimated_cost_usd]),
    [
      ["2026-12-15", 3, 1.2],
      ["2026-12-16", 1, 2.5],
    ],
  );
});
