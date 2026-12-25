import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  type AiCostCircuitBreakerHistoryEntry,
  type AiCostCircuitBreakerHistoryStore,
  checkAiCostCircuitBreaker,
  DEFAULT_AI_COST_CIRCUIT_BREAKER_THRESHOLDS,
  estimateMaxAiRequestCostUsd,
  evaluateAiCostCircuitBreaker,
  loadAiCostCircuitBreakerConfig,
  resolveAiCostCircuitBreakerThresholds,
  supabaseAiCostCircuitBreakerHistoryStore,
} from "./ai_call_cost_middleware.ts";

const NOW = "2026-12-15T12:00:00Z";

function entry(
  agent: string,
  cost: number | null,
  recordedAt: string,
): AiCostCircuitBreakerHistoryEntry {
  return {
    agent_name: agent,
    estimated_cost_usd: cost,
    recorded_at: recordedAt,
  };
}

function fakeHistoryStore(
  entries: AiCostCircuitBreakerHistoryEntry[],
): AiCostCircuitBreakerHistoryStore & { since: string[] } {
  const since: string[] = [];
  return {
    since,
    listCostsSince(sinceIso) {
      since.push(sinceIso);
      return Promise.resolve(
        entries.filter((e) => e.recorded_at >= sinceIso),
      );
    },
  };
}

Deno.test("thresholds: defaults are the #1380 example values 2/10/50/100", () => {
  assertEquals(DEFAULT_AI_COST_CIRCUIT_BREAKER_THRESHOLDS, {
    perRequestUsd: 2,
    perAgentHourlyUsd: 10,
    perBusinessDailyUsd: 50,
    globalHourlyUsd: 100,
  });
  assertEquals(resolveAiCostCircuitBreakerThresholds(), {
    perRequestUsd: 2,
    perAgentHourlyUsd: 10,
    perBusinessDailyUsd: 50,
    globalHourlyUsd: 100,
  });
});

Deno.test("thresholds: each layer is configurable and invalid values fall back to defaults", () => {
  const resolved = resolveAiCostCircuitBreakerThresholds({
    perRequestUsd: 0.5,
    perAgentHourlyUsd: 3,
    perBusinessDailyUsd: 20,
    globalHourlyUsd: 40,
  });
  assertEquals(resolved, {
    perRequestUsd: 0.5,
    perAgentHourlyUsd: 3,
    perBusinessDailyUsd: 20,
    globalHourlyUsd: 40,
  });
  const invalid = resolveAiCostCircuitBreakerThresholds({
    perRequestUsd: 0,
    perAgentHourlyUsd: -1,
    perBusinessDailyUsd: Number.NaN,
    globalHourlyUsd: Number.POSITIVE_INFINITY,
  });
  assertEquals(invalid, DEFAULT_AI_COST_CIRCUIT_BREAKER_THRESHOLDS);
});

Deno.test("config: breaker is disabled by default and thresholds come from env", () => {
  const empty = loadAiCostCircuitBreakerConfig(() => undefined);
  assertEquals(empty.enabled, false);
  assertEquals(empty.thresholds, DEFAULT_AI_COST_CIRCUIT_BREAKER_THRESHOLDS);

  const env: Record<string, string> = {
    AI_COST_CIRCUIT_BREAKER_ENABLED: "true",
    AI_COST_CB_PER_REQUEST_USD: "1.5",
    AI_COST_CB_AGENT_HOURLY_USD: "7",
    AI_COST_CB_BUSINESS_DAILY_USD: "30",
    AI_COST_CB_GLOBAL_HOURLY_USD: "80",
  };
  const configured = loadAiCostCircuitBreakerConfig((name) => env[name]);
  assertEquals(configured.enabled, true);
  assertEquals(configured.thresholds, {
    perRequestUsd: 1.5,
    perAgentHourlyUsd: 7,
    perBusinessDailyUsd: 30,
    globalHourlyUsd: 80,
  });

  const bad = loadAiCostCircuitBreakerConfig((name) =>
    name === "AI_COST_CB_PER_REQUEST_USD" ? "abc" : undefined
  );
  assertEquals(bad.thresholds.perRequestUsd, 2);
});

Deno.test("evaluate per_request: a single request over $2 is blocked, exactly $2 is allowed", () => {
  const blocked = evaluateAiCostCircuitBreaker({
    agentName: "ai-hub",
    estimatedRequestCostUsd: 2.01,
    now: NOW,
  });
  assertEquals(blocked.allowed, false);
  assertEquals(blocked.blockedLayer, "per_request");
  assertEquals(blocked.observedUsd, 2.01);
  assertEquals(blocked.limitUsd, 2);

  const atLimit = evaluateAiCostCircuitBreaker({
    agentName: "ai-hub",
    estimatedRequestCostUsd: 2,
    now: NOW,
  });
  assertEquals(atLimit.allowed, true);

  const unknown = evaluateAiCostCircuitBreaker({
    agentName: "ai-hub",
    estimatedRequestCostUsd: null,
    now: NOW,
  });
  assertEquals(unknown.allowed, true);
});

Deno.test("evaluate agent_hourly: same agent over $10 in the last hour blocks, other agents do not count", () => {
  const history = [
    entry("agent-a", 6, "2026-12-15T11:30:00Z"),
    entry("agent-a", 5, "2026-12-15T11:45:00Z"),
    entry("agent-b", 40, "2026-12-15T11:50:00Z"),
  ];
  const blocked = evaluateAiCostCircuitBreaker({
    agentName: "agent-a",
    history,
    now: NOW,
  });
  assertEquals(blocked.allowed, false);
  assertEquals(blocked.blockedLayer, "agent_hourly");
  assertEquals(blocked.observedUsd, 11);
  assertEquals(blocked.limitUsd, 10);

  // agent-b's own hourly total is 40, but the daily business total is
  // 51, so agent-b trips business_daily after passing its agent layer
  // only when its agent threshold is raised; with defaults agent-b
  // trips agent_hourly first.
  const forB = evaluateAiCostCircuitBreaker({
    agentName: "agent-b",
    history,
    now: NOW,
  });
  assertEquals(forB.blockedLayer, "agent_hourly");
  assertEquals(forB.observedUsd, 40);
});

Deno.test("evaluate agent_hourly: records older than one hour fall out of the window", () => {
  const history = [
    entry("agent-a", 9, "2026-12-15T10:59:59Z"),
    entry("agent-a", 1.5, "2026-12-15T11:30:00Z"),
  ];
  const result = evaluateAiCostCircuitBreaker({
    agentName: "agent-a",
    history,
    now: NOW,
  });
  assertEquals(result.allowed, true);
});

Deno.test("evaluate business_daily: all agents over $50 on the same UTC day blocks", () => {
  // Spread over earlier hours of the same day so the hourly layers
  // stay under their limits and only the daily layer can trip.
  const history = [
    entry("agent-a", 20, "2026-12-15T01:00:00Z"),
    entry("agent-b", 20, "2026-12-15T02:00:00Z"),
    entry("agent-c", 15, "2026-12-15T03:00:00Z"),
    // Previous UTC day must not count toward today's business total.
    entry("agent-a", 100, "2026-12-14T23:30:00Z"),
  ];
  const blocked = evaluateAiCostCircuitBreaker({
    agentName: "agent-a",
    history,
    now: NOW,
  });
  assertEquals(blocked.allowed, false);
  assertEquals(blocked.blockedLayer, "business_daily");
  assertEquals(blocked.observedUsd, 55);
  assertEquals(blocked.limitUsd, 50);
});

Deno.test("evaluate global_hourly: platform-wide over $100 in the last hour blocks", () => {
  // Just after UTC midnight: the last hour reaches into the previous
  // day, so the business_daily total for today is still 0 and only
  // the global hourly layer can trip.
  const now = "2026-12-15T00:30:00Z";
  const history = [
    entry("agent-a", 5, "2026-12-14T23:50:00Z"),
    entry("agent-b", 60, "2026-12-14T23:55:00Z"),
    entry("agent-c", 45, "2026-12-15T00:10:00Z"),
  ];
  const blocked = evaluateAiCostCircuitBreaker({
    agentName: "agent-a",
    history,
    now,
  });
  assertEquals(blocked.allowed, false);
  assertEquals(blocked.blockedLayer, "global_hourly");
  assertEquals(blocked.observedUsd, 110);
  assertEquals(blocked.limitUsd, 100);
});

Deno.test("evaluate: unknown-pricing records (null cost) never trip a layer", () => {
  const history = [
    entry("agent-a", null, "2026-12-15T11:30:00Z"),
    entry("agent-a", null, "2026-12-15T11:45:00Z"),
  ];
  const result = evaluateAiCostCircuitBreaker({
    agentName: "agent-a",
    history,
    now: NOW,
  });
  assertEquals(result.allowed, true);
});

Deno.test("check: requests pass until recorded cost crosses a threshold, then subsequent requests are blocked", async () => {
  const entries: AiCostCircuitBreakerHistoryEntry[] = [
    entry("agent-a", 6, "2026-12-15T11:30:00Z"),
  ];
  const store = fakeHistoryStore(entries);
  const first = await checkAiCostCircuitBreaker(store, {
    agentName: "agent-a",
    now: NOW,
  });
  assertEquals(first.allowed, true);
  assertEquals(first.checked, true);
  // History is fetched from the start of the current UTC day.
  assertEquals(store.since[0], "2026-12-15T00:00:00.000Z");

  entries.push(entry("agent-a", 5, "2026-12-15T11:50:00Z"));
  const second = await checkAiCostCircuitBreaker(store, {
    agentName: "agent-a",
    now: NOW,
  });
  assertEquals(second.allowed, false);
  assertEquals(second.blockedLayer, "agent_hourly");
  assertEquals(second.observedUsd, 11);
});

Deno.test("check: custom thresholds change which requests are blocked", async () => {
  const store = fakeHistoryStore([
    entry("agent-a", 6, "2026-12-15T11:30:00Z"),
    entry("agent-a", 5, "2026-12-15T11:45:00Z"),
  ]);
  const result = await checkAiCostCircuitBreaker(store, {
    agentName: "agent-a",
    thresholds: { perAgentHourlyUsd: 20 },
    now: NOW,
  });
  assertEquals(result.allowed, true);
});

Deno.test("check: history failure fails open for history layers but per_request still blocks", async () => {
  const failingStore: AiCostCircuitBreakerHistoryStore = {
    listCostsSince() {
      return Promise.reject(new Error("db unavailable"));
    },
  };
  const allowed = await checkAiCostCircuitBreaker(failingStore, {
    agentName: "agent-a",
    now: NOW,
  });
  assertEquals(allowed.allowed, true);
  assertEquals(allowed.checked, false);
  assertEquals(allowed.reason, "db unavailable");

  const blocked = await checkAiCostCircuitBreaker(failingStore, {
    agentName: "agent-a",
    estimatedRequestCostUsd: 3,
    now: NOW,
  });
  assertEquals(blocked.allowed, false);
  assertEquals(blocked.blockedLayer, "per_request");
  assertEquals(blocked.checked, false);

  const noStore = await checkAiCostCircuitBreaker(null, {
    agentName: "agent-a",
    now: NOW,
  });
  assertEquals(noStore.allowed, true);
  assertEquals(noStore.checked, false);
  assertEquals(noStore.reason, "missing_store");
});

Deno.test("supabase history store: maps rows, drops malformed rows, propagates errors", async () => {
  const store = supabaseAiCostCircuitBreakerHistoryStore({
    from(_table: string) {
      return {
        select(_columns: string) {
          return {
            gte(_column: string, _value: string) {
              return Promise.resolve({
                data: [
                  {
                    agent_name: "agent-a",
                    estimated_cost_usd: 1.25,
                    recorded_at: "2026-12-15T11:00:00Z",
                  },
                  {
                    agent_name: "agent-b",
                    estimated_cost_usd: null,
                    recorded_at: "2026-12-15T11:05:00Z",
                  },
                  { agent_name: 42, recorded_at: "2026-12-15T11:06:00Z" },
                  "not-a-row",
                ],
                error: null,
              });
            },
          };
        },
      };
    },
  });
  const entries = await store.listCostsSince("2026-12-15T00:00:00.000Z");
  assertEquals(entries, [
    {
      agent_name: "agent-a",
      estimated_cost_usd: 1.25,
      recorded_at: "2026-12-15T11:00:00Z",
    },
    {
      agent_name: "agent-b",
      estimated_cost_usd: null,
      recorded_at: "2026-12-15T11:05:00Z",
    },
  ]);

  const errorStore = supabaseAiCostCircuitBreakerHistoryStore({
    from(_table: string) {
      return {
        select(_columns: string) {
          return {
            gte(_column: string, _value: string) {
              return Promise.resolve({
                data: null,
                error: { message: "permission denied" },
              });
            },
          };
        },
      };
    },
  });
  let message = "";
  try {
    await errorStore.listCostsSince("2026-12-15T00:00:00.000Z");
  } catch (err) {
    message = err instanceof Error ? err.message : String(err);
  }
  assertEquals(message, "permission denied");
});

Deno.test("estimateMaxAiRequestCostUsd: uses the highest registered rates", () => {
  // Highest registered rates: input $5.00/1M (gpt-image-1.5 / gpt-image-1
  // text input), output $40.00/1M (gpt-image-1 image output, #6904).
  assertEquals(estimateMaxAiRequestCostUsd(1_000_000, 1_000_000), 45);
  assertEquals(estimateMaxAiRequestCostUsd(0, 0), 0);
  assertEquals(estimateMaxAiRequestCostUsd(-5, 100), 0.004);
});
