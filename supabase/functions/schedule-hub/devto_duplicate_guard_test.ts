import {
  assertEquals,
  assertRejects,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  checkDevtoDuplicate,
  dedupeDevtoArticlesById,
  type DevtoArticleSummary,
  DevtoDuplicateCheckError,
  devtoDuplicatePayload,
  fetchAllOwnDevtoArticles,
  findDevtoDuplicate,
  normalizeCanonicalUrl,
  normalizeDevtoTitle,
} from "./devto_duplicate_guard.ts";

const MAY_TITLE =
  "The Day a Scheduled AI Agent Erased 31,000 Lines — append-only discipline and verify-first detection";

function pagedFetcher(pages: DevtoArticleSummary[][], calls: number[] = []) {
  return (page: number, _perPage: number) => {
    calls.push(page);
    return Promise.resolve(
      new Response(JSON.stringify(pages[page - 1] ?? []), { status: 200 }),
    );
  };
}

Deno.test("normalizeDevtoTitle absorbs case, width, quotes and spacing", () => {
  assertEquals(
    normalizeDevtoTitle(`  "Why I Killed  My 4th Claude Code Instance" `),
    normalizeDevtoTitle("why i killed my 4th claude code instance"),
  );
  assertEquals(normalizeDevtoTitle("ＡＢＣ"), "abc");
  assertEquals(normalizeDevtoTitle(undefined), "");
});

Deno.test("normalizeCanonicalUrl ignores trailing slash, fragment and host case", () => {
  assertEquals(
    normalizeCanonicalUrl(
      "https://My-Web-App-b67f4.web.app/blog/post/?id=abc#top",
    ),
    normalizeCanonicalUrl("https://my-web-app-b67f4.web.app/blog/post?id=abc"),
  );
  assertEquals(normalizeCanonicalUrl(""), "");
  assertEquals(normalizeCanonicalUrl(null), "");
});

Deno.test("dedupeDevtoArticlesById drops page-boundary repeats and bad ids", () => {
  const rows = [
    { id: 1, title: "a" },
    { id: 2, title: "b" },
    { id: 1, title: "a" },
    { id: Number.NaN, title: "x" },
  ] as DevtoArticleSummary[];
  assertEquals(dedupeDevtoArticlesById(rows).map((r) => r.id), [1, 2]);
});

Deno.test("unpublished (manually hidden) article with same title still blocks", () => {
  const match = findDevtoDuplicate(
    [{ id: 5136357, title: MAY_TITLE, published: false }],
    { title: MAY_TITLE },
  );
  assertEquals(match?.article.id, 5136357);
  assertEquals(match?.matchedBy, ["title"]);
});

Deno.test("canonical_url match blocks even when the title was edited", () => {
  const canonical = "https://my-web-app-b67f4.web.app/blog/post?id=p1";
  const match = findDevtoDuplicate(
    [{ id: 9, title: "Old title", canonical_url: canonical, published: true }],
    { title: "New title", canonicalUrl: canonical },
  );
  assertEquals(match?.matchedBy, ["canonical_url"]);
});

Deno.test("published original is preferred over hidden copies", () => {
  const match = findDevtoDuplicate(
    [
      { id: 5136438, title: MAY_TITLE, published: false },
      {
        id: 2600000,
        title: MAY_TITLE,
        published: true,
        url: "https://dev.to/x",
      },
      { id: 2500000, title: MAY_TITLE, published: false },
    ],
    { title: MAY_TITLE },
  );
  assertEquals(match?.article.id, 2600000);
  assertEquals(
    devtoDuplicatePayload(match!),
    {
      ok: false,
      duplicate: true,
      error: "devto_duplicate",
      message:
        "dev.to に同じタイトルまたは canonical_url の記事が既にあるため公開を止めました",
      matched_by: ["title"],
      existing_id: 2600000,
      existing_url: "https://dev.to/x",
      existing_published: true,
    },
  );
});

Deno.test("different title and canonical_url is clear", () => {
  assertEquals(
    findDevtoDuplicate([{ id: 1, title: "Other" }], {
      title: "Brand new article",
    }),
    null,
  );
  // empty candidate never matches empty fields
  assertEquals(findDevtoDuplicate([{ id: 1, title: "" }], { title: "" }), null);
});

Deno.test("fetchAllOwnDevtoArticles pages until a short page and dedupes by id", async () => {
  const calls: number[] = [];
  const rows = await fetchAllOwnDevtoArticles(
    pagedFetcher([
      [{ id: 1, title: "a" }, { id: 2, title: "b" }],
      [{ id: 2, title: "b" }, { id: 3, title: "c" }],
      [{ id: 4, title: "d" }],
    ], calls),
    2,
  );
  assertEquals(calls, [1, 2, 3]);
  assertEquals(rows.map((r) => r.id), [1, 2, 3, 4]);
});

Deno.test("duplicate on a later page is found", async () => {
  const result = await checkDevtoDuplicate(
    pagedFetcher([
      Array.from({ length: 1000 }, (_, i) => ({ id: i + 1, title: `t${i}` })),
      [{ id: 5133716, title: MAY_TITLE, published: false }],
    ]),
    { title: MAY_TITLE },
  );
  assertEquals(result.status, "duplicate");
  if (result.status === "duplicate") {
    assertEquals(result.match.article.id, 5133716);
    assertEquals(result.scanned, 1001);
  }
});

Deno.test("list API failure fails closed", async () => {
  await assertRejects(
    () =>
      checkDevtoDuplicate(
        () => Promise.resolve(new Response("rate limited", { status: 429 })),
        { title: MAY_TITLE },
      ),
    DevtoDuplicateCheckError,
    "HTTP 429",
  );
  await assertRejects(
    () =>
      checkDevtoDuplicate(
        () => Promise.resolve(new Response("{}", { status: 200 })),
        { title: MAY_TITLE },
      ),
    DevtoDuplicateCheckError,
    "not an array",
  );
});

Deno.test("page limit reached fails closed instead of publishing", async () => {
  await assertRejects(
    () =>
      fetchAllOwnDevtoArticles(
        (page) =>
          Promise.resolve(
            new Response(JSON.stringify([{ id: page, title: "x" }]), {
              status: 200,
            }),
          ),
        1,
        3,
      ),
    DevtoDuplicateCheckError,
    "exceeded 3 pages",
  );
});
