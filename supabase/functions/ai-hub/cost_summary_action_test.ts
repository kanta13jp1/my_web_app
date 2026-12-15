import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  aiHubActionAccess,
  authorizeAiHubAction,
} from "./action_access_policy.ts";

// ai_hub.cost_summary は全ユーザーのコスト集計を service role で読むため、
// observability 系アクションと同じ service_role 限定の認可にする。
Deno.test("ai_hub.cost_summary is registered as service_role-only like the observability actions", () => {
  assertEquals(aiHubActionAccess("ai_hub.cost_summary"), "service_role");
  assertEquals(
    aiHubActionAccess("ai_hub.cost_summary"),
    aiHubActionAccess("observability.provider_health"),
  );
});

Deno.test("ai_hub.cost_summary rejects anonymous and authenticated callers, allows service role", () => {
  assertEquals(
    authorizeAiHubAction("ai_hub.cost_summary", {
      userId: null,
      isServiceRole: false,
    }),
    { allowed: false, status: 401, error: "Unauthorized" },
  );
  assertEquals(
    authorizeAiHubAction("ai_hub.cost_summary", {
      userId: "test-user",
      isServiceRole: false,
    }),
    { allowed: false, status: 403, error: "Forbidden" },
  );
  assertEquals(
    authorizeAiHubAction("ai_hub.cost_summary", {
      userId: null,
      isServiceRole: true,
    }),
    { allowed: true },
  );
});
