// 国民民主党 地方自治体選挙情報ページの候補者カウンタ トラッカー
// (docs/X_TRACKER_SERIES_PLAYBOOK.md の系列追加手順に準拠したデータ取り込み側)
// 党公式ページ https://new-kokumin.jp/election-local は、候補者・予定候補者の
// 総数と現職/新人/元職の内訳を、ページ埋め込みの候補者データベース
// (<script type="application/json" id="le-data">) から集計して表示している。
// このカウンタは公認・推薦・内定を含む党の候補者 DB のライブ集計であり、
// 公式 PDF (2026/11/27 現在) の公認のみの集計 (463 件) とは定義も時点も違う。
// 本トラッカーはそのページ DB の集計値を決定的に抽出し、hub_data
// スナップショットとして保存する。アプリ側の固定値
// (lib/data/kokumin_local_candidate_counter.dart) は、このスナップショットの
// sourceAsOf が新しい場合にだけ差し替える想定で、Dart 側の resolver が
// 鮮度判定を行う。
//
// 厳密性の方針:
// - 埋め込みデータセットの行集計と、ページ見出しカウンタ (le-dashboard) の
//   表示値が完全一致した場合だけ採用する。どちらか欠ける・食い違う場合は
//   null を返し、推測値で埋めることは決してしない。
// - sourceAsOf はページ自身の「YYYY.MM.DD現在」ラベルから決定的に取る。
//   ラベルが読めない場合は鮮度を確定できないため対象外とする。
// - 取得やパースに失敗した場合は例外として表面化させ、古いスナップショットを
//   新しいものとして提示することはしない (persist は呼ばれない)。

import { toAsciiDigits } from "./official_site_parsers.ts";
import {
  type HubDataRow,
  type JsonRecord,
  type LocalElectionHubStore,
  stableStringify,
} from "./snapshot_history.ts";

export const KOKUMIN_CANDIDATE_COUNTER_SOURCE_URL =
  "https://new-kokumin.jp/election-local";
export const KOKUMIN_CANDIDATE_COUNTER_DATASET =
  "kokumin_local_candidate_counter";
export const KOKUMIN_CANDIDATE_COUNTER_DATASET_SOURCE =
  "local-election-intelligence";
export const KOKUMIN_CANDIDATE_COUNTER_TRACKER_VARIANT =
  "kokumin_candidate_counter_tracker";
export const KOKUMIN_CANDIDATE_COUNTER_SCHEMA_VERSION = 1;

export interface KokuminCandidateCounterSnapshot {
  sourceUrl: string;
  sourceAsOf: string;
  totalCount: number;
  incumbentCount: number;
  newcomerCount: number;
  formerCount: number;
  candidateRecordCount: number;
  latestDecisionOn: string | null;
}

export interface KokuminCandidateCounterDiff {
  hasChanges: boolean;
  totalDelta: number;
  incumbentDelta: number;
  newcomerDelta: number;
  formerDelta: number;
  sourceAsOfBefore: string;
  sourceAsOfAfter: string;
}

export interface PersistKokuminCandidateCounterResult {
  dataset: string;
  datasetVersion: string;
  snapshotHash: string;
  previousSnapshotId: string | null;
  previousSnapshotHash: string | null;
  baselineCreated: boolean;
  snapshotCreated: boolean;
  deduplicated: boolean;
  hasChanges: boolean;
  totalDelta: number;
  incumbentDelta: number;
  newcomerDelta: number;
  formerDelta: number;
  snapshotRow: HubDataRow;
}

function parseCount(raw: string | undefined): number | null {
  if (!raw) return null;
  const value = Number.parseInt(raw, 10);
  if (!Number.isSafeInteger(value) || value <= 0 || value >= 100000) {
    return null;
  }
  return value;
}

interface CounterFigures {
  totalCount: number;
  incumbentCount: number;
  newcomerCount: number;
  formerCount: number;
}

/// 埋め込み候補者データセット (id="le-data" の JSON) を行単位で集計する。
/// wins の表記は「新人」「現職（当選N回）」「元職（当選N回）」の3系統のみを
/// 認め、未知の表記が1行でもあれば全体を不採用にする。
function countEmbeddedCandidates(html: string): CounterFigures | null {
  const scriptMatch = html.match(
    /<script[^>]*id="le-data"[^>]*>([\s\S]*?)<\/script>/,
  );
  if (!scriptMatch) return null;
  let parsed: unknown;
  try {
    parsed = JSON.parse(scriptMatch[1]);
  } catch {
    return null;
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return null;
  }
  const candidates = (parsed as JsonRecord).candidates;
  if (!Array.isArray(candidates) || candidates.length === 0) return null;

  let incumbentCount = 0;
  let newcomerCount = 0;
  let formerCount = 0;
  for (const row of candidates) {
    if (!row || typeof row !== "object" || Array.isArray(row)) return null;
    const wins = (row as JsonRecord).wins;
    if (typeof wins !== "string") return null;
    if (wins === "新人") {
      newcomerCount += 1;
    } else if (wins.startsWith("現職")) {
      incumbentCount += 1;
    } else if (wins.startsWith("元職")) {
      formerCount += 1;
    } else {
      return null;
    }
  }
  return {
    totalCount: candidates.length,
    incumbentCount,
    newcomerCount,
    formerCount,
  };
}

/// ページ見出しカウンタ (le-dashboard) の表示値を読む。
/// ダッシュボード区画の外にある同種の数字を拾わないよう、区画内に限定する。
function parseDashboardFigures(html: string): CounterFigures | null {
  const start = html.indexOf("le-dashboard");
  if (start < 0) return null;
  const segment = toAsciiDigits(html.slice(start, start + 4000));

  const totalMatch = segment.match(/le-dashboard_num">\s*(\d{1,6})\s*<\/span>/);
  const totalCount = parseCount(totalMatch?.[1]);
  if (totalCount === null) return null;

  const breakdownMatch = segment.match(
    /新人\s*(\d{1,6})\s*名[\s\S]*?現職\s*(\d{1,6})\s*名[\s\S]*?元職\s*(\d{1,6})\s*名/,
  );
  if (!breakdownMatch) return null;
  const newcomerCount = parseCount(breakdownMatch[1]);
  const incumbentCount = parseCount(breakdownMatch[2]);
  const formerCount = parseCount(breakdownMatch[3]);
  if (
    newcomerCount === null || incumbentCount === null || formerCount === null
  ) {
    return null;
  }
  if (incumbentCount + newcomerCount + formerCount !== totalCount) {
    return null;
  }
  return { totalCount, incumbentCount, newcomerCount, formerCount };
}

/// ページ自身の基準日ラベル「FIND CANDIDATES NEAR YOU YYYY.MM.DD現在」を読む。
function parseSourceAsOf(html: string): string | null {
  const anchor = html.indexOf("FIND CANDIDATES NEAR YOU");
  if (anchor < 0) return null;
  const segment = toAsciiDigits(html.slice(anchor, anchor + 500));
  const match = segment.match(/(\d{4})\.(\d{2})\.(\d{2})現在/);
  if (!match) return null;
  return `${match[1]}-${match[2]}-${match[3]}`;
}

/// ダッシュボードの「最新決定」日付 (time datetime) を読む。任意項目。
function parseLatestDecisionOn(html: string): string | null {
  const start = html.indexOf("le-dashboard_flashes");
  if (start < 0) return null;
  const segment = html.slice(start, start + 2000);
  const match = segment.match(/<time[^>]*datetime="(\d{4}-\d{2}-\d{2})"/);
  return match ? match[1] : null;
}

/// 党公式ページ HTML から候補者カウンタを抽出する。
/// 埋め込みデータセットの行集計と見出しカウンタが完全一致し、基準日ラベルが
/// 読める場合だけスナップショットを返す。それ以外は null。
export function parseKokuminCandidateCounterHtml(
  html: string,
  sourceUrl = KOKUMIN_CANDIDATE_COUNTER_SOURCE_URL,
): KokuminCandidateCounterSnapshot | null {
  const datasetFigures = countEmbeddedCandidates(html);
  if (!datasetFigures) return null;
  const dashboardFigures = parseDashboardFigures(html);
  if (!dashboardFigures) return null;
  if (
    datasetFigures.totalCount !== dashboardFigures.totalCount ||
    datasetFigures.incumbentCount !== dashboardFigures.incumbentCount ||
    datasetFigures.newcomerCount !== dashboardFigures.newcomerCount ||
    datasetFigures.formerCount !== dashboardFigures.formerCount
  ) {
    return null;
  }
  const sourceAsOf = parseSourceAsOf(html);
  if (!sourceAsOf) return null;

  return {
    sourceUrl,
    sourceAsOf,
    totalCount: dashboardFigures.totalCount,
    incumbentCount: dashboardFigures.incumbentCount,
    newcomerCount: dashboardFigures.newcomerCount,
    formerCount: dashboardFigures.formerCount,
    candidateRecordCount: datasetFigures.totalCount,
    latestDecisionOn: parseLatestDecisionOn(html),
  };
}

/// fetchText を注入して党公式ページから候補者カウンタを取得する。
/// 取得失敗は fetchText 側の例外として、パース不能は Error として表面化する。
/// どちらも古い値を新しい集計として返すことはない。
export async function fetchKokuminCandidateCounterSnapshot(
  fetchTextFn: (url: string) => Promise<string>,
): Promise<KokuminCandidateCounterSnapshot> {
  const html = await fetchTextFn(KOKUMIN_CANDIDATE_COUNTER_SOURCE_URL);
  const snapshot = parseKokuminCandidateCounterHtml(
    html,
    KOKUMIN_CANDIDATE_COUNTER_SOURCE_URL,
  );
  if (!snapshot) {
    throw new Error(
      "Kokumin candidate counter could not be parsed from the official election page.",
    );
  }
  return snapshot;
}

export async function hashKokuminCandidateCounterSnapshot(
  snapshot: KokuminCandidateCounterSnapshot,
): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(stableStringify(snapshot)),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

export function computeKokuminCandidateCounterDiff(
  previous: KokuminCandidateCounterSnapshot,
  current: KokuminCandidateCounterSnapshot,
): KokuminCandidateCounterDiff {
  const totalDelta = current.totalCount - previous.totalCount;
  const incumbentDelta = current.incumbentCount - previous.incumbentCount;
  const newcomerDelta = current.newcomerCount - previous.newcomerCount;
  const formerDelta = current.formerCount - previous.formerCount;
  return {
    hasChanges: previous.sourceAsOf !== current.sourceAsOf ||
      totalDelta !== 0 ||
      incumbentDelta !== 0 ||
      newcomerDelta !== 0 ||
      formerDelta !== 0,
    totalDelta,
    incumbentDelta,
    newcomerDelta,
    formerDelta,
    sourceAsOfBefore: previous.sourceAsOf,
    sourceAsOfAfter: current.sourceAsOf,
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

export function parseKokuminCandidateCounterSnapshotRecord(
  value: unknown,
): KokuminCandidateCounterSnapshot | null {
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;
  const r = value as JsonRecord;
  const totalCount = asNonNegativeInt(r.totalCount);
  const incumbentCount = asNonNegativeInt(r.incumbentCount);
  const newcomerCount = asNonNegativeInt(r.newcomerCount);
  const formerCount = asNonNegativeInt(r.formerCount);
  const candidateRecordCount = asNonNegativeInt(r.candidateRecordCount);
  if (
    typeof r.sourceUrl !== "string" ||
    typeof r.sourceAsOf !== "string" ||
    !/^\d{4}-\d{2}-\d{2}$/.test(r.sourceAsOf) ||
    totalCount === null ||
    incumbentCount === null ||
    newcomerCount === null ||
    formerCount === null ||
    candidateRecordCount === null ||
    totalCount <= 0 ||
    candidateRecordCount !== totalCount ||
    incumbentCount + newcomerCount + formerCount !== totalCount
  ) {
    return null;
  }
  const latestDecisionOn = r.latestDecisionOn;
  if (
    latestDecisionOn !== null &&
    (typeof latestDecisionOn !== "string" ||
      !/^\d{4}-\d{2}-\d{2}$/.test(latestDecisionOn))
  ) {
    return null;
  }
  return {
    sourceUrl: r.sourceUrl,
    sourceAsOf: r.sourceAsOf,
    totalCount,
    incumbentCount,
    newcomerCount,
    formerCount,
    candidateRecordCount,
    latestDecisionOn,
  };
}

export async function persistKokuminCandidateCounterSnapshot(
  store: LocalElectionHubStore,
  snapshot: KokuminCandidateCounterSnapshot,
  observedAt = new Date().toISOString(),
): Promise<PersistKokuminCandidateCounterResult> {
  const snapshotHash = await hashKokuminCandidateCounterSnapshot(snapshot);
  const datasetVersion = `v${KOKUMIN_CANDIDATE_COUNTER_SCHEMA_VERSION}-${
    snapshotHash.slice(0, 16)
  }`;
  const latestRow = await store.getLatestSnapshot(
    KOKUMIN_CANDIDATE_COUNTER_DATASET,
  );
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
      dataset: KOKUMIN_CANDIDATE_COUNTER_DATASET,
      dataset_source: KOKUMIN_CANDIDATE_COUNTER_DATASET_SOURCE,
      dataset_version: datasetVersion,
      dataset_schema_version: KOKUMIN_CANDIDATE_COUNTER_SCHEMA_VERSION,
      snapshot_hash: snapshotHash,
      previous_snapshot_id: previousSnapshotId,
      previous_snapshot_hash: previousSnapshotHash,
      observed_at: observedAt,
      snapshot,
      is_baseline: previousRow === null,
      created_by: KOKUMIN_CANDIDATE_COUNTER_DATASET_SOURCE,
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
    ? parseKokuminCandidateCounterSnapshotRecord(previousRow.metadata.snapshot)
    : null;
  if (!previousSnapshot || !previousSnapshotId || !previousSnapshotHash) {
    return {
      dataset: KOKUMIN_CANDIDATE_COUNTER_DATASET,
      datasetVersion,
      snapshotHash,
      previousSnapshotId: null,
      previousSnapshotHash: null,
      baselineCreated: snapshotCreated && previousSnapshotId === null,
      snapshotCreated,
      deduplicated: !snapshotCreated,
      hasChanges: false,
      totalDelta: 0,
      incumbentDelta: 0,
      newcomerDelta: 0,
      formerDelta: 0,
      snapshotRow,
    };
  }

  const diff = computeKokuminCandidateCounterDiff(previousSnapshot, snapshot);
  return {
    dataset: KOKUMIN_CANDIDATE_COUNTER_DATASET,
    datasetVersion,
    snapshotHash,
    previousSnapshotId,
    previousSnapshotHash,
    baselineCreated: false,
    snapshotCreated,
    deduplicated: !snapshotCreated,
    hasChanges: diff.hasChanges,
    totalDelta: diff.totalDelta,
    incumbentDelta: diff.incumbentDelta,
    newcomerDelta: diff.newcomerDelta,
    formerDelta: diff.formerDelta,
    snapshotRow,
  };
}
