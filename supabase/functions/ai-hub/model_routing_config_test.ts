import {
  aggregateProviderSuccessStats,
  orderProvidersBySuccessRate,
  parseModelRoutingConfig,
  type ProviderSuccessStat,
  providerSuccessRate,
  resolveProviderModel,
  resolveStartTier,
  resolveTierProviders,
  type RoutedProviderCallResult,
  type RoutingTier,
  runTierRouting,
  SUCCESS_RATE_STATS_LIMIT,
  SUCCESS_RATE_STATS_WINDOW_MS,
  UNMEASURED_PROVIDER_SUCCESS_RATE,
} from "./model_routing_config.ts";

function assertEquals<T>(actual: T, expected: T, message?: string): void {
  const actualJson = JSON.stringify(actual);
  const expectedJson = JSON.stringify(expected);
  if (actual !== expected && actualJson !== expectedJson) {
    throw new Error(
      `${
        message ? `${message}: ` : ""
      }expected ${expectedJson}, got ${actualJson}`,
    );
  }
}

const DEFAULT_TIERS: Record<RoutingTier, string[]> = {
  free: ["groq", "cerebras", "deepseek"],
  budget: ["sambanova", "minimax"],
  performance: ["google", "openai"],
  premium: ["anthropic", "google"],
};

Deno.test("parseModelRoutingConfig returns empty config for missing or invalid input", () => {
  for (const raw of [undefined, null, "", "   ", "{not json", "[]", "42"]) {
    const config = parseModelRoutingConfig(raw);
    assertEquals(config.defaultTier, undefined);
    assertEquals(config.tierProviders, {});
    assertEquals(config.providerModels, {});
  }
});

Deno.test("parseModelRoutingConfig parses tiers, default tier and provider models", () => {
  const config = parseModelRoutingConfig(JSON.stringify({
    default_tier: "performance",
    tiers: {
      free: ["deepseek", "groq", "deepseek"],
      premium: ["anthropic"],
      unknown_tier: ["google"],
      budget: [],
    },
    provider_models: { google: "gemini-3.1-pro", openai: "gpt-6.1", bad: 3 },
  }));
  assertEquals(config.defaultTier, "performance");
  // 重複は除去され、順序は設定どおり維持される。
  assertEquals(config.tierProviders.free, ["deepseek", "groq"]);
  assertEquals(config.tierProviders.premium, ["anthropic"]);
  // 未知 Tier と空配列は無視される (その Tier は既定値にフォールバック)。
  assertEquals(config.tierProviders.budget, undefined);
  assertEquals(config.providerModels, {
    google: "gemini-3.1-pro",
    openai: "gpt-6.1",
  });
});

Deno.test("resolveTierProviders keeps defaults when config is empty", () => {
  const resolved = resolveTierProviders(
    parseModelRoutingConfig(null),
    DEFAULT_TIERS,
  );
  assertEquals(resolved, DEFAULT_TIERS);
});

Deno.test("config change switches the routed provider and model, and a response is returned", async () => {
  const calls: { provider: string; model?: string }[] = [];
  const callProvider = (
    providerId: string,
    model: string | undefined,
  ): Promise<RoutedProviderCallResult> => {
    calls.push({ provider: providerId, model });
    return Promise.resolve({
      ok: true,
      text: `answer from ${providerId}`,
      modelUsed: model ?? `${providerId}-default`,
    });
  };

  // 設定 A: 既定値のまま → free の先頭 groq / 既定モデルで応答する。
  const configA = parseModelRoutingConfig(null);
  const resultA = await runTierRouting({
    config: configA,
    tierProviders: resolveTierProviders(configA, DEFAULT_TIERS),
    startTier: resolveStartTier(configA, undefined, "free"),
    isProviderKnown: () => true,
    callProvider,
  });
  assertEquals(resultA?.provider, "groq");
  assertEquals(resultA?.tier, "free");
  assertEquals(resultA?.text, "answer from groq");
  assertEquals(resultA?.modelUsed, "groq-default");

  // 設定 B: free の先頭と google のモデルを変更 → 切り替わった
  // プロバイダ/モデルで応答が返る。
  const configB = parseModelRoutingConfig(JSON.stringify({
    tiers: { free: ["google", "groq"] },
    provider_models: { google: "gemini-3.1-pro" },
  }));
  const resultB = await runTierRouting({
    config: configB,
    tierProviders: resolveTierProviders(configB, DEFAULT_TIERS),
    startTier: resolveStartTier(configB, undefined, "free"),
    isProviderKnown: () => true,
    callProvider,
  });
  assertEquals(resultB?.provider, "google");
  assertEquals(resultB?.tier, "free");
  assertEquals(resultB?.text, "answer from google");
  assertEquals(resultB?.modelUsed, "gemini-3.1-pro");
  assertEquals(calls, [
    { provider: "groq", model: undefined },
    { provider: "google", model: "gemini-3.1-pro" },
  ]);
});

Deno.test("config default_tier changes the start tier, explicit request tier wins", async () => {
  const config = parseModelRoutingConfig(JSON.stringify({
    default_tier: "performance",
  }));
  assertEquals(resolveStartTier(config, undefined, "free"), "performance");
  assertEquals(resolveStartTier(config, "budget", "free"), "budget");
  assertEquals(
    resolveStartTier(parseModelRoutingConfig(null), undefined, "free"),
    "free",
  );

  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: resolveStartTier(config, undefined, "free"),
    isProviderKnown: () => true,
    callProvider: (providerId, model) =>
      Promise.resolve({
        ok: true,
        text: `answer from ${providerId}`,
        modelUsed: model,
      }),
  });
  // free/budget を飛ばして performance の先頭から開始する。
  assertEquals(result?.provider, "google");
  assertEquals(result?.tier, "performance");
  assertEquals(result?.attempted, ["google"]);
});

Deno.test("runTierRouting escalates tiers in policy order and skips unknown providers", async () => {
  const config = parseModelRoutingConfig(JSON.stringify({
    tiers: { free: ["unknown_provider", "groq"] },
  }));
  const attempted: string[] = [];
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: (pid) => pid !== "unknown_provider",
    callProvider: (providerId) => {
      attempted.push(providerId);
      return Promise.resolve(
        providerId === "sambanova"
          ? { ok: true, text: "budget answer", modelUsed: "sambanova-x" }
          : { ok: false, error: "boom" },
      );
    },
  });
  // free (設定で groq のみに置換済み) が全滅したら budget へ
  // エスカレーションする (ポリシー §5)。
  assertEquals(attempted, ["groq", "sambanova"]);
  assertEquals(result?.provider, "sambanova");
  assertEquals(result?.tier, "budget");
  assertEquals(result?.text, "budget answer");
});

Deno.test("runTierRouting returns null when all tiers are exhausted (fail-closed)", async () => {
  const config = parseModelRoutingConfig(null);
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "premium",
    isProviderKnown: () => true,
    callProvider: () => Promise.resolve({ ok: false, error: "down" }),
  });
  assertEquals(result, null);
});

Deno.test("runTierRouting stops when beforeAttempt returns false", async () => {
  const config = parseModelRoutingConfig(null);
  let calls = 0;
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    beforeAttempt: () => false,
    callProvider: () => {
      calls++;
      return Promise.resolve({ ok: true, text: "never" });
    },
  });
  assertEquals(result, null);
  assertEquals(calls, 0);
});

Deno.test("resolveProviderModel precedence: explicit > config > anthropic route > default", () => {
  const config = parseModelRoutingConfig(JSON.stringify({
    provider_models: { anthropic: "claude-configured", google: "gemini-x" },
  }));
  assertEquals(
    resolveProviderModel({
      config,
      providerId: "google",
      explicitModel: "req-model",
    }),
    "req-model",
  );
  assertEquals(
    resolveProviderModel({ config, providerId: "google" }),
    "gemini-x",
  );
  assertEquals(
    resolveProviderModel({
      config,
      providerId: "anthropic",
      anthropicModel: "claude-effort",
    }),
    "claude-configured",
  );
  assertEquals(
    resolveProviderModel({
      config: parseModelRoutingConfig(null),
      providerId: "anthropic",
      anthropicModel: "claude-effort",
    }),
    "claude-effort",
  );
  assertEquals(
    resolveProviderModel({
      config: parseModelRoutingConfig(null),
      providerId: "openai",
    }),
    undefined,
  );
});

function successStat(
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
    // "all" は chat_auto 全滅時の合成行で実プロバイダではない。
    { provider: "all", success: false },
    { provider: "", success: true },
    { provider: "deepseek" },
    { success: true },
    { provider: "novita_ai", success: "yes" },
  ]);
  assertEquals(stats.get("groq"), successStat("groq", 2, 1));
  assertEquals(stats.get("cerebras"), successStat("cerebras", 0, 1));
  assertEquals(stats.has("all"), false);
  assertEquals(stats.has("deepseek"), false);
  assertEquals(stats.has("novita_ai"), false);
  assertEquals(stats.size, 2);
});

Deno.test("providerSuccessRate uses the neutral prior for unmeasured providers", () => {
  assertEquals(
    providerSuccessRate(undefined),
    UNMEASURED_PROVIDER_SUCCESS_RATE,
  );
  assertEquals(providerSuccessRate(successStat("groq", 0, 0)), 0.5);
  assertEquals(providerSuccessRate(successStat("groq", 3, 1)), 0.75);
  assertEquals(providerSuccessRate(successStat("groq", 0, 4)), 0);
  assertEquals(SUCCESS_RATE_STATS_WINDOW_MS, 24 * 60 * 60 * 1000);
  assertEquals(SUCCESS_RATE_STATS_LIMIT, 500);
});

Deno.test("orderProvidersBySuccessRate keeps the configured order when no stats exist", () => {
  const configured = ["groq", "cerebras", "deepseek"];
  assertEquals(
    orderProvidersBySuccessRate(configured, new Map()),
    configured,
  );
});

Deno.test("runTierRouting demotes a recently failing provider within its tier and still returns a response", async () => {
  const config = parseModelRoutingConfig(null);
  const stats = new Map<string, ProviderSuccessStat>([
    // free 先頭の groq が直近で全滅している場合は後順に下がる (§4-2)。
    ["groq", successStat("groq", 0, 10)],
    ["cerebras", successStat("cerebras", 9, 1)],
  ]);
  const attempted: string[] = [];
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    providerSuccessStats: stats,
    callProvider: (providerId) => {
      attempted.push(providerId);
      return Promise.resolve(
        providerId === "cerebras"
          ? { ok: true, text: "answer from cerebras", modelUsed: "cerebras-x" }
          : { ok: false, error: "boom" },
      );
    },
  });
  // cerebras (成功率 0.9) が先に試行され、応答が返る。実績なしの
  // deepseek (中立値 0.5) が次で、groq (成功率 0) は最後になる。
  assertEquals(attempted, ["cerebras"]);
  assertEquals(result?.provider, "cerebras");
  assertEquals(result?.tier, "free");
  assertEquals(result?.text, "answer from cerebras");

  const orderStats = new Map<string, ProviderSuccessStat>([
    ["groq", successStat("groq", 0, 10)],
    ["cerebras", successStat("cerebras", 9, 1)],
    ["deepseek", successStat("deepseek", 5, 5)],
  ]);
  assertEquals(
    orderProvidersBySuccessRate(DEFAULT_TIERS.free, orderStats),
    ["cerebras", "deepseek", "groq"],
  );
});

Deno.test("runTierRouting falls back to the configured order when stats are missing or cannot be fetched", async () => {
  const config = parseModelRoutingConfig(null);
  const callProvider = (
    providerId: string,
  ): Promise<RoutedProviderCallResult> =>
    Promise.resolve({
      ok: true,
      text: `answer from ${providerId}`,
      modelUsed: `${providerId}-default`,
    });

  // 統計なし: 従来順序 (既定の先頭 groq) のまま。
  const noStats = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    callProvider,
  });
  assertEquals(noStats?.provider, "groq");

  // 統計取得が例外で失敗しても従来順序にフォールバックする。
  const fetchFails = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    fetchProviderSuccessStats: () =>
      Promise.reject(new Error("stats unavailable")),
    callProvider,
  });
  assertEquals(fetchFails?.provider, "groq");
  assertEquals(fetchFails?.text, "answer from groq");

  // 統計取得が null を返した場合も従来順序のまま。
  const fetchNull = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    fetchProviderSuccessStats: () => Promise.resolve(null),
    callProvider,
  });
  assertEquals(fetchNull?.provider, "groq");
});

Deno.test("runTierRouting uses stats fetched lazily when ordering providers", async () => {
  const config = parseModelRoutingConfig(null);
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    fetchProviderSuccessStats: () =>
      Promise.resolve(
        new Map<string, ProviderSuccessStat>([
          ["groq", successStat("groq", 0, 5)],
          ["deepseek", successStat("deepseek", 5, 0)],
        ]),
      ),
    callProvider: (providerId) =>
      Promise.resolve({
        ok: true,
        text: `answer from ${providerId}`,
        modelUsed: `${providerId}-default`,
      }),
  });
  // deepseek (成功率 1.0) が cerebras (実績なし 0.5) と groq (0) より先。
  assertEquals(result?.provider, "deepseek");
  assertEquals(result?.attempted, ["deepseek"]);
});
