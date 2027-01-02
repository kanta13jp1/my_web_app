// blog_view.ts — 公開ブログ (blog_posts status='posted') の bot / AI 可読ビュー
//
// /blog/post は Flutter SPA でアプリ内ナビ引数から記事を特定するため、クローラーが
// URL で直接アクセスできず、公開ブログ (anon 可読 / migration 20260504050000) が
// インデックスされていなかった (SEO 監査 H7)。core-hub の匿名 action
// blog.public.view / blog.public.list が同じ記事をサーバー描画済みの
// HTML / JSON / Markdown で返し、非JSクローラー / LLM / 検索エンジンに開放する。
// 公開メモの public_memo_view.ts と同じ設計。汎用ヘルパーは同ファイルから再利用する。

import {
  buildPublicMemoExcerpt,
  clampPublicMemoLimit,
  escapeHtml,
  normalizePublicMemoSearchQuery,
  type PublicMemoViewFormat,
  resolvePublicMemoViewFormat,
  searchParamsToActionBody,
} from "./public_memo_view.ts";

export const BLOG_SITE_NAME = "自分株式会社";
export const BLOG_APP_BASE_URL = "https://my-web-app-b67f4.web.app/blog/post";

// 再エクスポート (core-hub index.ts が blog 用に import する汎用ヘルパー)
export {
  clampPublicMemoLimit,
  normalizePublicMemoSearchQuery,
  resolvePublicMemoViewFormat,
  searchParamsToActionBody,
};
export type { PublicMemoViewFormat };

export interface BlogPostRow {
  id: string;
  title: string | null;
  content: string | null;
  content_preview: string | null;
  posted_at: string | null;
  url: string | null;
  tags?: unknown;
  cover_image_url?: string | null;
  cover_image_alt?: string | null;
}

export const BLOG_VIEW_COLUMNS =
  "id, title, content, content_preview, posted_at, url, tags, cover_image_url, cover_image_alt";

export function buildBlogPostUrl(id: string): string {
  return `${BLOG_APP_BASE_URL}?id=${encodeURIComponent(id)}`;
}

// blog_posts.id は UUID。外部投稿で数値 ID（/blog/post?id=1）が共有されたため、
// 既知の数値エイリアスを対応記事へ解決する（Flutter 側 blog_post_id.dart と同期）。
export const BLOG_POST_ID_ALIASES: Record<string, string> = {
  "1": "16d3626c-2e3e-4fa7-83ab-47b4226eab64",
};

const BLOG_POST_UUID_RE =
  /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;

// 記事 ID を DB 照会可能な UUID へ解決する。解決できない場合は null
// （Postgres の uuid 型エラー 500 ではなく 404 として扱うため）。
export function resolveBlogPostId(id: string): string | null {
  const trimmed = id.trim();
  if (BLOG_POST_UUID_RE.test(trimmed)) return trimmed;
  return BLOG_POST_ID_ALIASES[trimmed] ?? null;
}

const BLOG_FRONTMATTER_RE = /^---(?:\r?\n)[\s\S]*?(?:\r?\n)---(?:\r?\n)?/;

export function stripBlogFrontmatter(raw: string | null | undefined): string {
  const source = (raw ?? "").trimStart();
  return source.replace(BLOG_FRONTMATTER_RE, "").trimStart();
}

function blogExcerpt(row: BlogPostRow): string {
  const raw = (row.content_preview ?? "").trim();
  return raw || buildPublicMemoExcerpt(stripBlogFrontmatter(row.content));
}

/**
 * 見出し画像 URL。https:// 以外・空、URL として読めないもの (ホストが空・
 * ポートが数字でないなど) は「画像なし」として null を返し、本文画像や
 * 自動生成カードに任せる。
 */
export function blogCoverImageUrl(row: BlogPostRow): string | null {
  const url = (row.cover_image_url ?? "").trim();
  // URL() normalizes extra slashes and embedded whitespace in malformed URLs.
  if (!/^https:\/\/[^/?#\\\s]/.test(url) || /\s/.test(url)) return null;
  try {
    const parsed = new URL(url);
    return parsed.protocol === "https:" && parsed.hostname !== "" ? url : null;
  } catch {
    return null;
  }
}

/** 見出し画像の代替テキスト。未設定ならタイトルで代替する。 */
export function blogCoverImageAlt(row: BlogPostRow): string {
  const alt = (row.cover_image_alt ?? "").trim();
  return alt || (row.title ?? "");
}

export function extractBlogTags(row: BlogPostRow): string[] {
  const raw = row.tags;
  const tags: string[] = [];
  const push = (v: unknown) => {
    if (typeof v !== "string") return;
    const t = v.trim();
    if (t && !tags.includes(t)) tags.push(t);
  };
  if (Array.isArray(raw)) raw.forEach(push);
  else if (typeof raw === "string") raw.split(",").forEach(push);
  return tags;
}

export function blogPostToPayload(row: BlogPostRow): Record<string, unknown> {
  return {
    id: row.id,
    title: row.title ?? "",
    content: stripBlogFrontmatter(row.content),
    excerpt: blogExcerpt(row),
    tags: extractBlogTags(row),
    postedAt: row.posted_at,
    publishedAt: row.posted_at,
    externalUrl: row.url,
    appUrl: buildBlogPostUrl(row.id),
    coverImageUrl: blogCoverImageUrl(row),
    coverImageAlt: blogCoverImageUrl(row) ? blogCoverImageAlt(row) : null,
  };
}

/** posted_at（UTC 保存）を日本時間の日付 YYYY-MM-DD にする。アプリ表示と揃える。 */
export function blogDate(iso: string | null): string {
  if (!iso) return "";
  const ms = Date.parse(iso);
  if (Number.isNaN(ms)) return iso.slice(0, 10);
  return new Date(ms + 9 * 60 * 60 * 1000).toISOString().slice(0, 10);
}

// アプリの /blog・/blog/post と同じ読み物レイアウト（白地・本文幅・行間）。
const BLOG_READING_CSS = [
  "body{margin:0;background:#fff;color:#1f2937;",
  'font-family:"Hiragino Sans","Noto Sans JP","Yu Gothic UI",sans-serif}',
  "main{max-width:680px;margin:0 auto;padding:40px 16px 64px;",
  "font-size:17px;line-height:1.95}",
  "h1{font-size:clamp(26px,5vw,36px);line-height:1.35;color:#111827;",
  "font-weight:800;margin:0 0 12px}",
  ".meta{font-size:13px;color:#6b7280;margin:0 0 24px;padding:12px 0;",
  "border-top:1px solid #e5e7eb;border-bottom:1px solid #e5e7eb}",
  ".body{white-space:pre-wrap}",
  ".cover{display:block;width:100%;aspect-ratio:16/9;object-fit:cover;",
  "border-radius:12px;margin:0 0 24px}",
  "a{color:#1d4ed8}",
  "ol.posts{list-style:none;padding:0;margin:0}",
  "ol.posts li{padding:22px 0;border-bottom:1px solid #e5e7eb}",
  "ol.posts a{font-size:19px;font-weight:800;color:#111827;",
  "text-decoration:none;line-height:1.5}",
  "ol.posts small{display:block;font-size:12.5px;color:#6b7280}",
  "ol.posts p{margin:6px 0 0;font-size:15px;color:#4b5563;line-height:1.85}",
  "footer{margin-top:40px;padding:20px;border:1px solid #e5e7eb;",
  "border-radius:14px;background:#fff7ed;font-size:15px}",
].join("");

export function renderBlogArticleJsonLd(row: BlogPostRow): string {
  const appUrl = buildBlogPostUrl(row.id);
  const article: Record<string, unknown> = {
    "@context": "https://schema.org",
    "@type": "BlogPosting",
    headline: row.title ?? `Blog #${row.id}`,
    description: blogExcerpt(row),
    inLanguage: "ja",
    mainEntityOfPage: appUrl,
    url: appUrl,
    author: { "@type": "Organization", name: BLOG_SITE_NAME },
    publisher: {
      "@type": "Organization",
      name: BLOG_SITE_NAME,
      logo: {
        "@type": "ImageObject",
        url: "https://my-web-app-b67f4.web.app/ogp-image-gen2-20260428.png",
      },
    },
  };
  const tags = extractBlogTags(row);
  if (tags.length > 0) article.keywords = tags.join(", ");
  const cover = blogCoverImageUrl(row);
  if (cover) article.image = [cover];
  const published = row.posted_at;
  if (published) {
    article.datePublished = published;
    article.dateModified = published;
  }
  const json = JSON.stringify(article).replaceAll("<", "\\u003c");
  return `<script type="application/ld+json">${json}</script>`;
}

function blogHtmlDocument(opts: {
  title: string;
  description: string;
  canonicalUrl: string;
  body: string;
  imageUrl?: string | null;
  imageAlt?: string;
}): string {
  const title = escapeHtml(opts.title);
  const description = escapeHtml(opts.description);
  const canonical = escapeHtml(opts.canonicalUrl);
  // 見出し画像がある記事だけ og:image と大きいカードを出す (無い記事は従来どおり)。
  const image = opts.imageUrl ? escapeHtml(opts.imageUrl) : "";
  const imageAlt = escapeHtml(opts.imageAlt ?? "");
  const imageMeta = image
    ? `<meta property="og:image" content="${image}">
<meta property="og:image:alt" content="${imageAlt}">
<meta name="twitter:image" content="${image}">
<meta name="twitter:image:alt" content="${imageAlt}">
`
    : "";
  return `<!DOCTYPE html>
<html lang="ja">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title} | ${BLOG_SITE_NAME}</title>
<meta name="description" content="${description}">
<link rel="canonical" href="${canonical}">
<meta property="og:title" content="${title}">
<meta property="og:description" content="${description}">
<meta property="og:url" content="${canonical}">
<meta property="og:type" content="article">
<meta property="og:site_name" content="${BLOG_SITE_NAME}">
${imageMeta}<meta name="twitter:card" content="${
    image ? "summary_large_image" : "summary"
  }">
<style>${BLOG_READING_CSS}</style>
</head>
<body>
<main>
${opts.body}
</main>
</body>
</html>
`;
}

export function renderBlogHtml(row: BlogPostRow): string {
  const title = row.title ?? `Blog #${row.id}`;
  const appUrl = buildBlogPostUrl(row.id);
  const cleanContent = stripBlogFrontmatter(row.content);
  const meta: string[] = [];
  const posted = blogDate(row.posted_at);
  if (posted) meta.push(`公開日: ${posted}（JST）`);
  const tags = extractBlogTags(row);
  if (tags.length) meta.push(`タグ: ${tags.join(", ")}`);
  const cover = blogCoverImageUrl(row);
  const coverAlt = blogCoverImageAlt(row);
  // 読み込みに失敗したら要素ごと外し、16:9 の空白と下余白を残さない
  // (Flutter 版 BlogCoverImage の失敗時と同じ見た目)。
  const coverHtml = cover
    ? `<img class="cover" src="${escapeHtml(cover)}" alt="${
      escapeHtml(coverAlt)
    }" onerror="this.remove()">\n`
    : "";
  const body = `${renderBlogArticleJsonLd(row)}
<article>
<h1>${escapeHtml(title)}</h1>
<p class="meta">${escapeHtml(meta.join(" / "))}</p>
${coverHtml}<div class="body">${escapeHtml(cleanContent)}</div>
</article>
<footer>
<p><a href="https://my-web-app-b67f4.web.app/">無料で1件AI体験を試す (${
    escapeHtml(BLOG_SITE_NAME)
  })</a> / <a href="https://my-web-app-b67f4.web.app/blog">ブログ一覧</a> / <a href="${
    escapeHtml(appUrl)
  }">アプリで開く</a></p>
</footer>`;
  return blogHtmlDocument({
    title,
    description: blogExcerpt(row),
    canonicalUrl: appUrl,
    body,
    imageUrl: cover,
    imageAlt: coverAlt,
  });
}

export function renderBlogMarkdown(row: BlogPostRow): string {
  const title = row.title ?? `Blog #${row.id}`;
  const posted = blogDate(row.posted_at);
  const cleanContent = stripBlogFrontmatter(row.content);
  const lines = [
    `# ${title}`,
    "",
    posted ? `- 公開日: ${posted}` : "",
    `- App URL: ${buildBlogPostUrl(row.id)}`,
    "",
    cleanContent,
    "",
  ].filter((l) => l !== "");
  return lines.join("\n");
}

export function renderBlogNotFoundHtml(id: string): string {
  return blogHtmlDocument({
    title: `Blog ${escapeHtml(id)} not found`,
    description: "指定された記事は存在しないか、未公開です。",
    canonicalUrl: buildBlogPostUrl(id),
    body:
      `<h1>Blog post not found</h1><p>この記事は存在しないか、未公開です。</p>` +
      `<p><a href="https://my-web-app-b67f4.web.app/blog">ブログ一覧</a></p>`,
  });
}

export function renderBlogListHtml(rows: BlogPostRow[]): string {
  const items = rows.map((row) => {
    const href = escapeHtml(buildBlogPostUrl(row.id));
    const title = escapeHtml(row.title ?? `Blog #${row.id}`);
    const ex = escapeHtml(blogExcerpt(row));
    const posted = escapeHtml(blogDate(row.posted_at));
    return `<li><small>${posted}</small><a href="${href}">${title}</a>` +
      `<p>${ex}</p></li>`;
  }).join("\n");
  return blogHtmlDocument({
    title: "ブログ",
    description: `${BLOG_SITE_NAME}の公式ブログ 最新${rows.length}件`,
    canonicalUrl: "https://my-web-app-b67f4.web.app/blog",
    body:
      `<h1>ブログ (${rows.length}件)</h1>\n<ol class="posts">\n${items}\n</ol>`,
  });
}

export function renderBlogListMarkdown(rows: BlogPostRow[]): string {
  const items = rows.map((row) =>
    `- [${row.title ?? `Blog #${row.id}`}](${buildBlogPostUrl(row.id)}) (${
      blogDate(row.posted_at)
    })`
  );
  return [`# ブログ (${rows.length}件)`, "", ...items, ""].join("\n");
}
