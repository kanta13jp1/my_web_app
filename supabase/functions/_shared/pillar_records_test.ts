import {
  buildDayResponse,
  computeSmokingStreak,
  parseDateRange,
  sha256Hex,
  verifyBearerToken,
} from "./pillar_records.ts";

function assert(cond: boolean, msg: string) {
  if (!cond) throw new Error(msg);
}
function eq(actual: unknown, expected: unknown, msg: string) {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  if (a !== e) throw new Error(`${msg}: ${a} !== ${e}`);
}

Deno.test("spine: 行ゼロでも9項目 status:null、missing 9件", () => {
  const day = buildDayResponse("2026-12-27", []);
  eq(day.items.length, 9, "items");
  assert(day.items.every((i) => i.status === null), "all null");
  eq(day.missing_item_keys.length, 9, "missing");
  eq(day.pillars.length, 8, "pillars");
  assert(day.pillars.every((p) => p.status === null), "pillars null");
});

Deno.test("柱集計: done優先/副対応/time_use無影響", () => {
  const day = buildDayResponse("2026-12-27", [
    { record_date: "2026-12-27", item_key: "floor_zero", status: "done" },
    { record_date: "2026-12-27", item_key: "unknown_bag", status: "not_done" },
    { record_date: "2026-12-27", item_key: "time_use", status: "done" },
  ]);
  const byNo = Object.fromEntries(day.pillars.map((p) => [p.pillar_no, p.status]));
  eq(byNo[99], "done", "99 done優先");
  eq(byNo[100], "done", "100 副対応 floor_zero");
  eq(byNo[19], null, "19 未報告");
  eq(day.missing_item_keys.includes("floor_zero"), false, "missing除外");
});

Deno.test("日付範囲: 未来/32日/不正は400系、31日ちょうど可", () => {
  const today = "2026-12-27";
  eq(parseDateRange(new URLSearchParams("date=2026-12-28"), today).ok, false, "未来");
  eq(parseDateRange(new URLSearchParams("date=2026-02-30"), today).ok, false, "実在しない");
  eq(
    parseDateRange(new URLSearchParams("from=2026-11-26&to=2026-12-27"), today),
    { ok: false, error: "range_too_large" },
    "32日",
  );
  eq(
    parseDateRange(new URLSearchParams("from=2026-11-27&to=2026-12-27"), today).ok,
    true,
    "31日",
  );
  eq(parseDateRange(new URLSearchParams(""), today), {
    ok: true,
    from: today,
    to: today,
  }, "省略=当日");
});

Deno.test("禁煙連続: 未報告日で切れる/not_doneで0/報告なし0", () => {
  eq(computeSmokingStreak({}, "2026-12-27"), {
    days: 0,
    last_reported_date: null,
  }, "報告なし");
  eq(
    computeSmokingStreak(
      { "2026-12-27": "done", "2026-12-26": "done" },
      "2026-12-27",
    ).days,
    2,
    "2日連続 (25日未報告で切れる)",
  );
  eq(
    computeSmokingStreak({ "2026-12-26": "not_done" }, "2026-12-27"),
    { days: 0, last_reported_date: "2026-12-26" },
    "not_done",
  );
});

Deno.test("トークン: 正/誤/欠落/未設定", async () => {
  const hash = await sha256Hex("test-token");
  eq(await verifyBearerToken("Bearer test-token", hash), "ok", "正");
  eq(await verifyBearerToken("Bearer wrong", hash), "unauthorized", "誤");
  eq(await verifyBearerToken(null, hash), "unauthorized", "欠落");
  eq(await verifyBearerToken("Bearer test-token", ""), "unconfigured", "未設定");
});
