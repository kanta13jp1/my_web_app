import {
  parseModelRoutingConfig,
  resolveProviderModel,
  resolveStartTier,
  resolveTierProviders,
  type RoutedProviderCallResult,
  type RoutingTier,
  runTierRouting,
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
