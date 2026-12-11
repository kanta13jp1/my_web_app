// いのちの党 地方議員トラッカー (docs/X_TRACKER_SERIES_PLAYBOOK.md 準拠)
// 公式ページ https://inochinoto.jp/member/ (単一静的 HTML) から
// 現職自治体議員・公認候補予定者・衆参国会議員数を決定的に抽出し、
// 差分発生時のみ HITL 候補キュー (pending_approval) へ data_report 候補を生成する。
// れいわ新選組トラッカー (reiwa_tracker.ts) を雛形に作成。れいわ公式サイトの
// TLS 証明書が 2026-11-30 に失効して取得不能となったため、接続先を
// いのちの党へ切り替えた。

import { buildXPostCandidateMetadata } from "../growth-hub/x_post_candidate.ts";
import {
  decodeHtml,
  isPrefectureName,
  PREFECTURES,
  stripTags,
  toAsciiDigits,
} from "./official_site_parsers.ts";
import {
  type HubDataRow,
  type JsonRecord,
  type LocalElectionHubStore,
  stableStringify,
} from "./snapshot_history.ts";

export const INOCHINOTO_MEMBER_PAGE_URL = "https://inochinoto.jp/member/";
export const INOCHINOTO_DATASET = "inochinoto_local_members";
export const INOCHINOTO_DATASET_SOURCE = "local-election-intelligence";
export const INOCHINOTO_TRACKER_VARIANT = "inochinoto_member_tracker";
export const INOCHINOTO_SNAPSHOT_SCHEMA_VERSION = 1;
export const INOCHINOTO_MINIMUM_EXPECTED_LOCAL_MEMBERS = 20;

export interface InochinotoLocalMemberRecord {
  profileUrl: string;
  slug: string;
  prefecture: string;
  block: string;
  assemblyLabel: string;
}

export interface InochinotoScheduledCandidateRecord {
  profileUrl: string;
  slug: string;
  caption: string;
}

export interface InochinotoPrefectureTally {
  prefecture: string;
  count: number;
}

export interface InochinotoBlockTally {
  block: string;
  count: number;
}

export interface InochinotoMemberSnapshot {
  sourceUrl: string;
  localMembers: number;
  scheduledCandidates: number;
  houseOfRepresentatives: number;
  houseOfCouncillors: number;
  activePrefectureCount: number;
  blocks: InochinotoBlockTally[];
  prefectures: InochinotoPrefectureTally[];
  members: InochinotoLocalMemberRecord[];
  candidates: InochinotoScheduledCandidateRecord[];
}

export interface InochinotoPrefectureDelta {
  prefecture: string;
  before: number;
  after: number;
  delta: number;
}

export interface InochinotoSnapshotDiff {
  hasChanges: boolean;
  localMembersDelta: number;
  scheduledCandidatesDelta: number;
  activePrefectureDelta: number;
  prefectureDeltas: InochinotoPrefectureDelta[];
  addedMembers: InochinotoLocalMemberRecord[];
  removedMembers: InochinotoLocalMemberRecord[];
  addedCandidates: InochinotoScheduledCandidateRecord[];
  removedCandidates: InochinotoScheduledCandidateRecord[];
}

export interface PersistInochinotoSnapshotResult {
  dataset: string;
  datasetVersion: string;
  snapshotHash: string;
  previousSnapshotId: string | null;
  previousSnapshotHash: string | null;
  baselineCreated: boolean;
  snapshotCreated: boolean;
  deduplicated: boolean;
  hasChanges: boolean;
  candidateCount: number;
  candidatesCreated: number;
  snapshotRow: HubDataRow;
  candidateRows: HubDataRow[];
}

function normalizeText(rawHtml: string): string {
  return toAsciiDigits(decodeHtml(stripTags(rawHtml)))
    .replace(/[\s\u3000]+/g, " ")
    .trim();
}

export function normalizeInochinotoProfileUrl(rawHref: string): string {
  const trimmed = decodeHtml(rawHref).trim();
  if (!trimmed) return "";
  let resolved = trimmed;
  if (trimmed.startsWith("/")) {
    resolved = `https://inochinoto.jp${trimmed}`;
  } else if (!/^https?:\/\//i.test(trimmed)) {
    resolved = `https://inochinoto.jp/${trimmed}`;
  }
  return resolved.split("#")[0].split("?")[0];
}

export function extractInochinotoProfileSlug(profileUrl: string): string {
  try {
    const url = new URL(profileUrl);
    const segments = url.pathname.split("/").filter(Boolean);
    if (segments.length > 0) {
      return segments[segments.length - 1];
    }
    return url.hostname;
  } catch {
    return profileUrl.replace(/[^A-Za-z0-9._-]+/g, "_");
  }
}

function extractLastWhitelistPrefecture(value: string): string {
  let found = "";
  let foundIndex = -1;
  for (const prefecture of PREFECTURES) {
    const idx = value.lastIndexOf(prefecture);
    if (idx > foundIndex) {
      foundIndex = idx;
      found = prefecture;
    }
  }
  return found;
}

function resolvePrefectureFromContext(
  caption: string,
  currentPref: string,
  currentBlock: string,
): string {
  const capMatch = caption.match(
    /^(北海道|東京都|京都府|大阪府|[^\s・]{2,3}県)/,
  );
  if (capMatch && isPrefectureName(capMatch[1])) {
    return capMatch[1];
  }
  if (currentPref) {
    const normalizedPref = currentPref === "東京" ? "東京都" : currentPref;
    if (isPrefectureName(normalizedPref)) {
      return normalizedPref;
    }
    // いのちの党ページでは一部メンバーの氏名段落が都道府県見出しとして
    // 誤認され、currentPref が人名・自治体名を含む文字列に汚染される。
    // 47 都道府県ホワイトリストに無い値はそのまま採用せず、文字列中に
    // 含まれる最後の都道府県名 (本来の見出し) を回復する。
    const contained = extractLastWhitelistPrefecture(currentPref);
    if (contained) {
      return contained;
    }
  }
  if (currentBlock === "東京") return "東京都";
  if (currentBlock === "北海道") return "北海道";
  return "";
}

function parseScheduledCandidateSlice(
  candidateHtml: string,
): InochinotoScheduledCandidateRecord[] {
  const seen = new Set<string>();
  const records: InochinotoScheduledCandidateRecord[] = [];
  const figRe = /<figure\b[^>]*>([\s\S]*?)<\/figure>/gi;
  for (const match of candidateHtml.matchAll(figRe)) {
    const inner = match[1] ?? "";
    const hrefMatch = inner.match(/href=["']([^"']+)["']/i);
    const profileUrl = normalizeInochinotoProfileUrl(hrefMatch?.[1] ?? "");
    if (!profileUrl || seen.has(profileUrl)) continue;
    seen.add(profileUrl);
    const capMatch = inner.match(/<figcaption\b[^>]*>([\s\S]*?)<\/figcaption>/i);
    const caption = normalizeText(capMatch?.[1] ?? "");
    records.push({
      profileUrl,
      slug: extractInochinotoProfileSlug(profileUrl),
      caption,
    });
  }
  records.sort((a, b) => a.profileUrl.localeCompare(b.profileUrl));
  return records;
}

export function parseInochinotoMemberPageHtml(
  html: string,
  sourceUrl = INOCHINOTO_MEMBER_PAGE_URL,
  options: { minimumExpectedLocalMembers?: number } = {},
): InochinotoMemberSnapshot | null {
  const h2Matches: Array<{ start: number; end: number; title: string }> = [];
  const h2Re = /<h2\b[^>]*>([\s\S]*?)<\/h2>/gi;
  for (const m of html.matchAll(h2Re)) {
    const start = m.index ?? -1;
    if (start < 0) continue;
    h2Matches.push({
      start,
      end: start + m[0].length,
      title: normalizeText(m[1] ?? ""),
    });
  }

  const shugiinH2 = h2Matches.find((h) => h.title === "衆議院議員");
  const sangiinH2 = h2Matches.find((h) => h.title === "参議院議員");
  const localH2 = h2Matches.find((h) => h.title.includes("いのちの党の自治体議員"));
  const candH2 = h2Matches.find((h) => h.title.includes("自治体議員選挙"));
  if (!localH2 || !candH2 || candH2.start <= localH2.end) {
    return null;
  }

  const komonH2 = h2Matches.find((h) =>
    h.start > candH2.end && h.title.includes("顧問")
  );

  let houseOfRepresentatives = 0;
  if (shugiinH2 && sangiinH2 && sangiinH2.start > shugiinH2.end) {
    const slice = html.slice(shugiinH2.end, sangiinH2.start);
    houseOfRepresentatives = (slice.match(/<figure\b/gi) ?? []).length;
  }

  let houseOfCouncillors = 0;
  if (sangiinH2 && localH2.start > sangiinH2.end) {
    const slice = html.slice(sangiinH2.end, localH2.start);
    houseOfCouncillors = (slice.match(/<figure\b/gi) ?? []).length;
  }

  const localSlice = html.slice(localH2.end, candH2.start);
  const candSlice = html.slice(
    candH2.end,
    komonH2 ? komonH2.start : html.length,
  );

  const tokenRe =
    /(<h2\b[^>]*>[\s\S]*?<\/h2>)|(<p\b[^>]*>\s*<strong\b[^>]*>[^<]*<\/strong>\s*<\/p>)|(<figure\b[^>]*>[\s\S]*?<\/figure>(?:\s*<p\b[^>]*>(?!\s*<strong\b)([\s\S]*?)<\/p>)?)/gi;

  let currentBlock = "";
  let currentPref = "";
  const seenUrls = new Set<string>();
  const members: InochinotoLocalMemberRecord[] = [];
  const blockCounts = new Map<string, number>();
  const blockOrder: string[] = [];
  const prefCounts = new Map<string, number>();

  for (const m of localSlice.matchAll(tokenRe)) {
    const h2Tok = m[1];
    const prefTok = m[2];
    const figTok = m[3];
    const siblingParagraph = m[4] ?? "";

    if (h2Tok) {
      const heading = normalizeText(h2Tok);
      if (heading && !heading.includes("いのちの党の自治体議員")) {
        currentBlock = heading;
        currentPref = "";
        if (!blockCounts.has(currentBlock)) {
          blockOrder.push(currentBlock);
          blockCounts.set(currentBlock, 0);
        }
      }
      continue;
    }

    if (prefTok) {
      currentPref = normalizeText(prefTok);
      continue;
    }

    if (figTok) {
      const hrefMatch = figTok.match(/href=["']([^"']+)["']/i);
      const profileUrl = normalizeInochinotoProfileUrl(hrefMatch?.[1] ?? "");
      if (!profileUrl || seenUrls.has(profileUrl)) continue;
      seenUrls.add(profileUrl);

      const capMatch = figTok.match(
        /<figcaption\b[^>]*>([\s\S]*?)<\/figcaption>/i,
      );
      const figCaption = normalizeText(capMatch?.[1] ?? "");
      const assemblyLabel = figCaption || normalizeText(siblingParagraph);
      const prefecture = resolvePrefectureFromContext(
        assemblyLabel,
        currentPref,
        currentBlock,
      );
      if (!prefecture || !currentBlock) {
        return null;
      }

      members.push({
        profileUrl,
        slug: extractInochinotoProfileSlug(profileUrl),
        prefecture,
        block: currentBlock,
        assemblyLabel,
      });
      blockCounts.set(currentBlock, (blockCounts.get(currentBlock) ?? 0) + 1);
      prefCounts.set(prefecture, (prefCounts.get(prefecture) ?? 0) + 1);
    }
  }

  const minLocal = options.minimumExpectedLocalMembers ??
    INOCHINOTO_MINIMUM_EXPECTED_LOCAL_MEMBERS;
  if (members.length < minLocal) {
    return null;
  }

  members.sort((a, b) => a.profileUrl.localeCompare(b.profileUrl));
  const candidates = parseScheduledCandidateSlice(candSlice);
  const blocks: InochinotoBlockTally[] = blockOrder.map((block) => ({
    block,
    count: blockCounts.get(block) ?? 0,
  }));
  const prefectures: InochinotoPrefectureTally[] = Array.from(prefCounts.entries())
    .map(([prefecture, count]) => ({ prefecture, count }))
    .sort((a, b) =>
      b.count - a.count || a.prefecture.localeCompare(b.prefecture, "ja")
    );

  return {
    sourceUrl,
    localMembers: members.length,
    scheduledCandidates: candidates.length,
    houseOfRepresentatives,
    houseOfCouncillors,
    activePrefectureCount: prefectures.length,
    blocks,
    prefectures,
    members,
    candidates,
  };
}

export async function hashInochinotoSnapshot(
  snapshot: InochinotoMemberSnapshot,
): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(stableStringify(snapshot)),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

function formatCount(value: number): string {
  return value.toLocaleString("en-US");
}

function signed(value: number): string {
  return value > 0 ? `+${formatCount(value)}` : formatCount(value);
}

export function computeInochinotoDiff(
  previous: InochinotoMemberSnapshot,
  current: InochinotoMemberSnapshot,
): InochinotoSnapshotDiff {
  const prevPrefMap = new Map(
    previous.prefectures.map((p) => [p.prefecture, p.count]),
  );
  const currPrefMap = new Map(
    current.prefectures.map((p) => [p.prefecture, p.count]),
  );
  const allPrefs = Array.from(
    new Set([...prevPrefMap.keys(), ...currPrefMap.keys()]),
  );
  const prefectureDeltas: InochinotoPrefectureDelta[] = allPrefs
    .map((prefecture) => {
      const before = prevPrefMap.get(prefecture) ?? 0;
      const after = currPrefMap.get(prefecture) ?? 0;
      return { prefecture, before, after, delta: after - before };
    })
    .filter((d) => d.delta !== 0)
    .sort((a, b) =>
      Math.abs(b.delta) - Math.abs(a.delta) ||
      a.prefecture.localeCompare(b.prefecture, "ja")
    );

  const prevMemberMap = new Map(
    previous.members.map((m) => [m.profileUrl, m]),
  );
  const currMemberMap = new Map(
    current.members.map((m) => [m.profileUrl, m]),
  );
  const addedMembers = current.members.filter((m) =>
    !prevMemberMap.has(m.profileUrl)
  );
  const removedMembers = previous.members.filter((m) =>
    !currMemberMap.has(m.profileUrl)
  );

  const prevCandMap = new Map(
    previous.candidates.map((c) => [c.profileUrl, c]),
  );
  const currCandMap = new Map(
    current.candidates.map((c) => [c.profileUrl, c]),
  );
  const addedCandidates = current.candidates.filter((c) =>
    !prevCandMap.has(c.profileUrl)
  );
  const removedCandidates = previous.candidates.filter((c) =>
    !currCandMap.has(c.profileUrl)
  );

  const localMembersDelta = current.localMembers - previous.localMembers;
  const scheduledCandidatesDelta = current.scheduledCandidates -
    previous.scheduledCandidates;
  const activePrefectureDelta = current.activePrefectureCount -
    previous.activePrefectureCount;

  const hasChanges = localMembersDelta !== 0 ||
    scheduledCandidatesDelta !== 0 ||
    activePrefectureDelta !== 0 ||
    prefectureDeltas.length > 0 ||
    addedMembers.length > 0 ||
    removedMembers.length > 0 ||
    addedCandidates.length > 0 ||
    removedCandidates.length > 0;

  return {
    hasChanges,
    localMembersDelta,
    scheduledCandidatesDelta,
    activePrefectureDelta,
    prefectureDeltas,
    addedMembers,
    removedMembers,
    addedCandidates,
    removedCandidates,
  };
}

export function buildInochinotoTrackerCandidateMetadata(
  current: InochinotoMemberSnapshot,
  previous: InochinotoMemberSnapshot | null,
  options: {
    snapshotObservationId: string;
    snapshotHash: string;
    previousSnapshotHash: string | null;
    datasetVersion: string;
    observedAt: string;
    targetUrl?: string;
  },
): JsonRecord | null {
  if (!previous || !options.previousSnapshotHash) return null;
  const diff = computeInochinotoDiff(previous, current);
  if (!diff.hasChanges) return null;

  const prefChangeLines = diff.prefectureDeltas.slice(0, 5).map((d) =>
    `・${d.prefecture}: ${formatCount(d.before)}→${formatCount(d.after)}人 (${signed(d.delta)})`
  );

  const zeroPrefGap = 47 - current.activePrefectureCount;
  const leadLines = [
    "いのちの党 地方議員データ集計・更新",
    "",
    `取得日時: ${options.observedAt}`,
    `現職自治体議員: ${formatCount(previous.localMembers)}→${formatCount(current.localMembers)}人 (${signed(diff.localMembersDelta)})`,
    `在籍都道府県: ${current.activePrefectureCount}/47県 (${signed(diff.activePrefectureDelta)})・未進出 ${zeroPrefGap}県`,
    `公認候補予定者: ${formatCount(previous.scheduledCandidates)}→${formatCount(current.scheduledCandidates)}件・国会議員 衆${current.houseOfRepresentatives}/参${current.houseOfCouncillors}`,
  ];
  if (prefChangeLines.length > 0) {
    leadLines.push("", "増減のあった都道府県:", ...prefChangeLines);
  }
  leadLines.push(
    "",
    "数字はいのちの党公式サイト掲載の所属一覧から自動集計した実測値です。",
  );
  const lead = leadLines.join("\n");

  const memberLines = (
    title: string,
    items: readonly InochinotoLocalMemberRecord[],
  ): string[] => {
    if (items.length === 0) return [];
    const shown = items.slice(0, 10).map((m) =>
      `・${m.assemblyLabel || m.prefecture} (${m.slug})`
    );
    if (items.length > 10) {
      shown.push(`…ほか ${items.length - 10}人`);
    }
    return [`${title} (${items.length}人):`, ...shown];
  };

  const candLines = (
    title: string,
    items: readonly InochinotoScheduledCandidateRecord[],
  ): string[] => {
    if (items.length === 0) return [];
    return [
      `${title} (${items.length}件):`,
      ...items.slice(0, 5).map((c) => `・${c.caption || c.slug}`),
    ];
  };

  const topPrefs = current.prefectures.slice(0, 8).map((p, idx) =>
    `${idx + 1}. ${p.prefecture}: ${formatCount(p.count)}人`
  );

  const reply1 = [
    "いのちの党 自治体議員 異動・都道府県別内訳",
    "",
    ...memberLines("新規掲載", diff.addedMembers),
    ...memberLines("掲載終了", diff.removedMembers),
    ...candLines("公認候補予定者 追加", diff.addedCandidates),
    ...candLines("公認候補予定者 更新・終了", diff.removedCandidates),
    "",
    "議員数上位都道府県:",
    ...topPrefs,
  ].join("\n").replace(/\n{3,}/g, "\n\n");

  const targetUrl = options.targetUrl ??
    "https://my-web-app-b67f4.web.app/local-election-700?utm_source=x&utm_medium=data_report&utm_campaign=first_user_growth&utm_content=inochinoto_member_tracker";
  const reply2 = [
    "いのちの党公式サイト（所属一覧）の定点観測レポートです。",
    `公式出典: ${current.sourceUrl}`,
    `ダッシュボード: ${targetUrl}`,
  ].join("\n");

  const common = buildXPostCandidateMetadata({
    action: "x.post",
    text: lead,
    replyTexts: [reply1, reply2],
    source: INOCHINOTO_DATASET_SOURCE,
    route: "local-election-intelligence.inochinotoMemberTracker",
    variant: INOCHINOTO_TRACKER_VARIANT,
    contentKind: INOCHINOTO_TRACKER_VARIANT,
    contentArchetype: "data_report",
    linkInReply: true,
    ownerUserId: "service_role",
  }, {
    candidateKey: `inochinoto-member-tracker:${
      options.previousSnapshotHash.slice(0, 12)
    }:${options.snapshotHash.slice(0, 12)}`,
    candidateType: INOCHINOTO_TRACKER_VARIANT,
    sourceKind: "inochinoto_member_snapshot",
    sourceUrls: [current.sourceUrl],
    createdBy: INOCHINOTO_DATASET_SOURCE,
    now: new Date(options.observedAt),
  });

  return {
    ...common,
    dataset: INOCHINOTO_DATASET,
    dataset_source: INOCHINOTO_DATASET_SOURCE,
    dataset_version: options.datasetVersion,
    snapshot_observation_id: options.snapshotObservationId,
    dataset_snapshot_hash: options.snapshotHash,
    observed_at: options.observedAt,
    requires_human_approval: true,
    auto_publish: false,
    user_id: "service_role",
    inochinoto_summary: {
      local_members: current.localMembers,
      scheduled_candidates: current.scheduledCandidates,
      active_prefecture_count: current.activePrefectureCount,
      local_members_delta: diff.localMembersDelta,
    },
  };
}

function asString(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

function asNonNegativeInt(value: unknown): number | null {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0
    ? value
    : null;
}

function parseInochinotoSnapshotRecord(
  value: unknown,
): InochinotoMemberSnapshot | null {
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;
  const r = value as JsonRecord;
  const localMembers = asNonNegativeInt(r.localMembers);
  const scheduledCandidates = asNonNegativeInt(r.scheduledCandidates);
  const houseOfRepresentatives = asNonNegativeInt(r.houseOfRepresentatives);
  const houseOfCouncillors = asNonNegativeInt(r.houseOfCouncillors);
  const activePrefectureCount = asNonNegativeInt(r.activePrefectureCount);
  if (
    typeof r.sourceUrl !== "string" ||
    localMembers === null ||
    scheduledCandidates === null ||
    houseOfRepresentatives === null ||
    houseOfCouncillors === null ||
    activePrefectureCount === null ||
    !Array.isArray(r.blocks) ||
    !Array.isArray(r.prefectures) ||
    !Array.isArray(r.members) ||
    !Array.isArray(r.candidates)
  ) {
    return null;
  }

  const blocks: InochinotoBlockTally[] = [];
  for (const item of r.blocks) {
    if (!item || typeof item !== "object" || Array.isArray(item)) return null;
    const b = item as JsonRecord;
    const count = asNonNegativeInt(b.count);
    if (typeof b.block !== "string" || count === null) return null;
    blocks.push({ block: b.block, count });
  }

  const prefectures: InochinotoPrefectureTally[] = [];
  for (const item of r.prefectures) {
    if (!item || typeof item !== "object" || Array.isArray(item)) return null;
    const p = item as JsonRecord;
    const count = asNonNegativeInt(p.count);
    if (typeof p.prefecture !== "string" || count === null) return null;
    prefectures.push({ prefecture: p.prefecture, count });
  }

  const members: InochinotoLocalMemberRecord[] = [];
  for (const item of r.members) {
    if (!item || typeof item !== "object" || Array.isArray(item)) return null;
    const m = item as JsonRecord;
    if (
      typeof m.profileUrl !== "string" || typeof m.prefecture !== "string" ||
      typeof m.block !== "string"
    ) {
      return null;
    }
    members.push({
      profileUrl: m.profileUrl,
      slug: asString(m.slug),
      prefecture: m.prefecture,
      block: m.block,
      assemblyLabel: asString(m.assemblyLabel),
    });
  }

  const candidates: InochinotoScheduledCandidateRecord[] = [];
  for (const item of r.candidates) {
    if (!item || typeof item !== "object" || Array.isArray(item)) return null;
    const c = item as JsonRecord;
    if (typeof c.profileUrl !== "string") return null;
    candidates.push({
      profileUrl: c.profileUrl,
      slug: asString(c.slug),
      caption: asString(c.caption),
    });
  }

  return {
    sourceUrl: r.sourceUrl,
    localMembers,
    scheduledCandidates,
    houseOfRepresentatives,
    houseOfCouncillors,
    activePrefectureCount,
    blocks,
    prefectures,
    members,
    candidates,
  };
}

export async function persistInochinotoSnapshot(
  store: LocalElectionHubStore,
  snapshot: InochinotoMemberSnapshot,
  observedAt = new Date().toISOString(),
): Promise<PersistInochinotoSnapshotResult> {
  const snapshotHash = await hashInochinotoSnapshot(snapshot);
  const datasetVersion = `v${INOCHINOTO_SNAPSHOT_SCHEMA_VERSION}-${
    snapshotHash.slice(0, 16)
  }`;
  const latestRow = await store.getLatestSnapshot(INOCHINOTO_DATASET);
  const isConsecutiveRetry = latestRow != null &&
    asString(latestRow.metadata.snapshot_hash) === snapshotHash;

  let snapshotRow: HubDataRow;
  let snapshotCreated = false;
  let previousSnapshotId: string | null = null;
  let previousSnapshotHash: string | null = null;
  let previousRow: HubDataRow | null = null;

  if (isConsecutiveRetry && latestRow) {
    snapshotRow = latestRow;
    previousSnapshotId = asString(snapshotRow.metadata.previous_snapshot_id) ||
      null;
    previousSnapshotHash =
      asString(snapshotRow.metadata.previous_snapshot_hash) || null;
    if (previousSnapshotId) {
      previousRow = await store.findSnapshotById(previousSnapshotId);
    }
  } else {
    previousRow = latestRow;
    previousSnapshotId = previousRow?.id ?? null;
    previousSnapshotHash = previousRow
      ? asString(previousRow.metadata.snapshot_hash) || null
      : null;
    const insertion = await store.insertSnapshot({
      record_type: "dataset_snapshot",
      dataset: INOCHINOTO_DATASET,
      dataset_source: INOCHINOTO_DATASET_SOURCE,
      dataset_version: datasetVersion,
      dataset_schema_version: INOCHINOTO_SNAPSHOT_SCHEMA_VERSION,
      snapshot_hash: snapshotHash,
      previous_snapshot_id: previousSnapshotId,
      previous_snapshot_hash: previousSnapshotHash,
      observed_at: observedAt,
      snapshot,
      is_baseline: previousRow === null,
      created_by: INOCHINOTO_DATASET_SOURCE,
      user_id: "service_role",
    });
    snapshotRow = insertion.row;
    snapshotCreated = insertion.created;
    previousSnapshotId = asString(snapshotRow.metadata.previous_snapshot_id) ||
      null;
    previousSnapshotHash =
      asString(snapshotRow.metadata.previous_snapshot_hash) || null;
    if (
      previousSnapshotId &&
      (!previousRow || previousRow.id !== previousSnapshotId)
    ) {
      previousRow = await store.findSnapshotById(previousSnapshotId);
    } else if (!previousSnapshotId) {
      previousRow = null;
    }
  }

  const previousSnapshot = previousRow
    ? parseInochinotoSnapshotRecord(previousRow.metadata.snapshot)
    : null;
  if (!previousSnapshot || !previousSnapshotId || !previousSnapshotHash) {
    return {
      dataset: INOCHINOTO_DATASET,
      datasetVersion,
      snapshotHash,
      previousSnapshotId: null,
      previousSnapshotHash: null,
      baselineCreated: snapshotCreated && previousSnapshotId === null,
      snapshotCreated,
      deduplicated: !snapshotCreated,
      hasChanges: false,
      candidateCount: 0,
      candidatesCreated: 0,
      snapshotRow,
      candidateRows: [],
    };
  }

  const diff = computeInochinotoDiff(previousSnapshot, snapshot);
  const candidateMetadata = buildInochinotoTrackerCandidateMetadata(
    snapshot,
    previousSnapshot,
    {
      snapshotObservationId: snapshotRow.id,
      snapshotHash,
      previousSnapshotHash,
      datasetVersion,
      observedAt: asString(snapshotRow.metadata.observed_at) || observedAt,
    },
  );
  if (!candidateMetadata) {
    return {
      dataset: INOCHINOTO_DATASET,
      datasetVersion,
      snapshotHash,
      previousSnapshotId,
      previousSnapshotHash,
      baselineCreated: false,
      snapshotCreated,
      deduplicated: !snapshotCreated,
      hasChanges: diff.hasChanges,
      candidateCount: 0,
      candidatesCreated: 0,
      snapshotRow,
      candidateRows: [],
    };
  }

  const insertion = await store.insertPostCandidate(candidateMetadata);
  return {
    dataset: INOCHINOTO_DATASET,
    datasetVersion,
    snapshotHash,
    previousSnapshotId,
    previousSnapshotHash,
    baselineCreated: false,
    snapshotCreated,
    deduplicated: !snapshotCreated,
    hasChanges: diff.hasChanges,
    candidateCount: 1,
    candidatesCreated: insertion.created ? 1 : 0,
    snapshotRow,
    candidateRows: [insertion.row],
  };
}
