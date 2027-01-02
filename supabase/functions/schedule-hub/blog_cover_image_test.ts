import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  BLOG_COVER_ALT_MAX,
  BLOG_COVER_URL_MAX,
  codePointLength,
  isValidBlogCoverUrl,
  parseBlogCoverFields,
} from "./blog_cover_image.ts";

Deno.test("parseBlogCoverFields leaves fields untouched when keys are absent", () => {
  assertEquals(parseBlogCoverFields({ title: "x" }), { ok: true, fields: {} });
});

Deno.test("parseBlogCoverFields accepts https URL and trims alt", () => {
  assertEquals(
    parseBlogCoverFields({
      cover_image_url: "  https://example.com/a.png ",
      cover_image_alt: " 夕焼けの写真 ",
    }),
    {
      ok: true,
      fields: {
        cover_image_url: "https://example.com/a.png",
        cover_image_alt: "夕焼けの写真",
      },
    },
  );
});

Deno.test("parseBlogCoverFields treats null and blank as explicit clear", () => {
  assertEquals(
    parseBlogCoverFields({ cover_image_url: null, cover_image_alt: "  " }),
    { ok: true, fields: { cover_image_url: null, cover_image_alt: null } },
  );
});

Deno.test("parseBlogCoverFields rejects non-https and non-string values", () => {
  for (
    const body of [
      { cover_image_url: "http://example.com/a.png" },
      { cover_image_url: "javascript:alert(1)" },
      { cover_image_url: 42 },
      { cover_image_alt: ["a"] },
    ]
  ) {
    assertEquals(parseBlogCoverFields(body).ok, false, JSON.stringify(body));
  }
});

Deno.test("parseBlogCoverFields enforces length limits at the boundary", () => {
  const base = "https://example.com/";
  const okUrl = base + "a".repeat(BLOG_COVER_URL_MAX - base.length);
  assertEquals(parseBlogCoverFields({ cover_image_url: okUrl }).ok, true);
  assertEquals(
    parseBlogCoverFields({ cover_image_url: okUrl + "a" }).ok,
    false,
  );
  const okAlt = "あ".repeat(BLOG_COVER_ALT_MAX);
  assertEquals(parseBlogCoverFields({ cover_image_alt: okAlt }).ok, true);
  assertEquals(
    parseBlogCoverFields({ cover_image_alt: okAlt + "あ" }).ok,
    false,
  );
});

Deno.test("parseBlogCoverFields counts emoji alt by code point like char_length()", () => {
  // "😀" は UTF-16 で 2 単位だが 1 文字。300 個ちょうどは受理、301 個は拒否。
  const okAlt = "😀".repeat(BLOG_COVER_ALT_MAX);
  assertEquals(okAlt.length, BLOG_COVER_ALT_MAX * 2);
  assertEquals(parseBlogCoverFields({ cover_image_alt: okAlt }).ok, true);
  assertEquals(
    parseBlogCoverFields({ cover_image_alt: okAlt + "😀" }).ok,
    false,
  );
  // ZWJ 結合絵文字は見た目 1 文字でも 5 コードポイント (DB と同じ数え方)。
  const family = "👨‍👩‍👧";
  assertEquals(codePointLength(family), 5);
  assertEquals(
    parseBlogCoverFields({ cover_image_alt: family.repeat(60) }).ok,
    true,
  );
  assertEquals(
    parseBlogCoverFields({ cover_image_alt: family.repeat(61) }).ok,
    false,
  );
});

Deno.test("parseBlogCoverFields rejects URLs without a host or with spaces", () => {
  for (
    const url of [
      "https://",
      "https:///a.png",
      "https://?x=1",
      "https://#frag",
      "https://invalid host/image.png",
      "https://example.com/a b.png",
      "https://example.com/a\tb.png",
      "https://example.com/a\u0000.png",
      "https://example.com/　.png",
      "HTTPS://example.com/a.png",
    ]
  ) {
    assertEquals(
      parseBlogCoverFields({ cover_image_url: url }).ok,
      false,
      JSON.stringify(url),
    );
    assertEquals(isValidBlogCoverUrl(url), false, JSON.stringify(url));
  }
  // 外部の https 画像は従来どおり許可する (自社バケットに限定しない)。
  for (
    const url of [
      "https://example.com/a.png",
      "https://cdn.example.com:8443/p/a.webp?w=1200&h=630#x",
      "https://smmkxxavexumewbfaqpy.supabase.co/storage/v1/object/public/blog-heading-images/u/1.png",
    ]
  ) {
    assertEquals(isValidBlogCoverUrl(url), true, url);
    assertEquals(parseBlogCoverFields({ cover_image_url: url }).ok, true, url);
  }
});

// migration の CHECK 制約の正規表現を JS で近似して評価する。
// PostgreSQL の ARE そのものではない ([:space:] / [:cntrl:] を JS の \s と
// 制御文字範囲に置き換えている) ので、実 DB での評価の代わりにはならない。
function migrationCoverUrlPattern(): RegExp {
  const sql = Deno.readTextFileSync(
    new URL(
      "../../migrations/20270102120000_add_blog_heading_image.sql",
      import.meta.url,
    ),
  );
  const match = sql.match(/cover_image_url ~\s*'([^']+)'/);
  if (!match) throw new Error("cover_image_url CHECK regex not found");
  const source = match[1]
    .replaceAll("[:space:]", String.raw`\s`)
    .replaceAll("[:cntrl:]", String.raw`\u0000-\u001f\u007f`);
  return new RegExp(source);
}

Deno.test("migration CHECK regex rejects empty/userinfo hosts and non-numeric ports (JS approximation)", () => {
  const pattern = migrationCoverUrlPattern();
  for (
    const url of [
      "https://:443/image.png",
      "https://@/image.png",
      "https://example.com:invalid/image.png",
      "https://user@example.com/image.png",
      "https://example.com:/image.png",
      "https://example.com:123456/image.png",
      "https://-bad.example/a.png",
      "https://bad-.example/a.png",
      "https://a..b/a.png",
      "https://",
      "https:///a.png",
      "https://?x=1",
      "https://invalid host/image.png",
      "https://example.com/a b.png",
      "https://example.com/a\tb.png",
      "http://example.com/a.png",
      "HTTPS://example.com/a.png",
      "javascript:alert(1)",
    ]
  ) {
    assertEquals(pattern.test(url), false, JSON.stringify(url));
  }
  for (
    const url of [
      "https://example.com/a.png",
      "https://example.com",
      "https://cdn.example.com:8443/p/a.webp?w=1200&h=630#x",
      "https://example.com?x=1",
      "https://example.com#frag",
      "https://img_cdn.example.com/a.png",
      "https://192.168.0.1:8080/a.png",
      "https://[2001:db8::1]:443/a.png",
      "https://smmkxxavexumewbfaqpy.supabase.co/storage/v1/object/public/blog-heading-images/u/1.png",
    ]
  ) {
    assertEquals(pattern.test(url), true, url);
  }
});
