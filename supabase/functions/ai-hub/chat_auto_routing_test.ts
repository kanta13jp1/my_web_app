import {
  aggregateProviderSuccessStats,
  CHAT_AUTO_STATS_LIMIT,
  CHAT_AUTO_STATS_WINDOW_MS,
  orderProvidersBySuccessRate,
  type ProviderSuccessStat,
  providerSuccessRate,
  UNMEASURED_PROVIDER_SUCCESS_RATE,
} from "./chat_auto_routing.ts";

function assertEquals<T>(actual: T, expected: T, message?: string): void {
  const actualJson = JSON.stringify(actual);
  const expectedJson = JSON.stringify(expected);
  if (actual !== expected && actualJson !== expectedJson) {
    throw new Error(
      `${message ? `${message}: ` : ""}expected ${expectedJson}, got ${actualJson}`,
    );
  }
}

function stat(
  provider: string,
  successCount: number,
  failureCount: number,
): ProviderSuccessStat {
  return { provider, successCount, failureCount };
}

Deno.test("aggregateProviderSuccessStats counts successes and failures per provider", () => {
  const stats = aggregateProviderSuccessStats([
    { provider: "groq", success: true },
    { provider: "groq", success: true },
    { provider: "groq", success: false },
    { provider: "cerebras", success: false },
    // chat_auto 全滅時の合成行は実プロバイダではないため数えない。
    { provider: "all", success: false },
    // 欠けた行・型の合わない行は無視する。
    { provider: "", success: true },
    { provider: "deepseek" },
    { success: true },
    { provider: "novita_ai", success: "yes" },
  ]);
  assertEquals(stats.get("groq"), stat("groq", 2, 1));
  assertEquals(stats.get("cerebras"), stat("cerebras", 0, 1));
  assertEquals(stats.has("all"), false);
  assertEquals(stats.has("deepseek"), false);
  assertEquals(stats.has("novita_ai"), false);
  assertEquals(stats.size, 2);
});

Deno.test("providerSuccessRate uses the neutral prior for unmeasured providers", () => {
  assertEquals(providerSuccessRate(undefined), UNMEASURED_PROVIDER_SUCCESS_RATE);
  assertEquals(providerSuccessRate(stat("groq", 0, 0)), 0.5);
  assertEquals(providerSuccessRate(stat("groq", 3, 1)), 0.75);
  assertEquals(providerSuccessRate(stat("groq", 0, 4)), 0);
});

Deno.test("orderProvidersBySuccessRate keeps the curated order when no stats exist", () => {
  const curated = ["groq", "cerebras", "deepseek", "siliconflow", "novita_ai"];
  assertEquals(
    orderProvidersBySuccessRate(curated, new Map()),
    curated,
  );
});

Deno.test("orderProvidersBySuccessRate promotes recently successful providers within a tier", () => {
  const curated = ["groq", "cerebras", "deepseek", "siliconflow", "novita_ai"];
  const stats = new Map<string, ProviderSuccessStat>([
    // 静的順序の先頭が直近で全滅している場合は後ろへ下げる。
    ["groq", stat("groq", 0, 10)],
    ["cerebras", stat("cerebras", 9, 1)],
    ["deepseek", stat("deepseek", 5, 5)],
  ]);
  assertEquals(orderProvidersBySuccessRate(curated, stats), [
    "cerebras",
    // 実績なし (0.5) と同率の deepseek (0.5) は静的順序を維持する。
    "deepseek",
    "siliconflow",
    "novita_ai",
    "groq",
  ]);
});

Deno.test("chat_auto stats window covers the recent day with a bounded sample", () => {
  assertEquals(CHAT_AUTO_STATS_WINDOW_MS, 24 * 60 * 60 * 1000);
  assertEquals(CHAT_AUTO_STATS_LIMIT, 500);
});
