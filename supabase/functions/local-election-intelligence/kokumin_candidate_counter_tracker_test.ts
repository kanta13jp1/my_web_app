// kokumin_candidate_counter_tracker.ts unit tests
// 党公式ページ (election-local) の実マークアップを模した合成 HTML で、
// 埋め込みデータセット集計と見出しカウンタの相互照合・厳密な null 判定・
// FakeStore 注入による persist の冪等性と差分を、ライブ取得なしに検証する。

import {
  assert,
  assertEquals,
  assertRejects,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  computeKokuminCandidateCounterDiff,
  fetchKokuminCandidateCounterSnapshot,
  type KokuminCandidateCounterSnapshot,
  parseKokuminCandidateCounterHtml,
  persistKokuminCandidateCounterSnapshot,
} from "./kokumin_candidate_counter_tracker.ts";
import type {
  HubDataRow,
  HubInsertResult,
  JsonRecord,
  LocalElectionHubStore,
} from "./snapshot_history.ts";

// 実ページの構造 (le-dashboard / le-data) を模した合成ページ。
// 候補者は 新人2・現職2 (当選1回/3回)・元職1 の計5名。
function counterPage(options: {
  total?: number;
  newcomer?: number;
  incumbent?: number;
  former?: number;
  asOfLabel?: string;
  winsList?: string[];
  decisionDate?: string | null;
} = {}): string {
  const winsList = options.winsList ??
    ["新人", "新人", "現職（当選1回）", "現職（当選3回）", "元職（当選1回）"];
  const candidates = winsList.map((wins, index) => ({
    name: `候補者${index + 1}`,
    wins,
    endorsed: false,
  }));
  const total = options.total ?? winsList.length;
  const newcomer = options.newcomer ?? 2;
  const incumbent = options.incumbent ?? 2;
  const former = options.former ?? 1;
  const asOfLabel = options.asOfLabel ?? "2026.12.11現在";
  const decision = options.decisionDate === null
    ? ""
    : `<p class="le-dashboard_flash">` +
      `<span class="le-dashboard_flash_label">最新決定</span> ` +
      `<time datetime="${options.decisionDate ?? "2026-12-09"}">` +
      `${(options.decisionDate ?? "2026-12-09").replaceAll("-", ".")}</time>` +
      `</p>`;
  return `<html><body>` +
    `<section class="le-dashboard"><dl class="le-dashboard_stats">` +
    `<div class="le-dashboard_stat"><dt>候補者・予定候補者</dt>` +
    `<dd><span class="le-dashboard_num">${total}</span>名</dd>` +
    `<dd class="le-gauge"><span class="le-dashboard_breakdown le-status_legend">` +
    `<span>新人 ${newcomer}名</span> <span>現職 ${incumbent}名</span> ` +
    `<span>元職 ${former}名</span></span></dd></div></dl>` +
    `<div class="le-dashboard_flashes">${decision}</div></section>` +
    `<h2>FIND CANDIDATES NEAR YOU ${asOfLabel}</h2>` +
    `<script type="application/json" id="le-data">` +
    JSON.stringify({ candidates }) +
    `</script></body></html>`;
}

Deno.test("parse cross-checks the embedded dataset against the dashboard", () => {
  const snapshot = parseKokuminCandidateCounterHtml(counterPage());
  assert(snapshot);
  assertEquals(snapshot.totalCount, 5);
  assertEquals(snapshot.incumbentCount, 2);
  assertEquals(snapshot.newcomerCount, 2);
  assertEquals(snapshot.formerCount, 1);
  assertEquals(snapshot.candidateRecordCount, 5);
  assertEquals(snapshot.sourceAsOf, "2026-12-11");
  assertEquals(snapshot.latestDecisionOn, "2026-12-09");
  assertEquals(
    snapshot.sourceUrl,
    "https://new-kokumin.jp/election-local",
  );
});

Deno.test("parse returns null when dataset and dashboard disagree", () => {
  // 見出し総数だけがデータセットと食い違う。
  assertEquals(parseKokuminCandidateCounterHtml(counterPage({ total: 6 })), null);
  // 内訳の合計が見出し総数と合わない。
  assertEquals(
    parseKokuminCandidateCounterHtml(counterPage({ newcomer: 3 })),
    null,
  );
  // データセット側の内訳が見出しと食い違う。
  assertEquals(
    parseKokuminCandidateCounterHtml(
      counterPage({ winsList: ["新人", "新人", "新人", "現職（当選1回）", "元職（当選1回）"] }),
    ),
    null,
  );
});

Deno.test("parse returns null instead of fabricating figures", () => {
  // 未知の wins 表記は分類できないため全体を不採用にする。
  assertEquals(
    parseKokuminCandidateCounterHtml(
      counterPage({ winsList: ["新人", "未定", "現職（当選1回）", "現職（当選3回）", "元職（当選1回）"] }),
    ),
    null,
  );
  // 基準日ラベルが無ければ鮮度を確定できない。
  assertEquals(
    parseKokuminCandidateCounterHtml(counterPage({ asOfLabel: "" })),
    null,
  );
  // 埋め込みデータセットが無い。
  assertEquals(
    parseKokuminCandidateCounterHtml(
      counterPage().replace('id="le-data"', 'id="le-other"'),
    ),
    null,
  );
  assertEquals(parseKokuminCandidateCounterHtml(""), null);
});

Deno.test("fetch wrapper parses and surfaces failures as errors", async () => {
  const snapshot = await fetchKokuminCandidateCounterSnapshot(
    () => Promise.resolve(counterPage()),
  );
  assertEquals(snapshot.totalCount, 5);
  await assertRejects(
    () =>
      fetchKokuminCandidateCounterSnapshot(() =>
        Promise.resolve("<html>no counter</html>")
      ),
    Error,
    "could not be parsed",
  );
});

Deno.test("diff reports count deltas and as-of changes", () => {
  const base: KokuminCandidateCounterSnapshot = {
    sourceUrl: "https://new-kokumin.jp/election-local",
    sourceAsOf: "2026-12-11",
    totalCount: 5,
    incumbentCount: 2,
    newcomerCount: 2,
    formerCount: 1,
    candidateRecordCount: 5,
    latestDecisionOn: "2026-12-09",
  };
  const next = { ...base, totalCount: 6, newcomerCount: 3, candidateRecordCount: 6 };
  const diff = computeKokuminCandidateCounterDiff(base, next);
  assertEquals(diff.hasChanges, true);
  assertEquals(diff.totalDelta, 1);
  assertEquals(diff.newcomerDelta, 1);
  assertEquals(diff.incumbentDelta, 0);
  assertEquals(computeKokuminCandidateCounterDiff(base, base).hasChanges, false);
});

class FakeKokuminCandidateCounterStore implements LocalElectionHubStore {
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
    return Promise.reject(new Error("counter tracker posts no candidates"));
  }
}

Deno.test("persist creates a baseline, dedupes retries, diffs changes", async () => {
  const store = new FakeKokuminCandidateCounterStore();
  const first = parseKokuminCandidateCounterHtml(counterPage());
  const second = parseKokuminCandidateCounterHtml(
    counterPage({
      winsList: ["新人", "新人", "新人", "現職（当選1回）", "現職（当選3回）", "元職（当選1回）"],
      newcomer: 3,
    }),
  );
  assert(first && second);

  const baseline = await persistKokuminCandidateCounterSnapshot(
    store,
    first,
    "2026-12-12T00:00:00.000Z",
  );
  assertEquals(baseline.dataset, "kokumin_local_candidate_counter");
  assertEquals(baseline.baselineCreated, true);
  assertEquals(baseline.snapshotCreated, true);
  assertEquals(baseline.hasChanges, false);

  const retry = await persistKokuminCandidateCounterSnapshot(
    store,
    first,
    "2026-12-12T01:00:00.000Z",
  );
  assertEquals(retry.snapshotCreated, false);
  assertEquals(retry.deduplicated, true);

  const changed = await persistKokuminCandidateCounterSnapshot(
    store,
    second,
    "2026-12-12T02:00:00.000Z",
  );
  assertEquals(changed.snapshotCreated, true);
  assertEquals(changed.hasChanges, true);
  assertEquals(changed.totalDelta, 1);
  assertEquals(changed.newcomerDelta, 1);
  assertEquals(changed.previousSnapshotId, baseline.snapshotRow.id);
  assertEquals(store.rows.length, 2);
});
