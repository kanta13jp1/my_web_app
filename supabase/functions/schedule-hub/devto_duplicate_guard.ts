// devto_duplicate_guard.ts — dev.to へ POST する前に、同じ記事が既に存在しないかを照合する。
//
// 2026-11-29 事故: 5月に公開済みの英語ドラフト (`published: true`) が workflow_dispatch で
// 明示指定され、blog.auto_publish が dev.to 側を一切確認せず POST したため、同じタイトルの
// 記事が別 ID で再公開された (32組・余分42本)。本モジュールは POST 直前に
// `/articles/me/all` (非公開・下書きを含む自分の全記事) を走査し、
//   - 正規化タイトルが一致する
//   - canonical_url が一致する
// 記事があれば重複として公開を止める。照合自体に失敗した場合も公開しない (fail closed)。
//
// 一覧 API はページ境界で同じ記事を重ねて返すことがあるため、判定前に記事 ID で重複を除く。

export interface DevtoArticleSummary {
  id: number;
  title: string;
  url?: string | null;
  canonical_url?: string | null;
  published?: boolean | null;
}

export interface DevtoPublishCandidate {
  title: string;
  canonicalUrl?: string | null;
}

export type DevtoDuplicateMatchKind = "title" | "canonical_url";

export interface DevtoDuplicateMatch {
  article: DevtoArticleSummary;
  matchedBy: DevtoDuplicateMatchKind[];
}

export type DevtoPageFetcher = (page: number, perPage: number) => Promise<
  Response
>;

export const DEVTO_GUARD_PER_PAGE = 1000;
export const DEVTO_GUARD_MAX_PAGES = 20;

export class DevtoDuplicateCheckError extends Error {
  constructor(message: string, readonly status?: number) {
    super(message);
    this.name = "DevtoDuplicateCheckError";
  }
}

/** 大文字小文字・全角半角・空白・前後の引用符の差を吸収したタイトル比較キー。 */
export function normalizeDevtoTitle(title: string | null | undefined): string {
  return String(title ?? "")
    .normalize("NFKC")
    .trim()
    .replace(/^["'“”‘’「『]+|["'“”‘’」』]+$/g, "")
    .replace(/\s+/g, " ")
    .trim()
    .toLowerCase();
}

/** スキーム・ホストの大小文字、末尾スラッシュ、フラグメントの差を吸収した URL 比較キー。 */
export function normalizeCanonicalUrl(
  url: string | null | undefined,
): string {
  const raw = String(url ?? "").trim();
  if (!raw) return "";
  try {
    const parsed = new URL(raw);
    parsed.hash = "";
    const path = parsed.pathname.replace(/\/+$/, "");
    return `${parsed.protocol}//${parsed.host}${path}${parsed.search}`
      .toLowerCase();
  } catch {
    return raw.replace(/\/+$/, "").toLowerCase();
  }
}

/** 記事 ID で重複を除く (先に現れたものを残す)。ID が数値でない行は捨てる。 */
export function dedupeDevtoArticlesById(
  articles: readonly DevtoArticleSummary[],
): DevtoArticleSummary[] {
  const seen = new Set<number>();
  const out: DevtoArticleSummary[] = [];
  for (const article of articles) {
    if (typeof article?.id !== "number" || !Number.isFinite(article.id)) {
      continue;
    }
    if (seen.has(article.id)) continue;
    seen.add(article.id);
    out.push(article);
  }
  return out;
}

/** 候補と一致する既存記事を返す。公開済みを非公開より優先し、同順位なら ID の小さい方。 */
export function findDevtoDuplicate(
  articles: readonly DevtoArticleSummary[],
  candidate: DevtoPublishCandidate,
): DevtoDuplicateMatch | null {
  const titleKey = normalizeDevtoTitle(candidate.title);
  const canonicalKey = normalizeCanonicalUrl(candidate.canonicalUrl);
  const matches: DevtoDuplicateMatch[] = [];

  for (const article of dedupeDevtoArticlesById(articles)) {
    const matchedBy: DevtoDuplicateMatchKind[] = [];
    if (titleKey && normalizeDevtoTitle(article.title) === titleKey) {
      matchedBy.push("title");
    }
    if (
      canonicalKey &&
      normalizeCanonicalUrl(article.canonical_url) === canonicalKey
    ) {
      matchedBy.push("canonical_url");
    }
    if (matchedBy.length > 0) matches.push({ article, matchedBy });
  }

  if (matches.length === 0) return null;
  matches.sort((a, b) => {
    const pa = a.article.published === true ? 0 : 1;
    const pb = b.article.published === true ? 0 : 1;
    return pa !== pb ? pa - pb : a.article.id - b.article.id;
  });
  return matches[0];
}

/**
 * `/articles/me/all` を最後のページまで読む。非 2xx・JSON 不正・上限ページ到達は
 * いずれも DevtoDuplicateCheckError (= 公開しない) として扱う。
 */
export async function fetchAllOwnDevtoArticles(
  fetchPage: DevtoPageFetcher,
  perPage = DEVTO_GUARD_PER_PAGE,
  maxPages = DEVTO_GUARD_MAX_PAGES,
): Promise<DevtoArticleSummary[]> {
  const collected: DevtoArticleSummary[] = [];
  for (let page = 1; page <= maxPages; page++) {
    const res = await fetchPage(page, perPage);
    if (!res.ok) {
      const detail = await res.text().catch(() => "");
      throw new DevtoDuplicateCheckError(
        `dev.to article list failed (HTTP ${res.status}) ${
          detail.slice(0, 200)
        }`
          .trim(),
        res.status,
      );
    }
    let data: unknown;
    try {
      data = await res.json();
    } catch {
      throw new DevtoDuplicateCheckError("dev.to article list was not JSON");
    }
    if (!Array.isArray(data)) {
      throw new DevtoDuplicateCheckError(
        "dev.to article list was not an array",
      );
    }
    collected.push(...(data as DevtoArticleSummary[]));
    if (data.length < perPage) return dedupeDevtoArticlesById(collected);
  }
  throw new DevtoDuplicateCheckError(
    `dev.to article list exceeded ${maxPages} pages; refusing to publish`,
  );
}

export type DevtoDuplicateGuardResult =
  | { status: "clear"; scanned: number }
  | { status: "duplicate"; match: DevtoDuplicateMatch; scanned: number };

/** POST 前に呼ぶ。重複なら duplicate、照合不能なら例外 (呼び出し側で公開を止める)。 */
export async function checkDevtoDuplicate(
  fetchPage: DevtoPageFetcher,
  candidate: DevtoPublishCandidate,
): Promise<DevtoDuplicateGuardResult> {
  const articles = await fetchAllOwnDevtoArticles(fetchPage);
  const match = findDevtoDuplicate(articles, candidate);
  return match
    ? { status: "duplicate", match, scanned: articles.length }
    : { status: "clear", scanned: articles.length };
}

/** EF のレスポンス (results.devto) に載せる停止理由。 */
export function devtoDuplicatePayload(
  match: DevtoDuplicateMatch,
): Record<string, unknown> {
  return {
    ok: false,
    duplicate: true,
    error: "devto_duplicate",
    message:
      "dev.to に同じタイトルまたは canonical_url の記事が既にあるため公開を止めました",
    matched_by: match.matchedBy,
    existing_id: match.article.id,
    existing_url: match.article.url ?? null,
    existing_published: match.article.published === true,
  };
}

export function devtoDuplicateCheckFailedPayload(
  error: unknown,
): Record<string, unknown> {
  return {
    ok: false,
    error: "devto_duplicate_check_failed",
    message:
      "dev.to の既存記事を照合できなかったため公開を止めました (fail closed)",
    detail: error instanceof Error ? error.message : String(error),
  };
}
