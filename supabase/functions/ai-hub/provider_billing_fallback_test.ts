import {
  isBillingFallbackEnabled,
  ProviderPaymentCooldownTracker,
} from "./provider_payment_cooldown.ts";
import {
  type BillingFallbackCallResult,
  tryBillingFallback,
} from "./provider_billing_fallback.ts";

function assertEquals<T>(actual: T, expected: T, message?: string): void {
  const actualJson = JSON.stringify(actual);
  const expectedJson = JSON.stringify(expected);
  if (actual !== expected && actualJson !== expectedJson) {
    throw new Error(
      `${message ? `${message}: ` : ""}expected ${expectedJson}, got ${actualJson}`,
    );
  }
}

function ok(text: string): BillingFallbackCallResult {
  return { ok: true, text, modelUsed: "test-model" };
}

function fail(error: string): BillingFallbackCallResult {
  return { ok: false, error };
}

Deno.test("isBillingFallbackEnabled defaults on and honors off values", () => {
  assertEquals(isBillingFallbackEnabled(undefined), true);
  assertEquals(isBillingFallbackEnabled(null), true);
  assertEquals(isBillingFallbackEnabled(""), true);
  assertEquals(isBillingFallbackEnabled("on"), true);
  assertEquals(isBillingFallbackEnabled("off"), false);
  assertEquals(isBillingFallbackEnabled("OFF"), false);
  assertEquals(isBillingFallbackEnabled("0"), false);
  assertEquals(isBillingFallbackEnabled("false"), false);
  assertEquals(isBillingFallbackEnabled("no"), false);
});

Deno.test("tryBillingFallback falls back to google first when anthropic is exhausted", async () => {
  const tracker = new ProviderPaymentCooldownTracker();
  const calls: string[] = [];
  const result = await tryBillingFallback({
    failedProvider: "anthropic",
    tracker,
    callProvider: (providerId) => {
      calls.push(providerId);
      return Promise.resolve(ok(`answer from ${providerId}`));
    },
  });
  assertEquals(result?.provider, "google");
  assertEquals(result?.text, "answer from google");
  assertEquals(calls, ["google"]);
});

Deno.test("tryBillingFallback walks the chain until a provider succeeds", async () => {
  const tracker = new ProviderPaymentCooldownTracker();
  const result = await tryBillingFallback({
    failedProvider: "openai",
    tracker,
    callProvider: (providerId) =>
      Promise.resolve(
        providerId === "nebius" ? ok("nebius answer") : fail("boom"),
      ),
  });
  assertEquals(result?.provider, "nebius");
  assertEquals(result?.attempted, ["google", "nebius"]);
});

Deno.test("tryBillingFallback skips cooldown, disabled and the failed provider itself", async () => {
  const tracker = new ProviderPaymentCooldownTracker();
  const start = 1_000_000;
  tracker.markExhausted("nebius", start);
  const calls: string[] = [];
  const result = await tryBillingFallback({
    failedProvider: "anthropic",
    tracker,
    disabledRaw: "openai",
    nowMs: start,
    callProvider: (providerId) => {
      calls.push(providerId);
      return Promise.resolve(fail("boom"));
    },
  });
  assertEquals(result, null);
  // chain is google -> nebius -> anthropic -> openai; nebius is in
  // cooldown, anthropic is the failed provider, openai is disabled.
  assertEquals(calls, ["google"]);
});

Deno.test("tryBillingFallback returns null when every candidate fails", async () => {
  const tracker = new ProviderPaymentCooldownTracker();
  const result = await tryBillingFallback({
    failedProvider: "anthropic",
    tracker,
    callProvider: () => Promise.resolve(fail("paidPlanRequired: x")),
  });
  assertEquals(result, null);
});

Deno.test("tryBillingFallback continues the chain when acceptText rejects", async () => {
  const tracker = new ProviderPaymentCooldownTracker();
  const result = await tryBillingFallback({
    failedProvider: "anthropic",
    tracker,
    callProvider: (providerId) => Promise.resolve(ok(`text-${providerId}`)),
    acceptText: (providerId, text) =>
      providerId === "google" ? null : text.toUpperCase(),
  });
  assertEquals(result?.provider, "nebius");
  assertEquals(result?.text, "TEXT-NEBIUS");
});

Deno.test("tryBillingFallback re-admits a provider after its cooldown expires", async () => {
  const tracker = new ProviderPaymentCooldownTracker();
  const start = 1_000_000;
  tracker.markExhausted("google", start);
  // 15 分の cooldown を過ぎた時点では google が再び候補に戻る (recovery)。
  const result = await tryBillingFallback({
    failedProvider: "anthropic",
    tracker,
    nowMs: start + 16 * 60 * 1000,
    callProvider: (providerId) => Promise.resolve(ok(`from ${providerId}`)),
  });
  assertEquals(result?.provider, "google");
  assertEquals(result?.attempted, ["google"]);
});

Deno.test("tryBillingFallback treats a throwing callProvider as a failed candidate", async () => {
  const tracker = new ProviderPaymentCooldownTracker();
  const result = await tryBillingFallback({
    failedProvider: "anthropic",
    tracker,
    callProvider: (providerId) =>
      providerId === "google"
        ? Promise.reject(new Error("network down"))
        : Promise.resolve(ok("recovered")),
  });
  assertEquals(result?.provider, "nebius");
  assertEquals(result?.text, "recovered");
});
