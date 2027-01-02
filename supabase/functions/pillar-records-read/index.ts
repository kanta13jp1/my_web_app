// pillar-records-read: Muse 用 REST 読み取り専用 Edge Function。
// 認証: Authorization: Bearer <read-token> (Secrets には SHA-256 のみ)。
// user_id は Secrets 固定。リクエストから受け付けない。
// 書き込み経路なし。CORS なし (ブラウザから呼ばない)。
import { createClient } from "npm:@supabase/supabase-js@2.105.1";
import {
  addDays,
  buildDayResponse,
  computeSmokingStreak,
  normalizeStatus,
  parseDateRange,
  type PillarRow,
  type PillarStatus,
  todayJst,
  verifyBearerToken,
} from "../_shared/pillar_records.ts";

const JSON_HEADERS = { "content-type": "application/json; charset=utf-8" };

export interface ReadEnv {
  supabaseUrl: string;
  serviceRoleKey: string;
  tokenSha256: string; // PILLAR_READ_TOKEN_CLAUDE_SHA256
  userId: string; // PILLAR_RECORDS_USER_ID
}

/** DB 読み取りの注入点 (テストでモック差し替え)。 */
export type FetchRows = (
  from: string,
  to: string,
  itemKey?: string,
) => Promise<PillarRow[]>;

function json(status: number, value: unknown): Response {
  return new Response(JSON.stringify(value), { status, headers: JSON_HEADERS });
}

export function createHandler(env: ReadEnv, fetchRows: FetchRows) {
  return async (request: Request): Promise<Response> => {
    if (request.method !== "GET") {
      return json(405, { error: "method_not_allowed" });
    }
    if (!env.supabaseUrl || !env.serviceRoleKey || !env.userId) {
      return json(503, { error: "service_unavailable" });
    }
    const auth = await verifyBearerToken(
      request.headers.get("authorization"),
      env.tokenSha256,
    );
    if (auth === "unconfigured") {
      return json(503, { error: "service_unavailable" });
    }
    if (auth !== "ok") return json(401, { error: "unauthorized" });

    const today = todayJst();
    const range = parseDateRange(new URL(request.url).searchParams, today);
    if (!range.ok) return json(400, { error: range.error });

    let rows: PillarRow[];
    let smokingRows: PillarRow[];
    try {
      rows = await fetchRows(range.from, range.to);
      // 禁煙連続は当日以前366日・1項目のみ
      smokingRows = await fetchRows(addDays(today, -365), today, "no_smoking");
    } catch {
      // DB エラー詳細は出さない
      return json(502, { error: "upstream_error" });
    }

    const statusByDate: Record<string, PillarStatus> = {};
    for (const row of smokingRows) {
      statusByDate[row.record_date] = normalizeStatus(row.status);
    }
    const smoking_streak = computeSmokingStreak(statusByDate, today);

    if (range.from === range.to) {
      return json(200, {
        ...buildDayResponse(range.from, rows),
        smoking_streak,
      });
    }
    const days = [];
    for (let d = range.from; d <= range.to; d = addDays(d, 1)) {
      days.push(buildDayResponse(d, rows));
    }
    return json(200, { from: range.from, to: range.to, days, smoking_streak });
  };
}

function envFromDeno(): ReadEnv {
  return {
    supabaseUrl: Deno.env.get("SUPABASE_URL") ?? "",
    serviceRoleKey: Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    tokenSha256: Deno.env.get("PILLAR_READ_TOKEN_CLAUDE_SHA256") ?? "",
    userId: Deno.env.get("PILLAR_RECORDS_USER_ID") ?? "",
  };
}

if (import.meta.main) {
  const env = envFromDeno();
  const supabase = createClient(env.supabaseUrl, env.serviceRoleKey);
  const fetchRows: FetchRows = async (from, to, itemKey) => {
    let query = supabase
      .from("pillar_daily_records")
      .select(
        "record_date,item_key,status,detail,note,source,reported_at,updated_at",
      )
      .eq("user_id", env.userId)
      .gte("record_date", from)
      .lte("record_date", to);
    if (itemKey) query = query.eq("item_key", itemKey);
    const { data, error } = await query;
    if (error) throw error;
    return (data ?? []) as PillarRow[];
  };
  Deno.serve(createHandler(env, fetchRows));
}
