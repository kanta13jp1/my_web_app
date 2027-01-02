import {
  assert,
  assertEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  BLOG_VIEW_COLUMNS,
  type BlogPostRow,
  blogPostToPayload,
  buildBlogPostUrl,
  extractBlogTags,
  renderBlogArticleJsonLd,
  renderBlogHtml,
  renderBlogListHtml,
  renderBlogListMarkdown,
  renderBlogMarkdown,
  renderBlogNotFoundHtml,
  resolveBlogPostId,
  stripBlogFrontmatter,
} from "./blog_view.ts";

function sampleRow(overrides: Partial<BlogPostRow> = {}) {
  return {
    id: "abc-123",
    title: "Flutter × Supabase 実装ログ",
    content: "本文です。\n実装の詳細を書きます。",
    content_preview: "実装ログの要約",
    posted_at: "2026-07-01T09:30:00+09:00",
    url: "https://dev.to/kanta13jp1/foo",
    tags: ["flutter", "supabase"],
    ...overrides,
  } as BlogPostRow;
}

Deno.test("buildBlogPostUrl builds crawlable /blog/post URL", () => {
  assertEquals(
    buildBlogPostUrl("abc-123"),
    "https://my-web-app-b67f4.web.app/blog/post?id=abc-123",
  );
});

Deno.test("resolveBlogPostId resolves numeric alias and rejects invalid", () => {
  const uuid = "16d3626c-2e3e-4fa7-83ab-47b4226eab64";
  assertEquals(resolveBlogPostId(uuid), uuid);
  assertEquals(resolveBlogPostId("1"), uuid);
  assertEquals(resolveBlogPostId("2"), null);
  assertEquals(resolveBlogPostId("abc"), null);
});

Deno.test("extractBlogTags normalizes array and CSV", () => {
  assertEquals(extractBlogTags(sampleRow()), ["flutter", "supabase"]);
  assertEquals(
    extractBlogTags(sampleRow({ tags: "a, b ,a," })),
    ["a", "b"],
  );
  assertEquals(extractBlogTags(sampleRow({ tags: null })), []);
});

Deno.test("blogPostToPayload exposes app URL and excerpt fallback", () => {
  const p = blogPostToPayload(sampleRow({ content_preview: null }));
  assertEquals(
    p.appUrl,
    "https://my-web-app-b67f4.web.app/blog/post?id=abc-123",
  );
  assertEquals(p.excerpt, "本文です。 実装の詳細を書きます。");
  assertEquals(p.externalUrl, "https://dev.to/kanta13jp1/foo");
  assertEquals(p.postedAt, "2026-07-01T09:30:00+09:00");
  assertEquals(p.publishedAt, p.postedAt);
});

Deno.test("blog payload keeps preview and nullable publication date", () => {
  const p = blogPostToPayload(sampleRow({ posted_at: null }));
  assertEquals(p.excerpt, "実装ログの要約");
  assertEquals(p.postedAt, null);
  assertEquals(p.publishedAt, null);
  assertEquals(
    blogPostToPayload(sampleRow({ content_preview: "  " })).excerpt,
    "本文です。 実装の詳細を書きます。",
  );
});

Deno.test("renderBlogHtml embeds self-canonical + escaped content", () => {
  const html = renderBlogHtml(sampleRow({ content: "<b>x</b> & y" }));
  assertStringIncludes(
    html,
    '<link rel="canonical" href="https://my-web-app-b67f4.web.app/blog/post?id=abc-123">',
  );
  assertStringIncludes(
    html,
    "<title>Flutter × Supabase 実装ログ | 自分株式会社</title>",
  );
  assertStringIncludes(html, "&lt;b&gt;x&lt;/b&gt; &amp; y");
  assert(!html.includes("<b>x</b>"));
  assertStringIncludes(html, '"@type":"BlogPosting"');
});

Deno.test("renderBlogArticleJsonLd is valid and escaped", () => {
  const script = renderBlogArticleJsonLd(
    sampleRow({ content: "本文 </script>" }),
  );
  assert(!script.slice(30).includes("</script>本文"));
  const json = script
    .replace('<script type="application/ld+json">', "")
    .replace("</script>", "")
    .replaceAll("\\u003c", "<");
  const parsed = JSON.parse(json);
  assertEquals(parsed["@type"], "BlogPosting");
  assertEquals(parsed.datePublished, "2026-07-01T09:30:00+09:00");
  assertEquals(parsed.keywords, "flutter, supabase");
});

Deno.test("renderBlogMarkdown carries title/date/body", () => {
  const md = renderBlogMarkdown(sampleRow());
  assertStringIncludes(md, "# Flutter × Supabase 実装ログ");
  assertStringIncludes(md, "公開日: 2026-07-01");
  assertStringIncludes(md, "実装の詳細を書きます。");
});

Deno.test("renderBlogNotFoundHtml mentions not found", () => {
  const html = renderBlogNotFoundHtml("zzz");
  assertStringIncludes(html, "not found");
  assertStringIncludes(html, "未公開");
});

Deno.test("stripBlogFrontmatter removes leading YAML while preserving mid-article hr", () => {
  const raw =
    '---\ntitle: "Sample"\npublished: false\n---\n\n# 見出し\n\n---\n\n本文';
  assertEquals(stripBlogFrontmatter(raw), "# 見出し\n\n---\n\n本文");
  const html = renderBlogHtml(sampleRow({ content: raw }));
  assert(!html.includes("published: false"));
  assertStringIncludes(html, "無料で1件AI体験を試す");
  assertStringIncludes(html, "https://my-web-app-b67f4.web.app/blog");
  const payload = blogPostToPayload(
    sampleRow({ content: raw, content_preview: null }),
  );
  assertEquals(payload.content, "# 見出し\n\n---\n\n本文");
  assertEquals(payload.excerpt, "# 見出し --- 本文");
});

Deno.test("renderBlogListHtml / Markdown list each post", () => {
  const rows = [sampleRow(), sampleRow({ id: "d2", title: "第二の記事" })];
  const html = renderBlogListHtml(rows);
  assertStringIncludes(html, "ブログ (2件)");
  assertStringIncludes(
    html,
    'href="https://my-web-app-b67f4.web.app/blog/post?id=abc-123"',
  );
  assertStringIncludes(html, "第二の記事");
  const md = renderBlogListMarkdown(rows);
  assertStringIncludes(md, "# ブログ (2件)");
  assertStringIncludes(md, "第二の記事");
});

// BLOG_VIEW_COLUMNS が実在しない列を選ぶと PostgREST 42703 を返し、core-hub の
// json() が 5xx を "Internal server error" にマスクするため原因が消える。
// #3925 以降 blog.public.view / list が本番で常時 500 だったのはこれが理由 (excerpt /
// published_at は blog_posts に存在しない)。フィクスチャでは捕まらないので、
// migration が実際に宣言した列と突き合わせる。
function declaredBlogPostsColumns(): Set<string> {
  const dir = new URL("../../migrations/", import.meta.url);
  const cols = new Set<string>();
  for (const entry of Deno.readDirSync(dir)) {
    if (!entry.isFile || !entry.name.endsWith(".sql")) continue;
    const raw = Deno.readTextFileSync(new URL(entry.name, dir));
    // migration は 2000 本超。blog_posts に触れない file は正規化前に落とす。
    if (!raw.includes("blog_posts")) continue;
    const sql = raw.replace(/\s+/g, " ");
    const create = sql.match(
      /CREATE TABLE (?:IF NOT EXISTS )?(?:public\.)?blog_posts \((.*?)\);/i,
    );
    if (create) {
      let depth = 0;
      let field = "";
      for (const ch of create[1]) {
        if (ch === "(") depth++;
        else if (ch === ")") depth--;
        if (ch === "," && depth === 0) {
          cols.add(field.trim().split(" ")[0].toLowerCase());
          field = "";
        } else field += ch;
      }
      if (field.trim()) cols.add(field.trim().split(" ")[0].toLowerCase());
    }
    for (
      const m of sql.matchAll(
        /ALTER TABLE (?:public\.)?blog_posts ADD COLUMN (?:IF NOT EXISTS )?([a-z_]+)/gi,
      )
    ) {
      cols.add(m[1].toLowerCase());
    }
  }
  cols.delete("constraint");
  return cols;
}

Deno.test("BLOG_VIEW_COLUMNS only selects columns declared by migrations", () => {
  const declared = declaredBlogPostsColumns();
  // パーサ自体が壊れて空集合を返すと検証力ゼロになるので先に固定
  assert(
    declared.has("posted_at"),
    "migration parser found no blog_posts columns",
  );
  const selected = BLOG_VIEW_COLUMNS.split(",").map((c) => c.trim());
  const missing = selected.filter((c) => !declared.has(c));
  assertEquals(
    missing,
    [],
    `BLOG_VIEW_COLUMNS selects columns absent from blog_posts: ${
      missing.join(", ")
    }`,
  );
});

Deno.test("blog dates are shown in JST even when posted_at is UTC", () => {
  // 2026-11-28T22:00:00Z は日本時間で 11/29。アプリ表示と同じ日付にそろえる。
  const row = sampleRow({ posted_at: "2026-11-28T22:00:00Z" });
  assertStringIncludes(renderBlogHtml(row), "公開日: 2026-11-29（JST）");
  assertStringIncludes(renderBlogMarkdown(row), "公開日: 2026-11-29");
  assertStringIncludes(renderBlogListHtml([row]), "<small>2026-11-29</small>");
});

Deno.test("heading image is exposed as og:image / twitter:image / JSON-LD image", () => {
  const row = sampleRow({
    cover_image_url: "https://cdn.example.com/cover.png?a=1&b=2",
    cover_image_alt: '夕焼けと"海"',
  });
  const html = renderBlogHtml(row);
  assertStringIncludes(
    html,
    '<meta property="og:image" content="https://cdn.example.com/cover.png?a=1&amp;b=2">',
  );
  assertStringIncludes(
    html,
    '<meta name="twitter:image" content="https://cdn.example.com/cover.png?a=1&amp;b=2">',
  );
  assertStringIncludes(
    html,
    '<meta property="og:image:alt" content="夕焼けと&quot;海&quot;">',
  );
  assertStringIncludes(
    html,
    '<meta name="twitter:card" content="summary_large_image">',
  );
  assertStringIncludes(html, '<img class="cover" src="https://cdn.example.com');
  // 読み込み失敗時は要素ごと外れて 16:9 の空白が残らない。
  assertStringIncludes(
    html,
    '<img class="cover" src="https://cdn.example.com/cover.png?a=1&amp;b=2" alt="夕焼けと&quot;海&quot;" onerror="this.remove()">',
  );
  const json = renderBlogArticleJsonLd(row)
    .replace('<script type="application/ld+json">', "")
    .replace("</script>", "")
    .replaceAll("\\u003c", "<");
  assertEquals(JSON.parse(json).image, [
    "https://cdn.example.com/cover.png?a=1&b=2",
  ]);
  const payload = blogPostToPayload(row);
  assertEquals(
    payload.coverImageUrl,
    "https://cdn.example.com/cover.png?a=1&b=2",
  );
  assertEquals(payload.coverImageAlt, '夕焼けと"海"');
});

Deno.test("heading image alt falls back to title; posts without image stay unchanged", () => {
  const withImage = renderBlogHtml(
    sampleRow({ cover_image_url: "https://cdn.example.com/c.webp" }),
  );
  assertStringIncludes(
    withImage,
    'alt="Flutter × Supabase 実装ログ"',
  );

  for (
    const overrides of [
      {},
      { cover_image_url: null, cover_image_alt: "残った alt" },
      { cover_image_url: "  " },
      { cover_image_url: "http://insecure.example.com/c.png" },
      // ホストが空・ポートが数字でない URL は壊れたカードにせず画像なし扱い。
      { cover_image_url: "https://:443/image.png" },
      { cover_image_url: "https://@/image.png" },
      { cover_image_url: "https://example.com:invalid/image.png" },
      { cover_image_url: "https://" },
      { cover_image_url: "https:///image.png" },
      { cover_image_url: "https://example.com/a b.png" },
    ]
  ) {
    const row = sampleRow(overrides);
    const html = renderBlogHtml(row);
    assert(!html.includes("og:image"), JSON.stringify(overrides));
    assert(!html.includes("twitter:image"), JSON.stringify(overrides));
    assert(!html.includes('class="cover"'), JSON.stringify(overrides));
    assertStringIncludes(html, '<meta name="twitter:card" content="summary">');
    assert(!renderBlogArticleJsonLd(row).includes('"image"'));
    const payload = blogPostToPayload(row);
    assertEquals(payload.coverImageUrl, null);
    assertEquals(payload.coverImageAlt, null);
  }
});

Deno.test("heading image attributes stay escaped next to the onerror handler", () => {
  const html = renderBlogHtml(
    sampleRow({
      cover_image_url: 'https://cdn.example.com/x.png"onload="alert(1)',
      cover_image_alt: '" onerror="alert(2)',
    }),
  );
  assertStringIncludes(html, "x.png&quot;onload=&quot;alert(1)");
  assert(!html.includes('onload="alert(1)"'));
  assert(!html.includes('onerror="alert(2)"'));
  assertStringIncludes(html, 'alt="&quot; onerror=&quot;alert(2)"');
  assertEquals(html.match(/onerror="/g)?.length, 1);
});

Deno.test("blog HTML uses reading layout without inline style attributes", () => {
  const html = renderBlogHtml(sampleRow());
  assertStringIncludes(html, "<style>");
  assertStringIncludes(html, "max-width:680px");
  assert(!html.includes("<main style="));
  assertStringIncludes(html, "無料で1件AI体験を試す");
});
