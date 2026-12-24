import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import type {
  AiCallCostRecord,
  AiCallCostStore,
} from "../_shared/ai_call_cost_middleware.ts";
import { recordImageGenerationCost } from "./image_cost_recording.ts";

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

Deno.test("recordImageGenerationCost: gpt-image success records usage and estimated cost", async () => {
  const store = fakeStore();
  const result = await recordImageGenerationCost(store, {
    model: "gpt-image-1.5",
    userId: "00000000-0000-4000-8000-000000000001",
    responsePayload: {
      data: [{ b64_json: "...." }],
      usage: { input_tokens: 100, output_tokens: 1056, total_tokens: 1156 },
    },
    latencyMs: 4200,
    recordedAt: "2026-12-24T03:40:00Z",
  });
  assertEquals(result.recorded, true);
  assertEquals(store.inserted.length, 1);
  const record = store.inserted[0];
  assertEquals(record.agent_name, "media-hub");
  assertEquals(record.action, "image.generate");
  assertEquals(record.provider, "openai");
  assertEquals(record.model, "gpt-image-1.5");
  assertEquals(record.user_id, "00000000-0000-4000-8000-000000000001");
  assertEquals(record.input_tokens, 100);
  assertEquals(record.output_tokens, 1056);
  assertEquals(record.total_tokens, 1156);
  // gpt-image-1.5: $5.00/1M text input + $32.00/1M image output
  // = 100 * 5 / 1e6 + 1056 * 32 / 1e6 = 0.0005 + 0.033792 = 0.034292 USD
  assertEquals(record.estimated_cost_usd, 0.034292);
  assertEquals(record.known_pricing, true);
  assertEquals(record.latency_ms, 4200);
});

Deno.test("recordImageGenerationCost: dall-e-3 without usage keeps cost null, never fakes 0", async () => {
  const store = fakeStore();
  const result = await recordImageGenerationCost(store, {
    model: "dall-e-3",
    userId: "00000000-0000-4000-8000-000000000001",
    responsePayload: { data: [{ url: "https://example.invalid/image.png" }] },
  });
  assertEquals(result.recorded, true);
  assertEquals(store.inserted.length, 1);
  assertEquals(store.inserted[0].model, "dall-e-3");
  assertEquals(store.inserted[0].estimated_cost_usd, null);
  assertEquals(store.inserted[0].known_pricing, false);
  assertEquals(store.inserted[0].total_tokens, 0);
});

Deno.test("recordImageGenerationCost: service_role caller is recorded with null user_id", async () => {
  const store = fakeStore();
  const result = await recordImageGenerationCost(store, {
    model: "gpt-image-1-mini",
    userId: "service_role",
    responsePayload: {
      usage: { input_tokens: 50, output_tokens: 1056, total_tokens: 1106 },
    },
  });
  assertEquals(result.recorded, true);
  assertEquals(store.inserted[0].user_id, null);
  // gpt-image-1-mini: $2.00/1M text input + $8.00/1M image output
  // = 50 * 2 / 1e6 + 1056 * 8 / 1e6 = 0.0001 + 0.008448 = 0.008548 USD
  assertEquals(store.inserted[0].estimated_cost_usd, 0.008548);
});

Deno.test("recordImageGenerationCost: store failure is swallowed, generation result unaffected", async () => {
  const failing: AiCallCostStore = {
    insert() {
      return Promise.reject(new Error("db unavailable"));
    },
  };
  const result = await recordImageGenerationCost(failing, {
    model: "gpt-image-1",
    userId: null,
    responsePayload: {
      usage: { input_tokens: 10, output_tokens: 272, total_tokens: 282 },
    },
  });
  assertEquals(result.recorded, false);
  assertEquals(result.reason, "db unavailable");
  // The would-be record still carries the estimate for observability.
  // gpt-image-1: 10 * 5 / 1e6 + 272 * 40 / 1e6 = 0.00005 + 0.01088
  assertEquals(result.record.estimated_cost_usd, 0.01093);
});
