// blog_engagement.ts — 公開ブログの匿名エンゲージメント（いいね・閲覧・シェア・CTA計測）
//
// ブラウザから直接書き込めないテーブル（RLS ポリシーなし）へ、core-hub が
// service role で書き込む。読者の IP は HMAC-SHA256 でハッシュ化し、生 IP は
// 保存しない。同じ人・同じ JST 日・同じ操作はユニーク索引で1件に丸める。

export type BlogEngageAction =
  | "blog.engage.state"
  | "blog.engage.like"
  | "blog.engage.track";

export const BLOG_TRACK_EVENTS = ["view", "share", "cta_click"] as const;
export type BlogTrackEvent = typeof BLOG_TRACK_EVENTS[number];

export const BLOG_SHARE_CHANNELS = [
  "x",
  "bluesky",
  "line",
  "facebook",
  "copy",
  "native",
] as const;

export interface BlogEngageBody {
  post_id?: unknown;
  event?: unknown;
  channel?: unknown;
  referrer?: unknown;
}

export interface BlogEngageStore {
  isPublishedPost(postId: string): Promise<boolean>;
  hasLike(postId: string, ipHash: string): Promise<boolean>;
  addLike(postId: string, ipHash: string): Promise<void>;
  removeLike(postId: string, ipHash: string): Promise<void>;
  countLikes(postId: string): Promise<number>;
  insertEvent(input: {
    postId: string;
    event: BlogTrackEvent;
    channel: string;
    ipHash: string;
    referrerHost: string;
  }): Promise<void>;
}

export interface BlogEngageResult {
  payload: Record<string, unknown>;
  status: number;
}

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function normalizeBlogPostId(raw: unknown): string | null {
  const id = String(raw ?? "").trim().toLowerCase();
  return UUID_RE.test(id) ? id : null;
}

/** 参照元 URL からホスト名だけを取り出す。自サイト内の遷移は空にする。 */
export function blogReferrerHost(raw: unknown, selfHost = ""): string {
  const text = String(raw ?? "").trim();
  if (!text) return "";
  try {
    const host = new URL(text).hostname.toLowerCase().replace(/^www\./, "");
    if (!host || (selfHost && host === selfHost.toLowerCase())) return "";
    return host.slice(0, 255);
  } catch {
    return "";
  }
}

export function blogIpFromHeaders(headers: Headers): string {
  const raw = headers.get("x-forwarded-for") ??
    headers.get("cf-connecting-ip") ??
    "";
  return raw.split(",")[0]?.trim() || "anon";
}

export async function hashBlogVisitor(
  rawIp: string,
  secret: string,
): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret || "blog-engagement"),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(`blog:${rawIp}`),
  );
  return Array.from(new Uint8Array(sig))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

export async function handleBlogEngageAction(input: {
  action: BlogEngageAction;
  body: BlogEngageBody;
  headers: Headers;
  store: BlogEngageStore;
  hashSecret: string;
  selfHost?: string;
}): Promise<BlogEngageResult> {
  const { action, body, headers, store } = input;
  const postId = normalizeBlogPostId(body.post_id);
  if (!postId) return { payload: { error: "post_id required" }, status: 400 };
  if (!(await store.isPublishedPost(postId))) {
    return { payload: { error: "post not found" }, status: 404 };
  }
  const ipHash = await hashBlogVisitor(
    blogIpFromHeaders(headers),
    input.hashSecret,
  );

  if (action === "blog.engage.state") {
    const [liked, likes] = await Promise.all([
      store.hasLike(postId, ipHash),
      store.countLikes(postId),
    ]);
    return { payload: { success: true, liked, likes }, status: 200 };
  }

  if (action === "blog.engage.like") {
    const liked = await store.hasLike(postId, ipHash);
    if (liked) {
      await store.removeLike(postId, ipHash);
    } else {
      await store.addLike(postId, ipHash);
    }
    const likes = await store.countLikes(postId);
    return { payload: { success: true, liked: !liked, likes }, status: 200 };
  }

  const event = String(body.event ?? "").trim() as BlogTrackEvent;
  if (!BLOG_TRACK_EVENTS.includes(event)) {
    return { payload: { error: "invalid event" }, status: 400 };
  }
  let channel = "";
  if (event === "share") {
    channel = String(body.channel ?? "").trim().toLowerCase();
    if (!(BLOG_SHARE_CHANNELS as readonly string[]).includes(channel)) {
      return { payload: { error: "invalid channel" }, status: 400 };
    }
  }
  await store.insertEvent({
    postId,
    event,
    channel,
    ipHash,
    referrerHost: event === "view"
      ? blogReferrerHost(body.referrer, input.selfHost)
      : "",
  });
  return { payload: { success: true }, status: 200 };
}

type DbError = { message: string; code?: string } | null | undefined;

// deno-lint-ignore no-explicit-any
type AnyClient = any;

function throwIf(error: DbError, allowCodes: string[] = []): void {
  if (error && !allowCodes.includes(error.code ?? "")) {
    throw new Error(error.message);
  }
}

export function createSupabaseBlogEngageStore(
  client: AnyClient,
): BlogEngageStore {
  return {
    async isPublishedPost(postId) {
      const { data, error } = await client
        .from("blog_posts")
        .select("id")
        .eq("id", postId)
        .eq("status", "posted")
        .maybeSingle();
      throwIf(error);
      return Boolean(data);
    },
    async hasLike(postId, ipHash) {
      const { data, error } = await client
        .from("blog_post_likes")
        .select("post_id")
        .eq("post_id", postId)
        .eq("ip_hash", ipHash)
        .maybeSingle();
      throwIf(error);
      return Boolean(data);
    },
    async addLike(postId, ipHash) {
      const { error } = await client
        .from("blog_post_likes")
        .insert({ post_id: postId, ip_hash: ipHash });
      // 二重押しの競合（一意制約違反）は「いいね済み」として扱う。
      throwIf(error, ["23505"]);
    },
    async removeLike(postId, ipHash) {
      const { error } = await client
        .from("blog_post_likes")
        .delete()
        .eq("post_id", postId)
        .eq("ip_hash", ipHash);
      throwIf(error);
    },
    async countLikes(postId) {
      const { count, error } = await client
        .from("blog_post_likes")
        .select("post_id", { count: "exact", head: true })
        .eq("post_id", postId);
      throwIf(error);
      return count ?? 0;
    },
    async insertEvent({ postId, event, channel, ipHash, referrerHost }) {
      const { error } = await client.from("blog_post_events").insert({
        post_id: postId,
        event,
        channel,
        ip_hash: ipHash,
        referrer_host: referrerHost,
      });
      // 同じ日の同じ操作は1件に丸める（一意制約違反は成功扱い）。
      throwIf(error, ["23505"]);
    },
  };
}
