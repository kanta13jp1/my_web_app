import { sha256Hex } from "../_shared/pillar_records.ts";
import { createHandler, type ReadEnv } from "./index.ts";

function assert(cond: boolean, msg: string) {
  if (!cond) throw new Error(msg);
}

async function makeHandler() {
  const env: ReadEnv = {
    supabaseUrl: "https://example.supabase.co",
    serviceRoleKey: "service-role-dummy",
    tokenSha256: await sha256Hex("test-token"),
    userId: "00000000-0000-4000-8000-000000000000",
  };
  return createHandler(env, (from, _to, itemKey) => {
    if (itemKey === "no_smoking") return Promise.resolve([]);
    return Promise.resolve([{
      record_date: from,
      item_key: "floor_zero",
      status: "done",
      detail: {},
      note: null,
      source: "app",
      reported_at: "2026-12-27T12:00:00+09:00",
      updated_at: "2026-12-27T12:00:00+09:00",
    }]);
  });
}

Deno.test("認証なし401 / 誤トークン401 / POST 405", async () => {
  const handler = await makeHandler();
  const url = "https://example/functions/v1/pillar-records-read";
  assert((await handler(new Request(url))).status === 401, "no auth");
  assert(
    (await handler(new Request(url, {
      headers: { authorization: "Bearer wrong" },
    }))).status === 401,
    "wrong token",
  );
  assert(
    (await handler(new Request(url, {
      method: "POST",
      headers: { authorization: "Bearer test-token" },
    }))).status === 405,
    "post",
  );
});

Deno.test("単日取得: 9項目・missing・user_id非露出", async () => {
  const handler = await makeHandler();
  const res = await handler(new Request(
    "https://example/functions/v1/pillar-records-read?date=2026-12-27",
    { headers: { authorization: "Bearer test-token" } },
  ));
  assert(res.status === 200, `status ${res.status}`);
  const body = await res.json();
  assert(body.items.length === 9, "9 items");
  assert(body.missing_item_keys.length === 8, "missing 8");
  assert(!JSON.stringify(body).includes("00000000-0000"), "user_id leak");
  assert(body.smoking_streak.days === 0, "streak");
});

Deno.test("未来日400", async () => {
  const handler = await makeHandler();
  const res = await handler(new Request(
    "https://example/functions/v1/pillar-records-read?date=2999-01-01",
    { headers: { authorization: "Bearer test-token" } },
  ));
  assert(res.status === 400, `status ${res.status}`);
});
