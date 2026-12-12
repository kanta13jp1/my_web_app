// 国民民主党 党代表発表（自治体議員・候補者擁立数）トラッカー
// (docs/X_TRACKER_SERIES_PLAYBOOK.md の系列追加手順に準拠したデータ取り込み側)
// 党代表公式サイト https://tamakinet.jp/ トップページに埋め込まれた
// 党代表 X 投稿フィードから、
// 「国民民主党所属の自治体議員、昨日時点で ・現職N名 ・新人、元職の候補者M名」
// 形式の発表を決定的に抽出し、hub_data スナップショットとして保存する。
// アプリ側の固定値 (lib/data/kokumin_representative_announcement.dart) は
// このスナップショットの publishedOn が新しい場合にだけ差し替える想定で、
// Dart 側の resolver が鮮度判定を行う。
//
// 厳密性の方針:
// - 現職数と新人・元職候補者数の両方が同一投稿内から読み取れない場合は
//   null を返し、推測値で埋めることは決してしない。
// - publishedOn は投稿ステータス ID (Snowflake) から決定的に復元する。
//   ID が無い投稿は日付を確定できないため対象外とする。
// - 取得やパースに失敗した場合は例外として表面化させ、古いスナップショットを
//   新しいものとして提示することはしない (persist は呼ばれない)。

import {
  decodeHtml,
  stripTags,
  toAsciiDigits,
} from "./official_site_parsers.ts";
import {
  type HubDataRow,
  type JsonRecord,
  type LocalElectionHubStore,
  stableStringify,
} from "./snapshot_history.ts";

export const KOKUMIN_ANNOUNCEMENT_SOURCE_URL = "https://tamakinet.jp/";
export const KOKUMIN_OFFICIAL_SITE_URL = "https://tamakinet.jp/";
export const KOKUMIN_ANNOUNCEMENT_DATASET =
  "kokumin_representative_announcement";
export const KOKUMIN_DATASET_SOURCE = "local-election-intelligence";
export const KOKUMIN_TRACKER_VARIANT = "kokumin_announcement_tracker";
export const KOKUMIN_SNAPSHOT_SCHEMA_VERSION = 1;
// 党代表発表系列を通じた全国自治体議員の目標値。
// 2026-11-22 の発表でも「700名目標」と明示された standing な目標であり、
// 個別の発表文に含まれない場合も系列の属性として保持する。
export const KOKUMIN_NATIONWIDE_MEMBER_TARGET = 700;
export const KOKUMIN_NOMINATION_METRIC_LABEL = "新人・元職";

export interface KokuminAnnouncementSnapshot {
  publishedOn: string;
  incumbentCount: number;
  newcomerNominationCount: number;
  nominationMetricLabel: string;
  nationwideMemberTarget: number;
  originalPostUrl: string;
  officialSiteUrl: string;
  sourceUrl: string;
}

export interface KokuminAnnouncementDiff {
  hasChanges: boolean;
  incumbentDelta: number;
  newcomerNominationDelta: number;
  publishedOnBefore: string;
  publishedOnAfter: string;
}

export interface PersistKokuminAnnouncementResult {
  dataset: string;
  datasetVersion: string;
  snapshotHash: string;
  previousSnapshotId: string | null;
  previousSnapshotHash: string | null;
  baselineCreated: boolean;
  snapshotCreated: boolean;
  deduplicated: boolean;
  hasChanges: boolean;
  incumbentDelta: number;
  newcomerNominationDelta: number;
  snapshotRow: HubDataRow;
}

function normalizeText(rawHtml: string): string {
  return toAsciiDigits(decodeHtml(stripTags(rawHtml)))
    .replace(/[\s\u3000]+/g, " ")
    .trim();
}

const X_EPOCH_MS = 1288834974657n;
const JST_OFFSET_MS = 9 * 60 * 60 * 1000;

/// X のステータス ID (Snowflake) から投稿日 (JST, YYYY-MM-DD) を復元する。
/// ID に埋め込まれた生成時刻に基づく決定的な変換で、推測は含まない。
export function publishedOnFromXStatusId(statusId: string): string | null {
  if (!/^\d{10,}$/.test(statusId)) return null;
  let postedMs: number;
  try {
    postedMs = Number((BigInt(statusId) >> 22n) + X_EPOCH_MS);
  } catch {
    return null;
  }
  if (!Number.isFinite(postedMs) || postedMs <= 0) return null;
  const jst = new Date(postedMs + JST_OFFSET_MS);
  const year = jst.getUTCFullYear();
  if (year < 2020 || year > 2100) return null;
  const month = String(jst.getUTCMonth() + 1).padStart(2, "0");
  const day = String(jst.getUTCDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

function parseCount(raw: string | undefined): number | null {
  if (!raw) return null;
  const value = Number.parseInt(raw, 10);
  if (!Number.isSafeInteger(value) || value <= 0 || value >= 100000) {
    return null;
  }
  return value;
}

interface StatusAnchor {
  statusId: string;
  start: number;
  end: number;
}

/// フィード内の党代表投稿ステータス URL を出現順に列挙する。
/// 同一投稿への重複リンクは最初の出現だけを境界として扱う。
function collectStatusAnchors(html: string): StatusAnchor[] {
  const statusRe =
    /(?:twitter\.com|x\.com)\/tamakiyuichiro\/status\/(\d+)/g;
  const anchors: StatusAnchor[] = [];
  const seen = new Set<string>();
  for (const match of html.matchAll(statusRe)) {
    const statusId = match[1] ?? "";
    if (!statusId || seen.has(statusId)) continue;
    seen.add(statusId);
    const start = match.index ?? 0;
    anchors.push({ statusId, start, end: start + match[0].length });
  }
  return anchors;
}

interface AnnouncementCandidate {
  statusId: string;
  figures: AnnouncementFigures;
}

/// ステータス URL 間のテキストセグメントから発表候補を抽出する。
/// 埋め込み形式には2系統ある: 公式サイトのフィードはヘッダー
/// (著者リンク・時刻リンク) が本文に先行し、Twitter 公式埋め込みは
/// 本文の直後に著者行「— 氏名 (@ハンドル)」と日付リンクが続く。
/// セグメント末尾側に現れるハンドルのうち、括弧付きの
/// (@tamakiyuichiro) は公式埋め込みの著者行に固有のため、それを含む
/// セグメントは後続リンクの投稿に帰属させる。含まないセグメント
/// (公式サイト形式: 本文の後に次投稿のヘッダーが続く) は先行リンクの
/// 投稿に帰属させる。
function extractAnnouncementCandidates(
  html: string,
): AnnouncementCandidate[] {
  const anchors = collectStatusAnchors(html);
  if (anchors.length === 0) return [];

  const segments: { text: string; before: number; after: number }[] = [];
  segments.push({
    text: normalizeText(html.slice(0, anchors[0].start)),
    before: -1,
    after: 0,
  });
  for (let i = 1; i < anchors.length; i++) {
    segments.push({
      text: normalizeText(html.slice(anchors[i - 1].end, anchors[i].start)),
      before: i - 1,
      after: i,
    });
  }
  segments.push({
    text: normalizeText(html.slice(anchors[anchors.length - 1].end)),
    before: anchors.length - 1,
    after: -1,
  });

  const candidates: AnnouncementCandidate[] = [];
  for (const segment of segments) {
    const figures = parseAnnouncementFigures(segment.text);
    if (!figures) continue;
    let ownerIndex: number;
    if (segment.before < 0) {
      ownerIndex = segment.after;
    } else if (segment.after < 0) {
      ownerIndex = segment.before;
    } else if (segment.text.includes("(@tamakiyuichiro)")) {
      ownerIndex = segment.after;
    } else {
      ownerIndex = segment.before;
    }
    if (ownerIndex < 0) continue;
    candidates.push({ statusId: anchors[ownerIndex].statusId, figures });
  }
  return candidates;
}

interface AnnouncementFigures {
  incumbentCount: number;
  newcomerNominationCount: number;
}

/// 投稿本文から発表数値を厳密に抽出する。文脈 (自治体議員) と
/// 現職数・新人元職候補者数の両方が揃わない場合は null。
function parseAnnouncementFigures(text: string): AnnouncementFigures | null {
  if (!text.includes("自治体議員")) return null;

  const incumbentMatch = text.match(/現職\s*(\d{1,6})\s*名/);
  const incumbentCount = parseCount(incumbentMatch?.[1]);
  if (incumbentCount === null) return null;

  const newcomerMatch = text.match(
    /新人\s*[、,]\s*元職の候補者\s*(\d{1,6})\s*名/,
  ) ?? text.match(/新人\s*・\s*元職(?:の候補者)?\s*(\d{1,6})\s*[名人]/);
  const newcomerNominationCount = parseCount(newcomerMatch?.[1]);
  if (newcomerNominationCount === null) return null;

  return { incumbentCount, newcomerNominationCount };
}

function buildAnnouncementSnapshot(
  statusId: string,
  figures: AnnouncementFigures,
  sourceUrl: string,
): KokuminAnnouncementSnapshot | null {
  const publishedOn = publishedOnFromXStatusId(statusId);
  if (!publishedOn) return null;

  return {
    publishedOn,
    incumbentCount: figures.incumbentCount,
    newcomerNominationCount: figures.newcomerNominationCount,
    nominationMetricLabel: KOKUMIN_NOMINATION_METRIC_LABEL,
    nationwideMemberTarget: KOKUMIN_NATIONWIDE_MEMBER_TARGET,
    originalPostUrl: `https://x.com/tamakiyuichiro/status/${statusId}`,
    officialSiteUrl: KOKUMIN_OFFICIAL_SITE_URL,
    sourceUrl,
  };
}

/// 公式サイト埋め込みフィード HTML から最新の党代表発表を抽出する。
/// 発表形式の投稿が複数ある場合はステータス ID が最大 (= 最新) のものを返す。
/// 厳密に読み取れる発表が無ければ null。
export function parseKokuminAnnouncementHtml(
  html: string,
  sourceUrl = KOKUMIN_ANNOUNCEMENT_SOURCE_URL,
): KokuminAnnouncementSnapshot | null {
  let latest: { statusId: string; snapshot: KokuminAnnouncementSnapshot } | null =
    null;
  for (const candidate of extractAnnouncementCandidates(html)) {
    const snapshot = buildAnnouncementSnapshot(
      candidate.statusId,
      candidate.figures,
      sourceUrl,
    );
    if (!snapshot) continue;
    if (!latest || BigInt(candidate.statusId) > BigInt(latest.statusId)) {
      latest = { statusId: candidate.statusId, snapshot };
    }
  }
  return latest?.snapshot ?? null;
}

/// fetchText を注入して公式サイトから最新発表を取得する。
/// 取得失敗は fetchText 側の例外として、パース不能は Error として表面化する。
/// どちらも古い値を新しい発表として返すことはない。
export async function fetchKokuminAnnouncementSnapshot(
  fetchTextFn: (url: string) => Promise<string>,
): Promise<KokuminAnnouncementSnapshot> {
  const html = await fetchTextFn(KOKUMIN_ANNOUNCEMENT_SOURCE_URL);
  const snapshot = parseKokuminAnnouncementHtml(
    html,
    KOKUMIN_ANNOUNCEMENT_SOURCE_URL,
  );
  if (!snapshot) {
    throw new Error(
      "Kokumin representative announcement could not be parsed from the official site feed.",
    );
  }
  return snapshot;
}

export async function hashKokuminAnnouncementSnapshot(
  snapshot: KokuminAnnouncementSnapshot,
): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(stableStringify(snapshot)),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

export function computeKokuminAnnouncementDiff(
  previous: KokuminAnnouncementSnapshot,
  current: KokuminAnnouncementSnapshot,
): KokuminAnnouncementDiff {
  const incumbentDelta = current.incumbentCount - previous.incumbentCount;
  const newcomerNominationDelta = current.newcomerNominationCount -
    previous.newcomerNominationCount;
  return {
    hasChanges: previous.publishedOn !== current.publishedOn ||
      incumbentDelta !== 0 ||
      newcomerNominationDelta !== 0,
    incumbentDelta,
    newcomerNominationDelta,
    publishedOnBefore: previous.publishedOn,
    publishedOnAfter: current.publishedOn,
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

export function parseKokuminAnnouncementSnapshotRecord(
  value: unknown,
): KokuminAnnouncementSnapshot | null {
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;
  const r = value as JsonRecord;
  const incumbentCount = asNonNegativeInt(r.incumbentCount);
  const newcomerNominationCount = asNonNegativeInt(r.newcomerNominationCount);
  const nationwideMemberTarget = asNonNegativeInt(r.nationwideMemberTarget);
  if (
    typeof r.publishedOn !== "string" ||
    !/^\d{4}-\d{2}-\d{2}$/.test(r.publishedOn) ||
    incumbentCount === null ||
    newcomerNominationCount === null ||
    nationwideMemberTarget === null ||
    typeof r.originalPostUrl !== "string" ||
    typeof r.officialSiteUrl !== "string" ||
    typeof r.sourceUrl !== "string"
  ) {
    return null;
  }
  return {
    publishedOn: r.publishedOn,
    incumbentCount,
    newcomerNominationCount,
    nominationMetricLabel: asString(r.nominationMetricLabel) ||
      KOKUMIN_NOMINATION_METRIC_LABEL,
    nationwideMemberTarget,
    originalPostUrl: r.originalPostUrl,
    officialSiteUrl: r.officialSiteUrl,
    sourceUrl: r.sourceUrl,
  };
}

export async function persistKokuminAnnouncementSnapshot(
  store: LocalElectionHubStore,
  snapshot: KokuminAnnouncementSnapshot,
  observedAt = new Date().toISOString(),
): Promise<PersistKokuminAnnouncementResult> {
  const snapshotHash = await hashKokuminAnnouncementSnapshot(snapshot);
  const datasetVersion = `v${KOKUMIN_SNAPSHOT_SCHEMA_VERSION}-${
    snapshotHash.slice(0, 16)
  }`;
  const latestRow = await store.getLatestSnapshot(KOKUMIN_ANNOUNCEMENT_DATASET);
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
      dataset: KOKUMIN_ANNOUNCEMENT_DATASET,
      dataset_source: KOKUMIN_DATASET_SOURCE,
      dataset_version: datasetVersion,
      dataset_schema_version: KOKUMIN_SNAPSHOT_SCHEMA_VERSION,
      snapshot_hash: snapshotHash,
      previous_snapshot_id: previousSnapshotId,
      previous_snapshot_hash: previousSnapshotHash,
      observed_at: observedAt,
      snapshot,
      is_baseline: previousRow === null,
      created_by: KOKUMIN_DATASET_SOURCE,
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
    ? parseKokuminAnnouncementSnapshotRecord(previousRow.metadata.snapshot)
    : null;
  if (!previousSnapshot || !previousSnapshotId || !previousSnapshotHash) {
    return {
      dataset: KOKUMIN_ANNOUNCEMENT_DATASET,
      datasetVersion,
      snapshotHash,
      previousSnapshotId: null,
      previousSnapshotHash: null,
      baselineCreated: snapshotCreated && previousSnapshotId === null,
      snapshotCreated,
      deduplicated: !snapshotCreated,
      hasChanges: false,
      incumbentDelta: 0,
      newcomerNominationDelta: 0,
      snapshotRow,
    };
  }

  const diff = computeKokuminAnnouncementDiff(previousSnapshot, snapshot);
  return {
    dataset: KOKUMIN_ANNOUNCEMENT_DATASET,
    datasetVersion,
    snapshotHash,
    previousSnapshotId,
    previousSnapshotHash,
    baselineCreated: false,
    snapshotCreated,
    deduplicated: !snapshotCreated,
    hasChanges: diff.hasChanges,
    incumbentDelta: diff.incumbentDelta,
    newcomerNominationDelta: diff.newcomerNominationDelta,
    snapshotRow,
  };
}
