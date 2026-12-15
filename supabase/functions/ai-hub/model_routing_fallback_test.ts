// Issue #6868: AIモデルルーティングのフォールバック動作の検証。
//
// 親 #6684 の受け入れ条件「プロバイダ障害を模擬し、次候補モデルへ自動で
// 切り替わること」「障害模擬時に継続して応答が返ること」を、#6867 で
// 実装した runTierRouting (docs/AI_MODEL_ROUTING_POLICY.md §5) に対して
// 検証する。model_routing_config_test.ts が設定駆動の切り替えと Tier
// エスカレーションの基本形を担い、本ファイルは障害模擬に特化する:
// 同一 Tier 内の次候補への切替、例外 throw の失敗扱い、空応答の失敗扱い、
// 設定済み Tier 列での切替順序とフォールバック先モデル、全 Tier 全滅時の
// fail-closed、フォールバック途中の時間予算打ち切り、失敗トレイル。
//
// 明示指定 provider.chat の課金フォールバック (PR #7017,
// provider_billing_fallback.ts) には干渉しない (対象外)。
import {
  parseModelRoutingConfig,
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

function assert(condition: boolean, message: string): void {
  if (!condition) throw new Error(`assertion failed: ${message}`);
}

const DEFAULT_TIERS: Record<RoutingTier, string[]> = {
  free: ["groq", "cerebras", "deepseek"],
  budget: ["sambanova", "minimax"],
  performance: ["google", "openai"],
  premium: ["anthropic", "google"],
};

interface FailureRecord {
  provider: string;
  tier: RoutingTier;
  error?: string;
  attemptMs: number;
}

Deno.test("fallback: provider failure in the same tier switches to the next candidate and a response is returned", async () => {
  const config = parseModelRoutingConfig(null);
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    callProvider: (providerId) =>
      Promise.resolve(
        providerId === "groq"
          ? { ok: false, error: "simulated outage: HTTP 503" }
          : {
            ok: true,
            text: `answer from ${providerId}`,
            modelUsed: `${providerId}-default`,
          },
      ),
  });
  // 先頭プロバイダの障害でも、同 Tier の次候補へ自動で切り替わり、
  // 応答が継続して返る (受け入れ条件)。
  assertEquals(result?.provider, "cerebras");
  assertEquals(result?.tier, "free");
  assertEquals(result?.text, "answer from cerebras");
  assertEquals(result?.attempted, ["groq", "cerebras"]);
});

Deno.test("fallback: a throwing provider call is treated as a failure and the next candidate answers", async () => {
  const config = parseModelRoutingConfig(null);
  const failures: FailureRecord[] = [];
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    callProvider: (providerId) => {
      if (providerId === "groq") {
        return Promise.reject(new Error("simulated network failure"));
      }
      return Promise.resolve({
        ok: true,
        text: `answer from ${providerId}`,
        modelUsed: `${providerId}-default`,
      });
    },
    onAttemptFailed: (providerId, tier, attemptResult, attemptMs) => {
      failures.push({
        provider: providerId,
        tier,
        error: attemptResult.error,
        attemptMs,
      });
    },
  });
  assertEquals(result?.provider, "cerebras");
  assertEquals(result?.text, "answer from cerebras");
  // 例外は失敗として記録され、例外文字列がトレイルに残る。
  assertEquals(failures.length, 1);
  assertEquals(failures[0].provider, "groq");
  assertEquals(failures[0].tier, "free");
  assert(
    (failures[0].error ?? "").includes("simulated network failure"),
    "thrown error is recorded in the failure trail",
  );
});

Deno.test("fallback: an ok result with empty text is treated as a failure and routing continues", async () => {
  const config = parseModelRoutingConfig(null);
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    callProvider: (providerId) =>
      Promise.resolve(
        providerId === "groq"
          ? { ok: true, text: "", modelUsed: "groq-empty" }
          : {
            ok: true,
            text: `answer from ${providerId}`,
            modelUsed: `${providerId}-default`,
          },
      ),
  });
  // ok でも本文が空なら応答として採用せず、次候補へ切り替わる。
  assertEquals(result?.provider, "cerebras");
  assertEquals(result?.text, "answer from cerebras");
  assertEquals(result?.attempted, ["groq", "cerebras"]);
});

Deno.test("fallback: configured tier order is honoured and the fallback provider uses its configured model", async () => {
  const config = parseModelRoutingConfig(JSON.stringify({
    tiers: { free: ["deepseek", "groq"] },
    provider_models: { groq: "llama-configured" },
  }));
  const calls: { provider: string; model?: string }[] = [];
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    callProvider: (
      providerId: string,
      model: string | undefined,
    ): Promise<RoutedProviderCallResult> => {
      calls.push({ provider: providerId, model });
      return Promise.resolve(
        providerId === "deepseek"
          ? { ok: false, error: "simulated outage: quota exhausted" }
          : { ok: true, text: "answer from groq", modelUsed: model },
      );
    },
  });
  // 設定した順序どおりに試行し、フォールバック先には設定モデルが渡る。
  assertEquals(calls, [
    { provider: "deepseek", model: undefined },
    { provider: "groq", model: "llama-configured" },
  ]);
  assertEquals(result?.provider, "groq");
  assertEquals(result?.modelUsed, "llama-configured");
  assertEquals(result?.text, "answer from groq");
});

Deno.test("fallback: when every provider in the start tier fails, routing escalates and still returns a response", async () => {
  const config = parseModelRoutingConfig(null);
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    callProvider: (providerId) =>
      Promise.resolve(
        providerId === "sambanova"
          ? { ok: true, text: "budget answer", modelUsed: "sambanova-x" }
          : { ok: false, error: "simulated outage" },
      ),
  });
  // free 全滅でも budget へエスカレーションして応答が返る (ポリシー §5)。
  assertEquals(result?.attempted, [
    "groq",
    "cerebras",
    "deepseek",
    "sambanova",
  ]);
  assertEquals(result?.provider, "sambanova");
  assertEquals(result?.tier, "budget");
  assertEquals(result?.text, "budget answer");
});

Deno.test("fallback: onAttemptFailed records every failed attempt in order before the successful fallback", async () => {
  const config = parseModelRoutingConfig(null);
  const failures: FailureRecord[] = [];
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    callProvider: (providerId) =>
      Promise.resolve(
        providerId === "deepseek"
          ? { ok: true, text: "third candidate answer" }
          : { ok: false, error: `simulated failure of ${providerId}` },
      ),
    onAttemptFailed: (providerId, tier, attemptResult, attemptMs) => {
      failures.push({
        provider: providerId,
        tier,
        error: attemptResult.error,
        attemptMs,
      });
    },
  });
  assertEquals(result?.provider, "deepseek");
  assertEquals(result?.text, "third candidate answer");
  // 成功した試行は失敗トレイルに含まれず、失敗は試行順に全件残る。
  assertEquals(
    failures.map((f) => [f.provider, f.tier, f.error]),
    [
      ["groq", "free", "simulated failure of groq"],
      ["cerebras", "free", "simulated failure of cerebras"],
    ],
  );
  for (const failure of failures) {
    assert(
      Number.isFinite(failure.attemptMs) && failure.attemptMs >= 0,
      "attemptMs is a non-negative number",
    );
  }
});

Deno.test("fallback: budget stop during fallback aborts routing (fail-closed, no response)", async () => {
  const config = parseModelRoutingConfig(null);
  let calls = 0;
  let checks = 0;
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    beforeAttempt: () => {
      checks++;
      return checks === 1;
    },
    callProvider: () => {
      calls++;
      return Promise.resolve({ ok: false, error: "simulated outage" });
    },
  });
  // フォールバック途中で時間予算が切れたら、それ以上試行せず null
  // (fail-closed) を返す。
  assertEquals(result, null);
  assertEquals(calls, 1);
});

Deno.test("fallback: when failure simulation exhausts every tier, routing returns null after trying all providers in policy order", async () => {
  const config = parseModelRoutingConfig(null);
  const attempted: string[] = [];
  const result = await runTierRouting({
    config,
    tierProviders: resolveTierProviders(config, DEFAULT_TIERS),
    startTier: "free",
    isProviderKnown: () => true,
    callProvider: (providerId) => {
      attempted.push(providerId);
      return Promise.resolve({ ok: false, error: "simulated outage" });
    },
  });
  // 全 Tier 全滅時は null (fail-closed)。試行順はポリシー §5 の
  // Tier 順序どおりで、全候補を漏れなく試す。
  assertEquals(result, null);
  assertEquals(attempted, [
    "groq",
    "cerebras",
    "deepseek",
    "sambanova",
    "minimax",
    "google",
    "openai",
    "anthropic",
    "google",
  ]);
});
