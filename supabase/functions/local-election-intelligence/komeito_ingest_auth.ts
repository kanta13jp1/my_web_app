// komeito_ingest_auth.ts
//
// 案2改良版 (send-only ingest token) server-side verification for the
// Komeito PC fetcher. See ~/workspace/komeito-pc-fetch/ALTERNATIVES.md
// and IMPLEMENTATION-PLAN-TOKEN.md (decision recorded 2026-12-19).
//
// Design:
//   - The PC presents the token in the X-Ingest-Token header. The
//     request passes the Supabase gateway with the public anon key, so
//     verify_jwt is satisfied without any config change.
//   - The function stores only the token's SHA-256 hash in Edge Function
//     Secrets: KOMEITO_INGEST_TOKEN_SHA256 (hex, lowercase).
//   - Verification: SHA-256(trim(header)) compared in constant time.
//     Fail-closed: secret unset or malformed -> 503, header missing or
//     mismatched -> 401. Token-header requests never fall back to any
//     other auth path.
//   - The raw token is never stored server-side, never logged.
//   - On success the caller proceeds with the function's own
//     SERVICE_ROLE_KEY for persistence (existing store code, unchanged).
//
// Daily acceptance cap (secondary guard against approval-queue
// pollution if the token leaks): after a token verifies, the accepted
// ingest is recorded through KomeitoIngestAttemptStore and the count
// for the current JST day is capped (default 6, override with the
// KOMEITO_INGEST_DAILY_CAP secret). Because recording happens only
// after successful verification, unauthenticated traffic cannot burn
// the cap. Exceeding the cap rejects with 429 and records nothing.

export const KOMEITO_INGEST_TOKEN_HEADER = "x-ingest-token";
export const KOMEITO_INGEST_TOKEN_SHA256_ENV = "KOMEITO_INGEST_TOKEN_SHA256";
export const KOMEITO_INGEST_DAILY_CAP_ENV = "KOMEITO_INGEST_DAILY_CAP";
export const KOMEITO_INGEST_DEFAULT_DAILY_CAP = 6;

const JST_OFFSET_MS = 9 * 60 * 60 * 1000;

// Error type carrying an HTTP status. index.ts maps this to its own
// HttpError in the komeito dispatch (same pattern as requireServiceRole).
export class IngestAuthError extends Error {
  constructor(public readonly status: number, message: string) {
    super(message);
  }
}

export async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(text),
  );
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

// Constant-time comparison for equal-length hex strings. Length itself
// is not secret (a SHA-256 hex digest is always 64 chars), so the early
// length check does not leak anything useful.
export function constantTimeEqualHex(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

// Throws IngestAuthError unless the request carries a valid ingest
// token. Returns normally on success.
export async function requireKomeitoIngestToken(req: Request): Promise<void> {
  const expected = (Deno.env.get(KOMEITO_INGEST_TOKEN_SHA256_ENV) ?? "")
    .trim()
    .toLowerCase();
  if (!/^[0-9a-f]{64}$/.test(expected)) {
    // Secret unset or malformed: fail closed, do not fall back to any
    // other auth path for token-header requests.
    throw new IngestAuthError(
      503,
      "Komeito ingest token auth is not configured.",
    );
  }
  const presented = (req.headers.get(KOMEITO_INGEST_TOKEN_HEADER) ?? "")
    .trim();
  if (!presented) {
    throw new IngestAuthError(401, "Missing ingest token.");
  }
  const presentedHash = await sha256Hex(presented);
  if (!constantTimeEqualHex(presentedHash, expected)) {
    throw new IngestAuthError(401, "Invalid ingest token.");
  }
}

// True when the request intends token auth (header present). The
// dispatcher uses this to pick the auth branch for bundle requests.
export function hasKomeitoIngestToken(req: Request): boolean {
  return (req.headers.get(KOMEITO_INGEST_TOKEN_HEADER) ?? "").trim() !== "";
}

// Backing store for the daily acceptance cap. index.ts implements this
// over hub_data marker rows written with the function's service role.
export interface KomeitoIngestAttemptStore {
  countAcceptedOn(jstDate: string): Promise<number>;
  recordAccepted(jstDate: string, acceptedAtIso: string): Promise<void>;
}

// YYYY-MM-DD in Asia/Tokyo for the given instant.
export function jstDateString(now: Date): string {
  const jst = new Date(now.getTime() + JST_OFFSET_MS);
  const year = jst.getUTCFullYear();
  const month = String(jst.getUTCMonth() + 1).padStart(2, "0");
  const day = String(jst.getUTCDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

export function resolveKomeitoIngestDailyCap(): number {
  const raw = Number.parseInt(
    Deno.env.get(KOMEITO_INGEST_DAILY_CAP_ENV) ?? "",
    10,
  );
  return Number.isFinite(raw) && raw > 0
    ? raw
    : KOMEITO_INGEST_DEFAULT_DAILY_CAP;
}

// Call ONLY after requireKomeitoIngestToken() has succeeded. Counts
// today's accepted ingests; at the cap it throws IngestAuthError(429)
// and records nothing, otherwise it records this acceptance and
// returns. (Concurrent requests can race the count; this is a
// best-effort secondary guard, not a strict limiter.)
export async function enforceKomeitoIngestDailyCap(
  store: KomeitoIngestAttemptStore,
  now: Date,
): Promise<void> {
  const cap = resolveKomeitoIngestDailyCap();
  const jstDate = jstDateString(now);
  const accepted = await store.countAcceptedOn(jstDate);
  if (accepted >= cap) {
    throw new IngestAuthError(
      429,
      "Komeito ingest daily acceptance cap reached.",
    );
  }
  await store.recordAccepted(jstDate, now.toISOString());
}
