// komeito_ingest_auth_test.ts
// Unit tests for the 案2改良版 (send-only ingest token) verification
// module and its daily acceptance cap.
import {
  assert,
  assertEquals,
  assertRejects,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  constantTimeEqualHex,
  enforceKomeitoIngestDailyCap,
  hasKomeitoIngestToken,
  IngestAuthError,
  type KomeitoIngestAttemptStore,
  jstDateString,
  requireKomeitoIngestToken,
  resolveKomeitoIngestDailyCap,
  sha256Hex,
} from "./komeito_ingest_auth.ts";

const TOKEN = "test-token-value-not-a-real-secret";
const TOKEN_SHA256 =
  "63874fc767b9e92d6160b3d938b56284fce019a2fe0129dcf60f818a7e296cc3";
// sha256("test-token-value-not-a-real-secret"), computed 2026-12-19.

function reqWithToken(token: string | null): Request {
  const headers = new Headers({ "Content-Type": "application/json" });
  if (token !== null) headers.set("X-Ingest-Token", token);
  return new Request(
    "https://example.invalid/functions/v1/local-election-intelligence",
    {
      method: "POST",
      headers,
      body: "{}",
    },
  );
}

class FakeAttemptStore implements KomeitoIngestAttemptStore {
  readonly records: { jstDate: string; acceptedAtIso: string }[] = [];
  countAcceptedOn(jstDate: string): Promise<number> {
    return Promise.resolve(
      this.records.filter((r) => r.jstDate === jstDate).length,
    );
  }
  recordAccepted(jstDate: string, acceptedAtIso: string): Promise<void> {
    this.records.push({ jstDate, acceptedAtIso });
    return Promise.resolve();
  }
}

Deno.test("sha256Hex matches the recorded digest", async () => {
  assertEquals(await sha256Hex(TOKEN), TOKEN_SHA256);
});

Deno.test("constantTimeEqualHex basics", () => {
  assert(constantTimeEqualHex("ab", "ab"), "equal");
  assert(!constantTimeEqualHex("ab", "ac"), "last char differs");
  assert(!constantTimeEqualHex("ab", "abc"), "length differs");
});

Deno.test("valid token passes", async () => {
  Deno.env.set("KOMEITO_INGEST_TOKEN_SHA256", TOKEN_SHA256);
  await requireKomeitoIngestToken(reqWithToken(TOKEN));
  // Surrounding whitespace in the header value is trimmed.
  await requireKomeitoIngestToken(reqWithToken(`  ${TOKEN} `));
});

Deno.test("wrong or missing token is 401", async () => {
  Deno.env.set("KOMEITO_INGEST_TOKEN_SHA256", TOKEN_SHA256);
  for (const bad of ["wrong-token", null]) {
    const err = await assertRejects(
      () => requireKomeitoIngestToken(reqWithToken(bad)),
      IngestAuthError,
    );
    assertEquals(err.status, 401);
  }
});

Deno.test("unconfigured or malformed secret is 503 (fail-closed)", async () => {
  Deno.env.delete("KOMEITO_INGEST_TOKEN_SHA256");
  const unsetErr = await assertRejects(
    () => requireKomeitoIngestToken(reqWithToken(TOKEN)),
    IngestAuthError,
  );
  assertEquals(unsetErr.status, 503);

  Deno.env.set("KOMEITO_INGEST_TOKEN_SHA256", "not-a-hex-digest");
  const malformedErr = await assertRejects(
    () => requireKomeitoIngestToken(reqWithToken(TOKEN)),
    IngestAuthError,
  );
  assertEquals(malformedErr.status, 503);
});

Deno.test("hasKomeitoIngestToken detects the header", () => {
  assert(hasKomeitoIngestToken(reqWithToken(TOKEN)), "present");
  assert(!hasKomeitoIngestToken(reqWithToken(null)), "absent");
  assert(!hasKomeitoIngestToken(reqWithToken("   ")), "blank is absent");
});

Deno.test("jstDateString rolls over at JST midnight", () => {
  // 2026-12-19T14:59:59Z is 23:59:59 JST on the 19th.
  assertEquals(jstDateString(new Date("2026-12-19T14:59:59Z")), "2026-12-19");
  // 2026-12-19T15:00:00Z is 00:00:00 JST on the 20th.
  assertEquals(jstDateString(new Date("2026-12-19T15:00:00Z")), "2026-12-20");
});

Deno.test("resolveKomeitoIngestDailyCap defaults and overrides", () => {
  Deno.env.delete("KOMEITO_INGEST_DAILY_CAP");
  assertEquals(resolveKomeitoIngestDailyCap(), 6);
  Deno.env.set("KOMEITO_INGEST_DAILY_CAP", "3");
  assertEquals(resolveKomeitoIngestDailyCap(), 3);
  Deno.env.set("KOMEITO_INGEST_DAILY_CAP", "0");
  assertEquals(resolveKomeitoIngestDailyCap(), 6);
  Deno.env.set("KOMEITO_INGEST_DAILY_CAP", "abc");
  assertEquals(resolveKomeitoIngestDailyCap(), 6);
  Deno.env.delete("KOMEITO_INGEST_DAILY_CAP");
});

Deno.test("daily cap records acceptances and rejects at the cap", async () => {
  Deno.env.set("KOMEITO_INGEST_DAILY_CAP", "2");
  const store = new FakeAttemptStore();
  const now = new Date("2026-12-19T01:00:00Z"); // 10:00 JST
  await enforceKomeitoIngestDailyCap(store, now);
  await enforceKomeitoIngestDailyCap(store, now);
  assertEquals(store.records.length, 2);
  const err = await assertRejects(
    () => enforceKomeitoIngestDailyCap(store, now),
    IngestAuthError,
  );
  assertEquals(err.status, 429);
  // A rejected attempt must not consume the cap.
  assertEquals(store.records.length, 2);
  Deno.env.delete("KOMEITO_INGEST_DAILY_CAP");
});

Deno.test("daily cap counts only the current JST day", async () => {
  Deno.env.set("KOMEITO_INGEST_DAILY_CAP", "1");
  const store = new FakeAttemptStore();
  await enforceKomeitoIngestDailyCap(store, new Date("2026-12-19T01:00:00Z"));
  // Next JST day: the cap is fresh again.
  await enforceKomeitoIngestDailyCap(store, new Date("2026-12-19T16:00:00Z"));
  assertEquals(store.records.length, 2);
  assertEquals(store.records[0].jstDate, "2026-12-19");
  assertEquals(store.records[1].jstDate, "2026-12-20");
  Deno.env.delete("KOMEITO_INGEST_DAILY_CAP");
});
