import {
  assert,
  assertEquals,
  assertNotEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  type BlogEngageStore,
  blogReferrerHost,
  type BlogTrackEvent,
  handleBlogEngageAction,
  hashBlogVisitor,
  normalizeBlogPostId,
} from "./blog_engagement.ts";

const POST = "11111111-2222-3333-4444-555555555555";
const POST2 = "11111111-2222-3333-4444-666666666666";
const HIDDEN = "11111111-2222-3333-4444-777777777777";

function memoryStore(published = true) {
  const likes = new Set<string>();
  const impressions = new Set<string>();
  const events = new Map<
    string,
    { event: BlogTrackEvent; channel: string; referrerHost: string }
  >();
  const store: BlogEngageStore = {
    isPublishedPost: () => Promise.resolve(published),
    hasLike: (p, ip) => Promise.resolve(likes.has(`${p}|${ip}`)),
    addLike: (p, ip) => {
      likes.add(`${p}|${ip}`);
      return Promise.resolve();
    },
    removeLike: (p, ip) => {
      likes.delete(`${p}|${ip}`);
      return Promise.resolve();
    },
    countLikes: (p) =>
      Promise.resolve([...likes].filter((k) => k.startsWith(p)).length),
    filterPublishedPosts: (ids) =>
      Promise.resolve(published ? ids.filter((id) => id !== HIDDEN) : []),
    insertImpressions: (ids, ip) => {
      for (const id of ids) impressions.add(`${id}|${ip}`);
      return Promise.resolve();
    },
    insertEvent: (e) => {
      // 本番の一意索引と同じく (post, event, channel, ip) で丸める
      events.set(`${e.postId}|${e.event}|${e.channel}|${e.ipHash}`, e);
      return Promise.resolve();
    },
  };
  return { store, likes, events, impressions };
}

function headers(ip: string) {
  return new Headers({ "x-forwarded-for": `${ip}, 10.0.0.1` });
}

Deno.test("normalizeBlogPostId accepts only uuids", () => {
  assertEquals(normalizeBlogPostId(` ${POST.toUpperCase()} `), POST);
  assertEquals(normalizeBlogPostId("1; drop table"), null);
  assertEquals(normalizeBlogPostId(undefined), null);
});

Deno.test("blogReferrerHost keeps only external host names", () => {
  assertEquals(
    blogReferrerHost("https://www.google.com/search?q=x"),
    "google.com",
  );
  assertEquals(
    blogReferrerHost(
      "https://my-web-app-b67f4.web.app/blog",
      "my-web-app-b67f4.web.app",
    ),
    "",
  );
  assertEquals(blogReferrerHost("not a url"), "");
});

Deno.test("hashBlogVisitor never returns the raw IP and depends on secret", async () => {
  const a = await hashBlogVisitor("203.0.113.5", "s1");
  const b = await hashBlogVisitor("203.0.113.5", "s2");
  assert(!a.includes("203.0.113.5"));
  assertEquals(a.length, 64);
  assertNotEquals(a, b);
});

Deno.test("like toggles once per visitor and reports the count", async () => {
  const { store } = memoryStore();
  const run = (ip: string) =>
    handleBlogEngageAction({
      action: "blog.engage.like",
      body: { post_id: POST },
      headers: headers(ip),
      store,
      hashSecret: "secret",
    });
  assertEquals((await run("203.0.113.5")).payload, {
    success: true,
    liked: true,
    likes: 1,
  });
  assertEquals((await run("198.51.100.7")).payload, {
    success: true,
    liked: true,
    likes: 2,
  });
  assertEquals((await run("203.0.113.5")).payload, {
    success: true,
    liked: false,
    likes: 1,
  });

  const state = await handleBlogEngageAction({
    action: "blog.engage.state",
    body: { post_id: POST },
    headers: headers("198.51.100.7"),
    store,
    hashSecret: "secret",
  });
  assertEquals(state.payload, { success: true, liked: true, likes: 1 });
});

Deno.test("track validates event and share channel and dedups per visitor", async () => {
  const { store, events } = memoryStore();
  const track = (body: Record<string, unknown>, ip = "203.0.113.5") =>
    handleBlogEngageAction({
      action: "blog.engage.track",
      body: { post_id: POST, ...body },
      headers: headers(ip),
      store,
      hashSecret: "secret",
      selfHost: "my-web-app-b67f4.web.app",
    });
  assertEquals(
    (await track({ event: "view", referrer: "https://x.com/a" })).status,
    200,
  );
  assertEquals(
    (await track({ event: "view", referrer: "https://x.com/a" })).status,
    200,
  );
  assertEquals((await track({ event: "share", channel: "x" })).status, 200);
  assertEquals((await track({ event: "cta_click" })).status, 200);
  assertEquals((await track({ event: "share", channel: "mail" })).status, 400);
  assertEquals((await track({ event: "delete" })).status, 400);
  assertEquals(events.size, 3);
  const view = [...events.values()].find((e) => e.event === "view");
  assertEquals(view?.referrerHost, "x.com");
});

Deno.test("rejects missing, malformed and unpublished posts", async () => {
  const { store } = memoryStore(false);
  const bad = await handleBlogEngageAction({
    action: "blog.engage.like",
    body: { post_id: "abc" },
    headers: headers("203.0.113.5"),
    store,
    hashSecret: "secret",
  });
  assertEquals(bad.status, 400);
  const hidden = await handleBlogEngageAction({
    action: "blog.engage.like",
    body: { post_id: POST },
    headers: headers("203.0.113.5"),
    store,
    hashSecret: "secret",
  });
  assertEquals(hidden.status, 404);
});

Deno.test("impressions record only published posts once per visitor and day", async () => {
  const { store, impressions } = memoryStore();
  const run = (ids: unknown, ip = "203.0.113.5") =>
    handleBlogEngageAction({
      action: "blog.engage.impressions",
      body: { post_ids: ids },
      headers: headers(ip),
      store,
      hashSecret: "secret",
    });
  const first = await run([POST, POST2, HIDDEN, "bad", POST]);
  assertEquals(first.payload, { success: true, recorded: 2 });
  await run([POST]);
  assertEquals(impressions.size, 2);
  await run([POST], "198.51.100.7");
  assertEquals(impressions.size, 3);
  assertEquals((await run([])).status, 400);
  assertEquals((await run("not-an-array")).status, 400);
});
