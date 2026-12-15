// ef_verification_suite_test.ts
//
// Issue #6829: Edge Function verification suite
// (happy / abnormal / CORS / Auth / 500 suppression).
//
// Cross-EF verification at the exported handler boundary of each target
// Edge Function. No deployed environment and no production secrets are
// required: every dependency is stubbed at the handler boundary, exactly
// like the existing per-EF suites do.
//
// Verification contract (shared by every target EF):
// - Happy: a well-formed request returns 2xx with a structured JSON body
//   and CORS headers.
// - CORS: an OPTIONS preflight returns 200 with
//   Access-Control-Allow-Origin.
// - Auth: missing / invalid / revoked credentials fail closed with
//   401/403 (never a 500).
// - Abnormal: malformed JSON, invalid parameters, unsupported methods and
//   other client-caused abnormal inputs are detected as 4xx structured
//   errors (never a 500).
// - 500 suppression: when a downstream dependency throws, no uncaught
//   exception escapes the handler. invoke() records any escape as a test
//   failure naming the EF and the scenario. When a handler returns a
//   controlled server-side failure, the body must stay structured JSON
//   and must not leak secrets or stack traces.
//
// Targets are the EFs that export a handler boundary:
// mcp-well-known, workos-scim-webhook, external-ai-webhook,
// rlhf-feedback-webhook and did-mcp-proxy. mcp-well-known is a public
// metadata endpoint by design, so its Auth viewpoint is verified as
// "reachable without credentials, and the payload carries no credential
// material".

import {
  assert,
  assertEquals,
  assertMatch,
  assertNotMatch,
} from "https://deno.land/std@0.224.0/assert/mod.ts";

import { sha256Hex } from "./internal_hmac.ts";
import { computeWorkosHmacHex } from "./workos_scim.ts";
import { handleMcpWellKnownRequest } from "../mcp-well-known/index.ts";
import {
  createScimWebhookHandler,
  type ScimWebhookStore,
} from "../workos-scim-webhook/index.ts";
import {
  createHandler as createExternalAiWebhookHandler,
  type ExternalWebhookDependencies,
  type WebhookApiKeyRecord,
} from "../external-ai-webhook/index.ts";
import {
  createHandler as createRlhfFeedbackHandler,
  type RlhfFeedbackRecord,
  type WebhookDependencies as RlhfWebhookDependencies,
} from "../rlhf-feedback-webhook/index.ts";
import {
  createHandler as createDidMcpProxyHandler,
  type DidMcpProxyDeps,
} from "../did-mcp-proxy/index.ts";

type EfHandler = (req: Request) => Promise<Response> | Response;

// Calls a target handler. An uncaught exception escaping the handler is
// the exact failure mode Issue #6829 wants recorded: rethrow it as a
// test failure annotated with the EF name and scenario.
async function invoke(
  ef: string,
  scenario: string,
  handler: EfHandler,
  req: Request,
): Promise<Response> {
  try {
    return await handler(req);
  } catch (err) {
    const detail = err instanceof Error
      ? `${err.name}: ${err.message}`
      : String(err);
    throw new Error(
      `[ef-verification] ${ef} / ${scenario}: uncaught exception escaped ` +
        `the handler (${detail})`,
    );
  }
}

function assertCorsOrigin(res: Response, context: string): void {
  assertEquals(
    res.headers.get("Access-Control-Allow-Origin"),
    "*",
    `${context}: Access-Control-Allow-Origin must be present`,
  );
}

async function readJsonBody(
  res: Response,
  context: string,
): Promise<{ text: string; body: Record<string, unknown> }> {
  const text = await res.text();
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new Error(
      `${context}: response is not JSON: ${text.slice(0, 200)}`,
    );
  }
  assert(
    parsed !== null && typeof parsed === "object" && !Array.isArray(parsed),
    `${context}: response must be a JSON object`,
  );
  return { text, body: parsed as Record<string, unknown> };
}

// Asserts the response is a structured JSON error: a string `error`
// field, and no stack trace in the raw body.
async function assertStructuredError(
  res: Response,
  context: string,
): Promise<Record<string, unknown>> {
  const { text, body } = await readJsonBody(res, context);
  assertEquals(
    typeof body.error,
    "string",
    `${context}: error response must carry a string error field`,
  );
  assertNotMatch(
    text,
    /\n\s+at\s+\S+/,
    `${context}: error response must not leak a stack trace`,
  );
  return body;
}

function assertClientErrorStatus(res: Response, context: string): void {
  assert(
    res.status >= 400 && res.status < 500,
    `${context}: client-caused abnormal input must be detected as 4xx, ` +
      `got ${res.status}`,
  );
}

function withEnv(name: string, value: string | null): () => void {
  const previous = Deno.env.get(name);
  if (value === null) Deno.env.delete(name);
  else Deno.env.set(name, value);
  return () => {
    if (previous === undefined) Deno.env.delete(name);
    else Deno.env.set(name, previous);
  };
}

function withEnvs(entries: Record<string, string | null>): () => void {
  const restores = Object.entries(entries).map(([name, value]) =>
    withEnv(name, value)
  );
  return () => restores.forEach((restore) => restore());
}

// ---------------------------------------------------------------------------
// mcp-well-known
// ---------------------------------------------------------------------------

const WELL_KNOWN_URL =
  "https://example.test/functions/v1/mcp-well-known/.well-known/oauth-protected-resource";
const WELL_KNOWN_CONFIGURED_ENV: Record<string, string | null> = {
  MCP_RESOURCE_URL: "https://example.test/mcp",
  WORKOS_ISSUER: "https://issuer.example.test",
  WORKOS_AUTHKIT_URL: "",
  WORKOS_AUTHKIT_DOMAIN: "",
};

Deno.test("ef-verification mcp-well-known: happy path returns metadata with CORS headers", async () => {
  const restore = withEnvs(WELL_KNOWN_CONFIGURED_ENV);
  try {
    const res = await invoke(
      "mcp-well-known",
      "happy",
      handleMcpWellKnownRequest,
      new Request(WELL_KNOWN_URL),
    );
    assertEquals(res.status, 200);
    assertCorsOrigin(res, "mcp-well-known happy");
    assertEquals(res.headers.get("Cache-Control"), "public, max-age=3600");
    const { body } = await readJsonBody(res, "mcp-well-known happy");
    assertEquals(body.resource, "https://example.test/mcp");
    assertEquals(body.authorization_servers, ["https://issuer.example.test"]);
  } finally {
    restore();
  }
});

Deno.test("ef-verification mcp-well-known: CORS preflight is answered without auth", async () => {
  const res = await invoke(
    "mcp-well-known",
    "cors",
    handleMcpWellKnownRequest,
    new Request(WELL_KNOWN_URL, { method: "OPTIONS" }),
  );
  assertEquals(res.status, 200);
  assertCorsOrigin(res, "mcp-well-known cors");
  const allowHeaders = res.headers.get("Access-Control-Allow-Headers") ?? "";
  assertMatch(allowHeaders, /authorization/);
  // The shared CORS contract also allows W3C / Sentry trace propagation.
  for (
    const header of ["traceparent", "tracestate", "baggage", "sentry-trace"]
  ) {
    assert(
      allowHeaders.includes(header),
      `mcp-well-known cors: Allow-Headers must include ${header}`,
    );
  }
});

Deno.test("ef-verification mcp-well-known: abnormal paths and methods are 404, never 500", async () => {
  const restore = withEnvs(WELL_KNOWN_CONFIGURED_ENV);
  try {
    const unknownPath = await invoke(
      "mcp-well-known",
      "abnormal-path",
      handleMcpWellKnownRequest,
      new Request("https://example.test/functions/v1/mcp-well-known/health"),
    );
    assertEquals(unknownPath.status, 404);
    assertClientErrorStatus(unknownPath, "mcp-well-known abnormal-path");

    const wrongMethod = await invoke(
      "mcp-well-known",
      "abnormal-method",
      handleMcpWellKnownRequest,
      new Request(WELL_KNOWN_URL, { method: "POST" }),
    );
    assertEquals(wrongMethod.status, 404);
    assertClientErrorStatus(wrongMethod, "mcp-well-known abnormal-method");
  } finally {
    restore();
  }
});

Deno.test("ef-verification mcp-well-known: public by design, payload carries no credential material", async () => {
  const restore = withEnvs(WELL_KNOWN_CONFIGURED_ENV);
  try {
    const res = await invoke(
      "mcp-well-known",
      "auth-public-contract",
      handleMcpWellKnownRequest,
      new Request(WELL_KNOWN_URL),
    );
    assertEquals(res.status, 200);
    const { body } = await readJsonBody(res, "mcp-well-known auth");
    for (const key of Object.keys(body)) {
      assertNotMatch(
        key,
        /secret|password|private|api_key/i,
        `mcp-well-known auth: metadata key "${key}" looks like credential material`,
      );
    }
  } finally {
    restore();
  }
});

Deno.test("ef-verification mcp-well-known: missing config fails closed as a structured error, not an uncaught exception", async () => {
  const restore = withEnvs({
    MCP_RESOURCE_URL: null,
    WORKOS_ISSUER: null,
    WORKOS_AUTHKIT_URL: null,
    WORKOS_AUTHKIT_DOMAIN: null,
  });
  try {
    const res = await invoke(
      "mcp-well-known",
      "500-suppression-config",
      handleMcpWellKnownRequest,
      new Request(WELL_KNOWN_URL),
    );
    assertEquals(res.status, 500);
    const body = await assertStructuredError(
      res,
      "mcp-well-known 500-suppression-config",
    );
    assertEquals(body.error, "mcp_well_known_not_configured");
  } finally {
    restore();
  }
});

// ---------------------------------------------------------------------------
// workos-scim-webhook
// ---------------------------------------------------------------------------

const SCIM_URL = "https://example.supabase.co/functions/v1/workos-scim-webhook";
const SCIM_SIGNING = ["whsec", "testworkoswebhooksecret123"].join("_");
const SCIM_NOW_MS = 1_764_000_000_000;
const SCIM_VALID_EVENT = JSON.stringify({
  id: "evt_suite_1",
  event: "dsync.user.created",
  data: {
    id: "dir_user_1",
    organization_id: "org_acme_1",
    directory_id: "dir_1",
    email: "bob@acme.example",
    state: "active",
    role: { slug: "member" },
  },
});

function createMemoryScimStore(
  overrides: Partial<ScimWebhookStore> = {},
): ScimWebhookStore {
  return {
    hasProcessedEvent: () => Promise.resolve(false),
    findOrganizationId: (orgId) =>
      Promise.resolve(orgId === "org_acme_1" ? "org-uuid-1" : null),
    findSupabaseUserId: () => Promise.resolve("sb-user-1"),
    upsertDirectoryMembership: () => Promise.resolve(),
    insertScimSyncEvent: () => Promise.resolve(),
    ...overrides,
  };
}

function scimHandler(store: ScimWebhookStore = createMemoryScimStore()) {
  return createScimWebhookHandler({
    hmacMaterial: SCIM_SIGNING,
    nowMs: () => SCIM_NOW_MS,
    store,
  });
}

async function scimSignedRequest(rawBody: string): Promise<Request> {
  const sig = await computeWorkosHmacHex(
    String(SCIM_NOW_MS),
    rawBody,
    SCIM_SIGNING,
  );
  return new Request(SCIM_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "WorkOS-Signature": `t=${SCIM_NOW_MS}, v1=${sig}`,
    },
    body: rawBody,
  });
}

Deno.test("ef-verification workos-scim-webhook: happy path syncs a signed event", async () => {
  const res = await invoke(
    "workos-scim-webhook",
    "happy",
    scimHandler(),
    await scimSignedRequest(SCIM_VALID_EVENT),
  );
  assertEquals(res.status, 200);
  assertCorsOrigin(res, "workos-scim-webhook happy");
  const { body } = await readJsonBody(res, "workos-scim-webhook happy");
  assertEquals(body.ok, true);
  assertEquals(body.duplicate, false);
  assertEquals(body.workos_event_id, "evt_suite_1");
});

Deno.test("ef-verification workos-scim-webhook: CORS preflight allows the signature header", async () => {
  const res = await invoke(
    "workos-scim-webhook",
    "cors",
    scimHandler(),
    new Request(SCIM_URL, { method: "OPTIONS" }),
  );
  assertEquals(res.status, 200);
  assertCorsOrigin(res, "workos-scim-webhook cors");
  const allowHeaders = res.headers.get("Access-Control-Allow-Headers") ?? "";
  assertMatch(allowHeaders, /workos-signature/);
  // The shared CORS contract also allows W3C / Sentry trace propagation.
  for (
    const header of ["traceparent", "tracestate", "baggage", "sentry-trace"]
  ) {
    assert(
      allowHeaders.includes(header),
      `workos-scim-webhook cors: Allow-Headers must include ${header}`,
    );
  }
});

Deno.test("ef-verification workos-scim-webhook: missing or bad signature fails closed with 401", async () => {
  const handler = scimHandler();

  const missing = await invoke(
    "workos-scim-webhook",
    "auth-missing",
    handler,
    new Request(SCIM_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: SCIM_VALID_EVENT,
    }),
  );
  assertEquals(missing.status, 401);
  assertClientErrorStatus(missing, "workos-scim-webhook auth-missing");
  await assertStructuredError(missing, "workos-scim-webhook auth-missing");

  const bad = await invoke(
    "workos-scim-webhook",
    "auth-invalid",
    handler,
    new Request(SCIM_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "WorkOS-Signature": `t=${SCIM_NOW_MS}, v1=${"0".repeat(64)}`,
      },
      body: SCIM_VALID_EVENT,
    }),
  );
  assertEquals(bad.status, 401);
  assertClientErrorStatus(bad, "workos-scim-webhook auth-invalid");
  await assertStructuredError(bad, "workos-scim-webhook auth-invalid");
});

Deno.test("ef-verification workos-scim-webhook: abnormal inputs are detected as 4xx, never 500", async () => {
  const handler = scimHandler();

  const malformed = await invoke(
    "workos-scim-webhook",
    "abnormal-json",
    handler,
    await scimSignedRequest("not-json{"),
  );
  assertEquals(malformed.status, 400);
  assertClientErrorStatus(malformed, "workos-scim-webhook abnormal-json");
  await assertStructuredError(malformed, "workos-scim-webhook abnormal-json");

  const unknownEvent = await invoke(
    "workos-scim-webhook",
    "abnormal-event-type",
    handler,
    await scimSignedRequest(JSON.stringify({
      id: "evt_suite_bad",
      event: "dsync.user.exploded",
      data: { id: "dir_user_1", organization_id: "org_acme_1" },
    })),
  );
  assertEquals(unknownEvent.status, 400);
  assertClientErrorStatus(
    unknownEvent,
    "workos-scim-webhook abnormal-event-type",
  );
  await assertStructuredError(
    unknownEvent,
    "workos-scim-webhook abnormal-event-type",
  );

  const missingId = await invoke(
    "workos-scim-webhook",
    "abnormal-missing-id",
    handler,
    await scimSignedRequest(JSON.stringify({
      event: "dsync.user.created",
      data: { id: "dir_user_1", organization_id: "org_acme_1" },
    })),
  );
  assertEquals(missingId.status, 400);
  assertClientErrorStatus(
    missingId,
    "workos-scim-webhook abnormal-missing-id",
  );

  const wrongMethod = await invoke(
    "workos-scim-webhook",
    "abnormal-method",
    handler,
    new Request(SCIM_URL, { method: "GET" }),
  );
  assertEquals(wrongMethod.status, 405);
  assertClientErrorStatus(wrongMethod, "workos-scim-webhook abnormal-method");

  const oversized = await invoke(
    "workos-scim-webhook",
    "abnormal-oversized",
    handler,
    new Request(SCIM_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: "x".repeat(70_000),
    }),
  );
  assertEquals(oversized.status, 413);
  assertClientErrorStatus(oversized, "workos-scim-webhook abnormal-oversized");
});

Deno.test("ef-verification workos-scim-webhook: store failure is contained as a structured error, not an uncaught exception", async () => {
  const failingStore = createMemoryScimStore({
    insertScimSyncEvent: () =>
      Promise.reject(new Error("scim insert exploded")),
  });
  const res = await invoke(
    "workos-scim-webhook",
    "500-suppression-store",
    scimHandler(failingStore),
    await scimSignedRequest(SCIM_VALID_EVENT),
  );
  assertEquals(res.status, 500);
  await assertStructuredError(res, "workos-scim-webhook 500-suppression-store");
});

// ---------------------------------------------------------------------------
// external-ai-webhook
// ---------------------------------------------------------------------------

const EXT_URL = "https://example.supabase.co/functions/v1/external-ai-webhook";
const EXT_USER_UUID = "11111111-1111-4111-8111-111111111111";
const EXT_CREDENTIAL = "eaw_valid_test_cred_123456";
const EXT_GHP_SAMPLE = ["ghp", "samplevalue123456"].join("_");
const EXT_VALID_BODY = JSON.stringify({
  source_tool: "n8n",
  event_type: "youtube.metrics.synced",
  payload: { views: 10 },
});

async function buildExtDeps(
  overrides: Partial<ExternalWebhookDependencies> = {},
): Promise<ExternalWebhookDependencies> {
  const keyRecord: WebhookApiKeyRecord = {
    id: "key-1",
    user_id: EXT_USER_UUID,
    key_hash: (await sha256Hex(EXT_CREDENTIAL)).toLowerCase(),
    is_active: true,
  };
  return {
    env: {
      supabaseUrl: "https://example.supabase.co",
      adminRoleCredential: "svc-role-stub-val",
    },
    verifyJwtUser: (jwtInput: string) =>
      Promise.resolve(
        jwtInput === "valid-user-jwt"
          ? { id: EXT_USER_UUID, isAdmin: false }
          : null,
      ),
    lookupCredentialByHash: (candidateHash: string) =>
      Promise.resolve(
        candidateHash === keyRecord.key_hash ? keyRecord : null,
      ),
    touchApiKeyLastUsed: () => Promise.resolve(),
    insertEvent: (input) =>
      Promise.resolve({
        id: "evt-1",
        created_at: "2026-11-25T00:00:00.000Z",
        ...input,
      }),
    ...overrides,
  };
}

function extRequest(
  body: string,
  headers: Record<string, string> = {},
): Request {
  return new Request(EXT_URL, {
    method: "POST",
    headers: { "Content-Type": "application/json", ...headers },
    body,
  });
}

Deno.test("ef-verification external-ai-webhook: happy path persists a valid event with 201", async () => {
  const handler = createExternalAiWebhookHandler(await buildExtDeps());
  const res = await invoke(
    "external-ai-webhook",
    "happy",
    handler,
    extRequest(EXT_VALID_BODY, { "X-Webhook-Api-Key": EXT_CREDENTIAL }),
  );
  assertEquals(res.status, 201);
  assertCorsOrigin(res, "external-ai-webhook happy");
  const { body } = await readJsonBody(res, "external-ai-webhook happy");
  assertEquals(body.ok, true);
  assertEquals(body.auth_method, "api_key");
});

Deno.test("ef-verification external-ai-webhook: CORS preflight is answered without auth", async () => {
  const handler = createExternalAiWebhookHandler(await buildExtDeps());
  const res = await invoke(
    "external-ai-webhook",
    "cors",
    handler,
    new Request(EXT_URL, { method: "OPTIONS" }),
  );
  assertEquals(res.status, 200);
  assertCorsOrigin(res, "external-ai-webhook cors");
});

Deno.test("ef-verification external-ai-webhook: missing, invalid and revoked credentials fail closed", async () => {
  const handler = createExternalAiWebhookHandler(await buildExtDeps());

  const missing = await invoke(
    "external-ai-webhook",
    "auth-missing",
    handler,
    extRequest(EXT_VALID_BODY),
  );
  assertEquals(missing.status, 401);
  assertClientErrorStatus(missing, "external-ai-webhook auth-missing");
  assertEquals(
    (await assertStructuredError(missing, "external-ai-webhook auth-missing"))
      .error,
    "authentication_required",
  );

  const wrongKey = await invoke(
    "external-ai-webhook",
    "auth-invalid-key",
    handler,
    extRequest(EXT_VALID_BODY, {
      "X-Webhook-Api-Key": "eaw_wrong_cred_000000000000",
    }),
  );
  assertEquals(wrongKey.status, 401);
  assertEquals(
    (await assertStructuredError(
      wrongKey,
      "external-ai-webhook auth-invalid-key",
    )).error,
    "invalid_api_key",
  );

  const badJwt = await invoke(
    "external-ai-webhook",
    "auth-invalid-jwt",
    handler,
    extRequest(EXT_VALID_BODY, { Authorization: "Bearer bad-jwt" }),
  );
  assertEquals(badJwt.status, 401);
  assertEquals(
    (await assertStructuredError(
      badJwt,
      "external-ai-webhook auth-invalid-jwt",
    )).error,
    "unauthorized",
  );

  const revokedHandler = createExternalAiWebhookHandler(
    await buildExtDeps({
      lookupCredentialByHash: (candidateHash: string) =>
        Promise.resolve({
          id: "key-revoked",
          user_id: EXT_USER_UUID,
          key_hash: candidateHash,
          is_active: false,
        }),
    }),
  );
  const revoked = await invoke(
    "external-ai-webhook",
    "auth-revoked",
    revokedHandler,
    extRequest(EXT_VALID_BODY, {
      "X-Webhook-Api-Key": "eaw_revoked_test_cred_1234",
    }),
  );
  assertEquals(revoked.status, 403);
  assertClientErrorStatus(revoked, "external-ai-webhook auth-revoked");
  assertEquals(
    (await assertStructuredError(revoked, "external-ai-webhook auth-revoked"))
      .error,
    "revoked_api_key",
  );
});

Deno.test("ef-verification external-ai-webhook: abnormal inputs are detected as 4xx, never 500", async () => {
  const handler = createExternalAiWebhookHandler(await buildExtDeps());
  const auth = { "X-Webhook-Api-Key": EXT_CREDENTIAL };

  const cases: Array<{
    scenario: string;
    request: Request;
    status: number;
    error: string;
  }> = [
    {
      scenario: "abnormal-json",
      request: extRequest("{oops", auth),
      status: 400,
      error: "invalid_json",
    },
    {
      scenario: "abnormal-json-array",
      request: extRequest("[1,2,3]", auth),
      status: 400,
      error: "invalid_json_object",
    },
    {
      scenario: "abnormal-source-tool",
      request: extRequest(
        JSON.stringify({ source_tool: "myspace", event_type: "x.y" }),
        auth,
      ),
      status: 400,
      error: "invalid_source_tool",
    },
    {
      scenario: "abnormal-event-type",
      request: extRequest(JSON.stringify({ source_tool: "n8n" }), auth),
      status: 400,
      error: "invalid_event_type",
    },
    {
      scenario: "abnormal-payload-shape",
      request: extRequest(
        JSON.stringify({
          source_tool: "n8n",
          event_type: "x.y",
          payload: "text",
        }),
        auth,
      ),
      status: 400,
      error: "payload_must_be_object",
    },
    {
      scenario: "abnormal-processing-status",
      request: extRequest(
        JSON.stringify({
          source_tool: "n8n",
          event_type: "x.y",
          processing_status: "weird",
        }),
        auth,
      ),
      status: 400,
      error: "invalid_processing_status",
    },
    {
      scenario: "abnormal-method",
      request: new Request(EXT_URL, { method: "GET", headers: auth }),
      status: 405,
      error: "method_not_allowed",
    },
  ];

  for (const c of cases) {
    const context = `external-ai-webhook ${c.scenario}`;
    const res = await invoke(
      "external-ai-webhook",
      c.scenario,
      handler,
      c.request,
    );
    assertEquals(res.status, c.status, context);
    assertClientErrorStatus(res, context);
    assertEquals((await assertStructuredError(res, context)).error, c.error);
  }
});

Deno.test("ef-verification external-ai-webhook: backend failures are contained as masked 502, not 500 or uncaught", async () => {
  const lookupFailHandler = createExternalAiWebhookHandler(
    await buildExtDeps({
      lookupCredentialByHash: () =>
        Promise.reject(new Error(`lookup exploded ${EXT_GHP_SAMPLE}`)),
    }),
  );
  const lookupRes = await invoke(
    "external-ai-webhook",
    "500-suppression-lookup",
    lookupFailHandler,
    extRequest(EXT_VALID_BODY, { "X-Webhook-Api-Key": EXT_CREDENTIAL }),
  );
  assertEquals(lookupRes.status, 502);
  const lookupBody = await assertStructuredError(
    lookupRes,
    "external-ai-webhook 500-suppression-lookup",
  );
  assertEquals(lookupBody.error, "auth_backend_error");
  assertNotMatch(
    JSON.stringify(lookupBody),
    /samplevalue123456/,
    "external-ai-webhook 500-suppression-lookup: error must mask secrets",
  );

  const insertFailHandler = createExternalAiWebhookHandler(
    await buildExtDeps({
      insertEvent: () =>
        Promise.reject(new Error(`insert exploded ${EXT_GHP_SAMPLE}`)),
    }),
  );
  const insertRes = await invoke(
    "external-ai-webhook",
    "500-suppression-insert",
    insertFailHandler,
    extRequest(EXT_VALID_BODY, { "X-Webhook-Api-Key": EXT_CREDENTIAL }),
  );
  assertEquals(insertRes.status, 502);
  const insertBody = await assertStructuredError(
    insertRes,
    "external-ai-webhook 500-suppression-insert",
  );
  assertEquals(insertBody.error, "webhook_persist_failed");
  assertNotMatch(
    JSON.stringify(insertBody),
    /samplevalue123456/,
    "external-ai-webhook 500-suppression-insert: error must mask secrets",
  );
});

// ---------------------------------------------------------------------------
// rlhf-feedback-webhook
// ---------------------------------------------------------------------------

const RLHF_URL =
  "https://example.supabase.co/functions/v1/rlhf-feedback-webhook";
const RLHF_GHP_SAMPLE = ["ghp", "1234567890abcdef"].join("_");
const RLHF_ADMIN_HEADERS = { Authorization: "Bearer srv-key-stub" };

function buildRlhfDeps(
  overrides: Partial<RlhfWebhookDependencies> = {},
): RlhfWebhookDependencies {
  const sampleRecord: RlhfFeedbackRecord = {
    id: "fb-1",
    user_id: "user-1",
    action_name: "weekly_digest",
    model_id: "gemini-2.5-pro",
    prompt_text: "Summarize bills please",
    ai_output: "stub output",
    rating_status: "bad",
    user_comment: "Output included an incorrect total",
    dispatch_status: "pending",
    github_issue_number: null,
    github_issue_url: null,
    created_at: "2026-11-24T16:30:00Z",
  };
  return {
    env: {
      supabaseUrl: "https://example.supabase.co",
      adminRoleCredential: "srv-key-stub",
      webhookHmacCred: "whsec-test-stub",
      internalHmacCred: "whsec-test-stub",
      githubPatCred: "ghp-mock-stub-val",
      githubRepo: "kanta13jp1/my_web_app",
    },
    verifyJwtUser: (jwtInput: string) =>
      Promise.resolve(
        jwtInput === "user-1-jwt" ? { id: "user-1", isAdmin: false } : null,
      ),
    fetchFeedbackById: (id: string) =>
      Promise.resolve(id === "fb-1" ? sampleRecord : null),
    claimFeedbackDispatch: () => Promise.resolve(true),
    updateFeedbackDispatch: () => Promise.resolve(),
    findExistingOpenIssue: () => Promise.resolve(null),
    createGitHubIssue: (_repo, draft) =>
      Promise.resolve({
        number: 777,
        html_url: "https://github.com/kanta13jp1/my_web_app/issues/777",
        title: draft.title,
      }),
    ...overrides,
  };
}

function rlhfRequest(
  body: string,
  headers: Record<string, string> = {},
): Request {
  return new Request(RLHF_URL, {
    method: "POST",
    headers: { "Content-Type": "application/json", ...headers },
    body,
  });
}

Deno.test("ef-verification rlhf-feedback-webhook: happy path dispatches a bad-rating issue", async () => {
  const handler = createRlhfFeedbackHandler(buildRlhfDeps());
  const res = await invoke(
    "rlhf-feedback-webhook",
    "happy",
    handler,
    rlhfRequest(JSON.stringify({ feedback_id: "fb-1" }), RLHF_ADMIN_HEADERS),
  );
  assertEquals(res.status, 200);
  assertCorsOrigin(res, "rlhf-feedback-webhook happy");
  const { body } = await readJsonBody(res, "rlhf-feedback-webhook happy");
  assertEquals(body.ok, true);
  assertEquals(body.issue_number, 777);
});

Deno.test("ef-verification rlhf-feedback-webhook: CORS preflight is answered without auth", async () => {
  const handler = createRlhfFeedbackHandler(buildRlhfDeps());
  const res = await invoke(
    "rlhf-feedback-webhook",
    "cors",
    handler,
    new Request(RLHF_URL, { method: "OPTIONS" }),
  );
  assertEquals(res.status, 200);
  assertCorsOrigin(res, "rlhf-feedback-webhook cors");
});

Deno.test("ef-verification rlhf-feedback-webhook: missing, invalid JWT and bad signature fail closed with 401", async () => {
  const handler = createRlhfFeedbackHandler(buildRlhfDeps());
  const payload = JSON.stringify({ feedback_id: "fb-1" });

  const missing = await invoke(
    "rlhf-feedback-webhook",
    "auth-missing",
    handler,
    rlhfRequest(payload),
  );
  assertEquals(missing.status, 401);
  assertClientErrorStatus(missing, "rlhf-feedback-webhook auth-missing");
  await assertStructuredError(missing, "rlhf-feedback-webhook auth-missing");

  const badJwt = await invoke(
    "rlhf-feedback-webhook",
    "auth-invalid-jwt",
    handler,
    rlhfRequest(payload, { Authorization: "Bearer bad-jwt" }),
  );
  assertEquals(badJwt.status, 401);
  assertEquals(
    (await assertStructuredError(
      badJwt,
      "rlhf-feedback-webhook auth-invalid-jwt",
    )).error,
    "unauthorized",
  );

  const badSig = await invoke(
    "rlhf-feedback-webhook",
    "auth-invalid-signature",
    handler,
    rlhfRequest(payload, { "x-webhook-signature": "deadbeef" }),
  );
  assertEquals(badSig.status, 401);
  assertEquals(
    (await assertStructuredError(
      badSig,
      "rlhf-feedback-webhook auth-invalid-signature",
    )).error,
    "invalid_webhook_signature",
  );
});

Deno.test("ef-verification rlhf-feedback-webhook: abnormal inputs are detected as 4xx, never 500", async () => {
  const handler = createRlhfFeedbackHandler(buildRlhfDeps());

  const malformed = await invoke(
    "rlhf-feedback-webhook",
    "abnormal-json",
    handler,
    rlhfRequest("{oops", RLHF_ADMIN_HEADERS),
  );
  assertEquals(malformed.status, 400);
  assertClientErrorStatus(malformed, "rlhf-feedback-webhook abnormal-json");
  assertEquals(
    (await assertStructuredError(
      malformed,
      "rlhf-feedback-webhook abnormal-json",
    )).error,
    "invalid_json",
  );

  const arrayBody = await invoke(
    "rlhf-feedback-webhook",
    "abnormal-json-array",
    handler,
    rlhfRequest("[]", RLHF_ADMIN_HEADERS),
  );
  assertEquals(arrayBody.status, 400);
  assertClientErrorStatus(
    arrayBody,
    "rlhf-feedback-webhook abnormal-json-array",
  );

  const wrongMethod = await invoke(
    "rlhf-feedback-webhook",
    "abnormal-method",
    handler,
    new Request(RLHF_URL, { method: "GET" }),
  );
  assertEquals(wrongMethod.status, 405);
  assertClientErrorStatus(wrongMethod, "rlhf-feedback-webhook abnormal-method");

  const notFound = await invoke(
    "rlhf-feedback-webhook",
    "abnormal-unknown-feedback",
    handler,
    rlhfRequest(JSON.stringify({ feedback_id: "fb-unknown" }), {
      Authorization: "Bearer user-1-jwt",
    }),
  );
  assertEquals(notFound.status, 404);
  assertClientErrorStatus(
    notFound,
    "rlhf-feedback-webhook abnormal-unknown-feedback",
  );
  assertEquals(
    (await assertStructuredError(
      notFound,
      "rlhf-feedback-webhook abnormal-unknown-feedback",
    )).error,
    "feedback_not_found",
  );
});

Deno.test("ef-verification rlhf-feedback-webhook: GitHub dispatch failure is contained as a redacted 502, not 500 or uncaught", async () => {
  const handler = createRlhfFeedbackHandler(
    buildRlhfDeps({
      createGitHubIssue: () =>
        Promise.reject(
          new Error(`github dispatch exploded ${RLHF_GHP_SAMPLE}`),
        ),
    }),
  );
  const res = await invoke(
    "rlhf-feedback-webhook",
    "500-suppression-dispatch",
    handler,
    rlhfRequest(JSON.stringify({ feedback_id: "fb-1" }), RLHF_ADMIN_HEADERS),
  );
  assertEquals(res.status, 502);
  const { text, body } = await readJsonBody(
    res,
    "rlhf-feedback-webhook 500-suppression-dispatch",
  );
  assertEquals(body.error, "github_dispatch_failed");
  assertNotMatch(
    text,
    /1234567890abcdef/,
    "rlhf-feedback-webhook 500-suppression-dispatch: error must redact secrets",
  );
});

// ---------------------------------------------------------------------------
// did-mcp-proxy
// ---------------------------------------------------------------------------

const DID_URL = "https://example.supabase.co/functions/v1/did-mcp-proxy";
const DID_AUTH_OK: DidMcpProxyDeps["authenticate"] = () =>
  Promise.resolve({ authorized: true, isServiceRole: false, userId: "user-1" });

function didRequest(body: string, method = "POST"): Request {
  return new Request(DID_URL, {
    method,
    headers: { "Content-Type": "application/json" },
    body: method === "POST" ? body : undefined,
  });
}

function didRpc(method: string, params?: Record<string, unknown>): string {
  return JSON.stringify({ jsonrpc: "2.0", id: 1, method, params });
}

Deno.test("ef-verification did-mcp-proxy: happy path answers initialize and tools/list", async () => {
  const handler = createDidMcpProxyHandler({ authenticate: DID_AUTH_OK });

  const initRes = await invoke(
    "did-mcp-proxy",
    "happy-initialize",
    handler,
    didRequest(didRpc("initialize")),
  );
  assertEquals(initRes.status, 200);
  assertCorsOrigin(initRes, "did-mcp-proxy happy-initialize");
  const init = await readJsonBody(initRes, "did-mcp-proxy happy-initialize");
  const initResult = init.body.result as Record<string, unknown>;
  const serverInfo = initResult.serverInfo as Record<string, unknown>;
  assertEquals(serverInfo.name, "jibun-did-mcp-proxy");

  const listRes = await invoke(
    "did-mcp-proxy",
    "happy-tools-list",
    handler,
    didRequest(didRpc("tools/list")),
  );
  assertEquals(listRes.status, 200);
  const list = await readJsonBody(listRes, "did-mcp-proxy happy-tools-list");
  const listResult = list.body.result as Record<string, unknown>;
  assert(
    Array.isArray(listResult.tools) && listResult.tools.length > 0,
    "did-mcp-proxy happy-tools-list: tools must be a non-empty array",
  );
});

Deno.test("ef-verification did-mcp-proxy: CORS preflight is answered before auth", async () => {
  const handler = createDidMcpProxyHandler({
    authenticate: () =>
      Promise.resolve({
        authorized: false,
        isServiceRole: false,
        userId: null,
        reason: "missing_bearer_token",
      }),
  });
  const res = await invoke(
    "did-mcp-proxy",
    "cors",
    handler,
    new Request(DID_URL, { method: "OPTIONS" }),
  );
  assertEquals(res.status, 200);
  assertCorsOrigin(res, "did-mcp-proxy cors");
});

Deno.test("ef-verification did-mcp-proxy: unauthenticated requests fail closed with 401", async () => {
  const handler = createDidMcpProxyHandler({
    authenticate: () =>
      Promise.resolve({
        authorized: false,
        isServiceRole: false,
        userId: null,
        reason: "missing_bearer_token",
      }),
  });
  const res = await invoke(
    "did-mcp-proxy",
    "auth-missing",
    handler,
    didRequest(didRpc("tools/list")),
  );
  assertEquals(res.status, 401);
  assertClientErrorStatus(res, "did-mcp-proxy auth-missing");
  assertEquals(
    (await assertStructuredError(res, "did-mcp-proxy auth-missing")).error,
    "unauthorized",
  );
});

Deno.test("ef-verification did-mcp-proxy: abnormal inputs are detected as 4xx, never 500", async () => {
  const handler = createDidMcpProxyHandler({ authenticate: DID_AUTH_OK });

  const malformed = await invoke(
    "did-mcp-proxy",
    "abnormal-json",
    handler,
    didRequest("not-json"),
  );
  assertEquals(malformed.status, 400);
  assertClientErrorStatus(malformed, "did-mcp-proxy abnormal-json");
  assertEquals(
    (await assertStructuredError(malformed, "did-mcp-proxy abnormal-json"))
      .error,
    "invalid_json_body",
  );

  const unknownMethod = await invoke(
    "did-mcp-proxy",
    "abnormal-method-name",
    handler,
    didRequest(didRpc("resources/list")),
  );
  assertEquals(unknownMethod.status, 400);
  assertClientErrorStatus(unknownMethod, "did-mcp-proxy abnormal-method-name");
  const unknownMethodBody = (await readJsonBody(
    unknownMethod,
    "did-mcp-proxy abnormal-method-name",
  )).body;
  assertEquals(
    (unknownMethodBody.error as Record<string, unknown>).code,
    -32601,
  );

  const unknownTool = await invoke(
    "did-mcp-proxy",
    "abnormal-unknown-tool",
    handler,
    didRequest(didRpc("tools/call", { name: "nope_tool", arguments: {} })),
  );
  assertEquals(unknownTool.status, 400);
  assertClientErrorStatus(unknownTool, "did-mcp-proxy abnormal-unknown-tool");
  const unknownToolBody = (await readJsonBody(
    unknownTool,
    "did-mcp-proxy abnormal-unknown-tool",
  )).body;
  assertEquals((unknownToolBody.error as Record<string, unknown>).code, -32602);

  const wrongMethod = await invoke(
    "did-mcp-proxy",
    "abnormal-method",
    handler,
    didRequest("", "GET"),
  );
  assertEquals(wrongMethod.status, 405);
  assertClientErrorStatus(wrongMethod, "did-mcp-proxy abnormal-method");
});

Deno.test("ef-verification did-mcp-proxy: dashboard and alert backend failures are contained as structured errors, not uncaught exceptions", async () => {
  const handler = createDidMcpProxyHandler({
    authenticate: DID_AUTH_OK,
    listDashboard: () => Promise.reject(new Error("dashboard query exploded")),
    acknowledgeAlert: () => Promise.reject(new Error("alert update exploded")),
  });

  const dashboardRes = await invoke(
    "did-mcp-proxy",
    "500-suppression-dashboard",
    handler,
    didRequest(JSON.stringify({ action: "list_events" })),
  );
  assertEquals(dashboardRes.status, 500);
  assertEquals(
    (await assertStructuredError(
      dashboardRes,
      "did-mcp-proxy 500-suppression-dashboard",
    )).error,
    "dashboard_query_failed",
  );

  const alertRes = await invoke(
    "did-mcp-proxy",
    "500-suppression-alert",
    handler,
    didRequest(JSON.stringify({ action: "acknowledge_alert", alert_id: "a1" })),
  );
  assertEquals(alertRes.status, 500);
  assertEquals(
    (await assertStructuredError(
      alertRes,
      "did-mcp-proxy 500-suppression-alert",
    ))
      .error,
    "alert_acknowledge_failed",
  );
});
