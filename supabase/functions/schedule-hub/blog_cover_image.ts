// blog_cover_image.ts — blog.insert_post / blog.update_post が受け取る
// 見出し画像 (cover_image_url / cover_image_alt) の検証。
//
// - キー未指定 (undefined) は「変更しない」。
// - null は「消す」。空文字 (trim 後) も null として扱う。
// - URL は https:// 始まり・ホスト名あり・空白/制御文字なし・2048 文字以内、
//   alt は 300 文字以内 (migration 20270102120000 の CHECK 制約も同じ趣旨。
//   DB 側はさらにホスト名の文字種と数値ポートまで正規表現で縛る)。
//   文字数は DB の char_length() と同じくコードポイントで数える
//   (JS の .length は UTF-16 単位なので絵文字を 2 と数えてしまう)。違反は 400。

export const BLOG_COVER_URL_MAX = 2048;
export const BLOG_COVER_ALT_MAX = 300;

// https:// の直後にホスト部があり、空白・制御文字を含まない形。ホストとポートの
// 妥当性は下の new URL() で確かめる (DB の CHECK はホスト名の文字種まで縛る)。
const BLOG_COVER_URL_SHAPE =
  // deno-lint-ignore no-control-regex -- 制御文字を拒否するための意図的な範囲指定
  /^https:\/\/[^\/?#\s\u0000-\u001f\u007f]+(?:[\/?#][^\s\u0000-\u001f\u007f]*)?$/;

/** 文字数 (コードポイント)。PostgreSQL の char_length() と一致する。 */
export function codePointLength(value: string): number {
  return [...value].length;
}

/** 見出し画像として保存・外部送信 (dev.to main_image) してよい URL か。 */
export function isValidBlogCoverUrl(value: string): boolean {
  if (codePointLength(value) > BLOG_COVER_URL_MAX) return false;
  if (!BLOG_COVER_URL_SHAPE.test(value)) return false;
  try {
    const parsed = new URL(value);
    return parsed.protocol === "https:" && parsed.hostname !== "";
  } catch {
    return false;
  }
}

export type BlogCoverFields = {
  cover_image_url?: string | null;
  cover_image_alt?: string | null;
};

export type BlogCoverParseResult =
  | { ok: true; fields: BlogCoverFields }
  | { ok: false; error: string };

function normalize(
  value: unknown,
  key: string,
): { ok: true; value: string | null } | { ok: false; error: string } {
  if (value === null) return { ok: true, value: null };
  if (typeof value !== "string") {
    return { ok: false, error: `${key} must be a string or null` };
  }
  const trimmed = value.trim();
  return { ok: true, value: trimmed === "" ? null : trimmed };
}

export function parseBlogCoverFields(
  body: Record<string, unknown>,
): BlogCoverParseResult {
  const fields: BlogCoverFields = {};

  if (body.cover_image_url !== undefined) {
    const url = normalize(body.cover_image_url, "cover_image_url");
    if (!url.ok) return url;
    if (url.value !== null) {
      if (codePointLength(url.value) > BLOG_COVER_URL_MAX) {
        return {
          ok: false,
          error: `cover_image_url must be at most ${BLOG_COVER_URL_MAX} chars`,
        };
      }
      if (!isValidBlogCoverUrl(url.value)) {
        return {
          ok: false,
          error:
            "cover_image_url must be an https:// URL with a host and no spaces",
        };
      }
    }
    fields.cover_image_url = url.value;
  }

  if (body.cover_image_alt !== undefined) {
    const alt = normalize(body.cover_image_alt, "cover_image_alt");
    if (!alt.ok) return alt;
    if (
      alt.value !== null && codePointLength(alt.value) > BLOG_COVER_ALT_MAX
    ) {
      return {
        ok: false,
        error: `cover_image_alt must be at most ${BLOG_COVER_ALT_MAX} chars`,
      };
    }
    fields.cover_image_alt = alt.value;
  }

  return { ok: true, fields };
}
