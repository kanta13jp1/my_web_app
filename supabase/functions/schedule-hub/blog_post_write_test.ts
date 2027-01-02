import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  applyPublishStatusUpdate,
  blogUpdateOutcome,
  updatedRowCount,
} from "./blog_post_write.ts";
import { allPlatformsFailed } from "./upstream_error.ts";

Deno.test("updatedRowCount counts returned rows and treats non-arrays as 0", () => {
  assertEquals(updatedRowCount([{ id: "a" }]), 1);
  assertEquals(updatedRowCount([]), 0);
  assertEquals(updatedRowCount(null), 0);
  assertEquals(updatedRowCount(undefined), 0);
  assertEquals(updatedRowCount({ id: "a" }), 0);
});

Deno.test("blogUpdateOutcome succeeds only when a row was updated", () => {
  assertEquals(blogUpdateOutcome([{ id: "a" }], null), {
    status: 200,
    body: { success: true, updated: 1 },
  });
});

Deno.test("blogUpdateOutcome reports 0 updated rows as 404, not success", () => {
  for (const rows of [[], null, undefined]) {
    const outcome = blogUpdateOutcome(rows, null);
    assertEquals(outcome.status, 404);
    assertEquals(outcome.body.success, undefined);
    assertEquals(outcome.body.updated, 0);
    assertEquals(outcome.body.error_code, "post_not_updated");
  }
});

Deno.test("blogUpdateOutcome passes DB errors through as 500", () => {
  assertEquals(blogUpdateOutcome(null, { message: "violates check" }), {
    status: 500,
    body: { error: "violates check" },
  });
});

Deno.test("applyPublishStatusUpdate keeps results when the row became posted", () => {
  const results = { app: { ok: true, url: "https://x/blog/post?id=1" } };
  assertEquals(applyPublishStatusUpdate(results, true), results);
});

Deno.test("applyPublishStatusUpdate revokes app success when the row was not updated", () => {
  const onlyApp = applyPublishStatusUpdate(
    { app: { ok: true, url: "https://x/blog/post?id=1" } },
    false,
  );
  assertEquals((onlyApp.app as { ok: boolean }).ok, false);
  // app だけの公開は全滅扱い (502) になり、成功と表示されない。
  assertEquals(allPlatformsFailed(onlyApp), true);

  // 外部へは投稿済みなので dev.to の成功は残す (部分成功 = 200)。
  const mixed = applyPublishStatusUpdate(
    {
      app: { ok: true, url: "https://x/blog/post?id=1" },
      devto: { ok: true, url: "https://dev.to/x" },
    },
    false,
  );
  assertEquals((mixed.app as { ok: boolean }).ok, false);
  assertEquals((mixed.devto as { ok: boolean }).ok, true);
  assertEquals(allPlatformsFailed(mixed), false);

  // app を含まない公開 (GHA の dev.to のみ) は結果を変えない。
  const devtoOnly = { devto: { ok: true, url: "https://dev.to/x" } };
  assertEquals(applyPublishStatusUpdate(devtoOnly, false), devtoOnly);
});
