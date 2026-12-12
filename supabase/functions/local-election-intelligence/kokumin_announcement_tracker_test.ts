// kokumin_announcement_tracker.ts unit tests
// 公式サイト埋め込みフィードの2系統のレイアウト (ヘッダー先行形式と
// Twitter 公式埋め込み形式)・全角数字・厳密な null 判定・Snowflake 日付復元・
// FakeStore 注入による persist の冪等性と差分を、ライブ取得なしに検証する。

import {
  assert,
  assertEquals,
  assertRejects,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  computeKokuminAnnouncementDiff,
  fetchKokuminAnnouncementSnapshot,
  type KokuminAnnouncementSnapshot,
  parseKokuminAnnouncementHtml,
  persistKokuminAnnouncementSnapshot,
  publishedOnFromXStatusId,
} from "./kokumin_announcement_tracker.ts";
import type {
  HubDataRow,
  HubInsertResult,
  JsonRecord,
  LocalElectionHubStore,
} from "./snapshot_history.ts";

const ANNOUNCEMENT_20261122 =
  "国民民主党所属の自治体議員、昨日時点で ・現職421名 ・新人、元職の候補者292名 となりました。";
const ANNOUNCEMENT_20261211 =
  "国民民主党所属の自治体議員、昨日時点で ・現職426名 ・新人、元職の候補者335名 となりました。引き続き、候補者擁立を強化してまいります。";

// 公式サイトのフィード形式: 著者・時刻リンクのヘッダーが本文に先行する。
function layoutBItem(statusId: string, dateLabel: string, body: string) {
  return `<div class="item">` +
    `<a href="https://twitter.com/tamakiyuichiro">@tamakiyuichiro</a> · ` +
    `<a href="https://twitter.com/tamakiyuichiro/status/${statusId}">${dateLabel}</a>` +
    `<p>${body}</p></div>`;
}

// Twitter 公式埋め込み形式: 本文の直後に著者行と日付リンクが続く。
function layoutAItem(statusId: string, dateLabel: string, body: string) {
  return `<blockquote class="twitter-tweet"><p lang="ja">${body}</p>` +
    `— 玉木雄一郎 (@tamakiyuichiro) ` +
    `<a href="https://twitter.com/tamakiyuichiro/status/${statusId}">${dateLabel}</a></blockquote>`;
}

Deno.test("publishedOnFromXStatusId restores JST dates from real posts", () => {
  assertEquals(publishedOnFromXStatusId("2131208698785874335"), "2026-12-11");
  assertEquals(publishedOnFromXStatusId("2124507662427856990"), "2026-11-22");
  assertEquals(publishedOnFromXStatusId("2119639251365294529"), "2026-11-09");
  assertEquals(publishedOnFromXStatusId("not-a-number"), null);
  assertEquals(publishedOnFromXStatusId("123"), null);
});

Deno.test("parse handles the official-site feed layout (header first)", () => {
  const html = [
    layoutBItem("2130107579410026774", "8 12月", "10:30から定例記者会見です。"),
    layoutBItem("2124507662427856990", "22 11月", ANNOUNCEMENT_20261122),
    layoutBItem("2131208698785874335", "11 12月", ANNOUNCEMENT_20261211),
  ].join("\n");
  const snapshot = parseKokuminAnnouncementHtml(html);
  assert(snapshot);
  assertEquals(snapshot.publishedOn, "2026-12-11");
  assertEquals(snapshot.incumbentCount, 426);
  assertEquals(snapshot.newcomerNominationCount, 335);
  assertEquals(snapshot.nominationMetricLabel, "新人・元職");
  assertEquals(snapshot.nationwideMemberTarget, 700);
  assertEquals(
    snapshot.originalPostUrl,
    "https://x.com/tamakiyuichiro/status/2131208698785874335",
  );
});

Deno.test("parse handles the classic embed layout (body first)", () => {
  const html = [
    layoutAItem("2124507662427856990", "November 22, 2026", ANNOUNCEMENT_20261122),
    layoutAItem("2131208698785874335", "December 11, 2026", ANNOUNCEMENT_20261211),
  ].join("\n");
  const snapshot = parseKokuminAnnouncementHtml(html);
  assert(snapshot);
  assertEquals(snapshot.publishedOn, "2026-12-11");
  assertEquals(snapshot.incumbentCount, 426);
  assertEquals(snapshot.newcomerNominationCount, 335);
});

Deno.test("parse accepts full-width digits and the alt newcomer phrasing", () => {
  const fullWidth = layoutBItem(
    "2131208698785874335",
    "11 12月",
    "国民民主党所属の自治体議員、昨日時点で ・現職４２６名 ・新人、元職の候補者３３５名 となりました。",
  );
  assertEquals(parseKokuminAnnouncementHtml(fullWidth)?.incumbentCount, 426);

  const alt = layoutBItem(
    "2124507662427856990",
    "22 11月",
    "国民民主党所属の自治体議員は現職421名、新人・元職292人となりました。",
  );
  assertEquals(
    parseKokuminAnnouncementHtml(alt)?.newcomerNominationCount,
    292,
  );
});

Deno.test("parse returns null instead of fabricating figures", () => {
  // 新人・元職の数値が無い (片方だけでは発表として確定できない)。
  assertEquals(
    parseKokuminAnnouncementHtml(
      layoutBItem(
        "2131208698785874335",
        "11 12月",
        "国民民主党所属の自治体議員、現職426名となりました。",
      ),
    ),
    null,
  );
  // ステータスリンクが無ければ日付を確定できない。
  assertEquals(
    parseKokuminAnnouncementHtml(`<div><p>${ANNOUNCEMENT_20261211}</p></div>`),
    null,
  );
  // 発表形式でない投稿のみ。
  assertEquals(
    parseKokuminAnnouncementHtml(
      layoutBItem("2131208698785874335", "11 12月", "今日は駅前で街頭演説をしました。"),
    ),
    null,
  );
  assertEquals(parseKokuminAnnouncementHtml(""), null);
});

Deno.test("fetch wrapper parses and surfaces failures as errors", async () => {
  const html = layoutBItem(
    "2131208698785874335",
    "11 12月",
    ANNOUNCEMENT_20261211,
  );
  const snapshot = await fetchKokuminAnnouncementSnapshot(
    () => Promise.resolve(html),
  );
  assertEquals(snapshot.incumbentCount, 426);
  await assertRejects(
    () =>
      fetchKokuminAnnouncementSnapshot(() =>
        Promise.resolve("<html>no feed</html>")
      ),
    Error,
    "could not be parsed",
  );
});

Deno.test("diff reports count deltas and date changes", () => {
  const base: KokuminAnnouncementSnapshot = {
    publishedOn: "2026-11-22",
    incumbentCount: 421,
    newcomerNominationCount: 292,
    nominationMetricLabel: "新人・元職",
    nationwideMemberTarget: 700,
    originalPostUrl: "https://x.com/tamakiyuichiro/status/2124507662427856990",
    officialSiteUrl: "https://tamakinet.jp/",
    sourceUrl: "https://tamakinet.jp/",
  };
  const next = {
    ...base,
    publishedOn: "2026-12-11",
    incumbentCount: 426,
    newcomerNominationCount: 335,
  };
  const diff = computeKokuminAnnouncementDiff(base, next);
  assertEquals(diff.hasChanges, true);
  assertEquals(diff.incumbentDelta, 5);
  assertEquals(diff.newcomerNominationDelta, 43);
  assertEquals(computeKokuminAnnouncementDiff(base, base).hasChanges, false);
});

class FakeKokuminAnnouncementStore implements LocalElectionHubStore {
  readonly rows: HubDataRow[] = [];
  private seq = 0;

  findSnapshotTransition(
    dataset: string,
    previousSnapshotId: string | null,
    snapshotHash: string,
  ): Promise<HubDataRow | null> {
    return Promise.resolve(
      this.rows.find((row) =>
        row.metadata.dataset === dataset &&
        row.metadata.previous_snapshot_id === previousSnapshotId &&
        row.metadata.snapshot_hash === snapshotHash
      ) ?? null,
    );
  }

  findSnapshotById(snapshotId: string): Promise<HubDataRow | null> {
    return Promise.resolve(
      this.rows.find((row) => row.id === snapshotId) ?? null,
    );
  }

  getLatestSnapshot(dataset: string): Promise<HubDataRow | null> {
    const rows = this.rows.filter((row) => row.metadata.dataset === dataset);
    return Promise.resolve(rows.length ? rows[rows.length - 1] : null);
  }

  insertSnapshot(metadata: JsonRecord): Promise<HubInsertResult> {
    const row: HubDataRow = {
      id: `row-${++this.seq}`,
      metadata,
      created_at: new Date().toISOString(),
    };
    this.rows.push(row);
    return Promise.resolve({ row, created: true });
  }

  insertPostCandidate(_metadata: JsonRecord): Promise<HubInsertResult> {
    return Promise.reject(new Error("announcement tracker posts no candidates"));
  }
}

Deno.test("persist creates a baseline, dedupes retries, diffs changes", async () => {
  const store = new FakeKokuminAnnouncementStore();
  const first = parseKokuminAnnouncementHtml(
    layoutBItem("2124507662427856990", "22 11月", ANNOUNCEMENT_20261122),
  );
  const second = parseKokuminAnnouncementHtml(
    layoutBItem("2131208698785874335", "11 12月", ANNOUNCEMENT_20261211),
  );
  assert(first && second);

  const baseline = await persistKokuminAnnouncementSnapshot(
    store,
    first,
    "2026-11-22T00:00:00.000Z",
  );
  assertEquals(baseline.dataset, "kokumin_representative_announcement");
  assertEquals(baseline.baselineCreated, true);
  assertEquals(baseline.snapshotCreated, true);
  assertEquals(baseline.hasChanges, false);

  const retry = await persistKokuminAnnouncementSnapshot(
    store,
    first,
    "2026-11-22T01:00:00.000Z",
  );
  assertEquals(retry.snapshotCreated, false);
  assertEquals(retry.deduplicated, true);

  const changed = await persistKokuminAnnouncementSnapshot(
    store,
    second,
    "2026-12-12T00:00:00.000Z",
  );
  assertEquals(changed.snapshotCreated, true);
  assertEquals(changed.hasChanges, true);
  assertEquals(changed.incumbentDelta, 5);
  assertEquals(changed.newcomerNominationDelta, 43);
  assertEquals(changed.previousSnapshotId, baseline.snapshotRow.id);
  assertEquals(store.rows.length, 2);
});
