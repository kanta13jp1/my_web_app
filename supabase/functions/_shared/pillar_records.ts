// 生活系柱 実施記録 (pillar_daily_records) 読み取り共通コア。
// Dart 側 lib/models/pillar_records_models.dart と SQL ビュー
// pillar_status_daily と同一規則: status は done / not_done / null(未報告)。
// 未報告を未実施と混同しない。外部依存なし (REST/MCP 両 EF から共用)。

export type PillarStatus = "done" | "not_done" | null;

export interface PillarItemDef {
  item_key: string;
  pillar_no: number | null;
}

export const PILLAR_ITEMS: readonly PillarItemDef[] = [
  { item_key: "floor_zero", pillar_no: 99 },
  { item_key: "unknown_bag", pillar_no: 99 },
  { item_key: "housework", pillar_no: 19 },
  { item_key: "no_smoking", pillar_no: 28 },
  { item_key: "debt", pillar_no: 29 },
  { item_key: "spending", pillar_no: 36 },
  { item_key: "guitar", pillar_no: 37 },
  { item_key: "sleep_health", pillar_no: 67 },
  { item_key: "time_use", pillar_no: null },
] as const;

export const LIFE_PILLAR_NUMBERS: readonly number[] = [
  19, 28, 29, 36, 37, 67, 99, 100,
];

// 柱 -> 判定項目。副対応: floor_zero / housework は第100柱にも使う。
export const PILLAR_ITEM_KEYS: Readonly<Record<number, readonly string[]>> = {
  19: ["housework"],
  28: ["no_smoking"],
  29: ["debt"],
  36: ["spending"],
  37: ["guitar"],
  67: ["sleep_health"],
  99: ["floor_zero", "unknown_bag"],
  100: ["floor_zero", "housework"],
};

export interface PillarRow {
  record_date: string;
  item_key: string;
  status: unknown;
  detail?: unknown;
  note?: unknown;
  source?: unknown;
  reported_at?: unknown;
  updated_at?: unknown;
}

export function normalizeStatus(value: unknown): PillarStatus {
  return value === "done" || value === "not_done" ? value : null;
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

/** YYYY-MM-DD として実在する日付か。未来日判定は呼び出し側。 */
export function isValidDateKey(value: string): boolean {
  if (!DATE_RE.test(value)) return false;
  const d = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) &&
    d.toISOString().slice(0, 10) === value;
}

export function addDays(dateKey: string, days: number): string {
  const d = new Date(`${dateKey}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

/** JST の当日 (YYYY-MM-DD)。 */
export function todayJst(now: Date = new Date()): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Tokyo",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);
}

export type RangeResult =
  | { ok: true; from: string; to: string }
  | { ok: false; error: string };

/** date 単日 / from+to 期間 (最大31日) / 省略時当日。未来日は不可。 */
export function parseDateRange(
  params: URLSearchParams,
  today: string,
): RangeResult {
  const date = params.get("date");
  const from = params.get("from");
  const to = params.get("to");
  let start: string;
  let end: string;
  if (date !== null) {
    if (from !== null || to !== null) return { ok: false, error: "invalid_date" };
    start = end = date;
  } else if (from !== null || to !== null) {
    if (from === null || to === null) return { ok: false, error: "invalid_date" };
    start = from;
    end = to;
  } else {
    start = end = today;
  }
  if (!isValidDateKey(start) || !isValidDateKey(end)) {
    return { ok: false, error: "invalid_date" };
  }
  if (start > end) return { ok: false, error: "invalid_date" };
  if (end > today) return { ok: false, error: "invalid_date" };
  // 最大31日 (両端含む)
  if (addDays(start, 30) < end) return { ok: false, error: "range_too_large" };
  return { ok: true, from: start, to: end };
}

export function pillarStatusFor(
  pillarNo: number,
  statusByItemKey: Readonly<Record<string, PillarStatus>>,
): PillarStatus {
  let hasNotDone = false;
  for (const key of PILLAR_ITEM_KEYS[pillarNo] ?? []) {
    const s = statusByItemKey[key] ?? null;
    if (s === "done") return "done";
    if (s === "not_done") hasNotDone = true;
  }
  return hasNotDone ? "not_done" : null;
}

export interface SmokingStreak {
  days: number;
  last_reported_date: string | null;
}

/**
 * 禁煙連続日数。Dart computeSmokingStreak と同一規則:
 * 最終報告日まで遡り、not_done なら0、未報告日で連続を切る。
 */
export function computeSmokingStreak(
  statusByDate: Readonly<Record<string, PillarStatus>>,
  today: string,
): SmokingStreak {
  let cursor = today;
  let lastReported: string | null = null;
  for (let i = 0; i < 366; i++) {
    if ((statusByDate[cursor] ?? null) !== null) {
      lastReported = cursor;
      break;
    }
    cursor = addDays(cursor, -1);
  }
  if (lastReported === null) return { days: 0, last_reported_date: null };
  if (statusByDate[lastReported] !== "done") {
    return { days: 0, last_reported_date: lastReported };
  }
  let days = 0;
  let day = lastReported;
  while (statusByDate[day] === "done") {
    days += 1;
    day = addDays(day, -1);
  }
  return { days, last_reported_date: lastReported };
}

export interface DayResponse {
  record_date: string;
  items: Array<Record<string, unknown>>;
  pillars: Array<{ pillar_no: number; status: PillarStatus }>;
  missing_item_keys: string[];
}

/** 1日分を9項目 spine 展開する。行が無い項目は status:null で必ず返す。 */
export function buildDayResponse(
  recordDate: string,
  rows: readonly PillarRow[],
): DayResponse {
  const byKey = new Map<string, PillarRow>();
  for (const row of rows) {
    if (row.record_date === recordDate) byKey.set(row.item_key, row);
  }
  const statusByItemKey: Record<string, PillarStatus> = {};
  const items = PILLAR_ITEMS.map((def) => {
    const row = byKey.get(def.item_key);
    const status = normalizeStatus(row?.status);
    statusByItemKey[def.item_key] = status;
    return {
      item_key: def.item_key,
      pillar_no: def.pillar_no,
      status,
      detail: row && typeof row.detail === "object" && row.detail !== null &&
          !Array.isArray(row.detail)
        ? row.detail
        : {},
      note: typeof row?.note === "string" ? row.note : null,
      source: typeof row?.source === "string" ? row.source : null,
      reported_at: typeof row?.reported_at === "string"
        ? row.reported_at
        : null,
      updated_at: typeof row?.updated_at === "string" ? row.updated_at : null,
    };
  });
  return {
    record_date: recordDate,
    items,
    pillars: LIFE_PILLAR_NUMBERS.map((pillar_no) => ({
      pillar_no,
      status: pillarStatusFor(pillar_no, statusByItemKey),
    })),
    missing_item_keys: PILLAR_ITEMS
      .filter((def) => statusByItemKey[def.item_key] === null)
      .map((def) => def.item_key),
  };
}

/** 定数時間比較 (decision-events の constantTimeEqual 踏襲)。 */
export function constantTimeEqual(left: string, right: string): boolean {
  const encoder = new TextEncoder();
  const a = encoder.encode(left);
  const b = encoder.encode(right);
  let mismatch = a.length ^ b.length;
  const length = Math.max(a.length, b.length);
  for (let i = 0; i < length; i++) mismatch |= (a[i] ?? 0) ^ (b[i] ?? 0);
  return mismatch === 0;
}

export async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(text),
  );
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/**
 * Authorization: Bearer <token> を、Secrets に置いた SHA-256 ハッシュと照合。
 * ハッシュ未設定は "unconfigured" (呼び出し側で503)。
 */
export async function verifyBearerToken(
  authorization: string | null,
  expectedSha256: string,
): Promise<"ok" | "unauthorized" | "unconfigured"> {
  if (!/^[0-9a-f]{64}$/.test(expectedSha256)) return "unconfigured";
  const match = /^Bearer (.+)$/.exec(authorization ?? "");
  if (!match) return "unauthorized";
  const actual = await sha256Hex(match[1]);
  return constantTimeEqual(actual, expectedSha256) ? "ok" : "unauthorized";
}
