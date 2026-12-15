import {
  assertEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import { classifyPostArchetype } from "../growth-hub/x_post_archetype.ts";
import type {
  HubDataRow,
  JsonRecord,
  LocalElectionHubStore,
} from "./snapshot_history.ts";
import {
  buildJcpMemberSnapshot,
  JCP_DATASET,
  JCP_MEMBER_PAGE_URL,
  type JcpMemberSnapshot,
  JCP_TRACKER_VARIANT,
  normalizeJcpPrefectureName,
  parseJcpSnapshotRecord,
  persistJcpSnapshot,
} from "./jcp_tracker.ts";

// Real counts captured from the official JCP giin_num table (2026-12-01,
// 47 prefectures). Values are the published per-prefecture total column;
// they sum to 2,139 while the page's printed grand total is 2,138 (the
// Kanagawa row's breakdown sums to 60 vs its printed total of 61 — a
// site-side inconsistency; the tracker consistently uses the total column).
const REAL_JCP_BENCHMARK_PAYLOAD = {
  source: JCP_MEMBER_PAGE_URL,
  prefectures: {
    "北海道": 148,
    "青森": 26,
    "岩手": 53,
    "宮城": 50,
    "秋田": 21,
    "山形": 30,
    "福島": 44,
    "茨城": 45,
    "栃木": 23,
    "群馬": 30,
    "埼玉": 132,
    "千葉": 85,
    "東京": 195,
    "神奈川": 61,
    "新潟": 46,
    "富山": 16,
    "石川": 15,
    "福井": 14,
    "山梨": 20,
    "長野": 111,
    "岐阜": 38,
    "静岡": 42,
    "愛知": 74,
    "三重": 27,
    "滋賀": 40,
    "京都": 92,
    "大阪": 95,
    "兵庫": 58,
    "奈良": 46,
    "和歌山": 32,
    "鳥取": 21,
    "島根": 19,
    "岡山": 34,
    "広島": 25,
    "山口": 26,
    "徳島": 20,
    "香川": 13,
    "愛媛": 14,
    "高知": 46,
    "福岡": 62,
    "佐賀": 13,
    "長崎": 19,
    "熊本": 21,
    "大分": 19,
    "宮崎": 16,
    "鹿児島": 25,
    "沖縄": 37,
  },
};

function createMemoryStore(): {
  store: LocalElectionHubStore;
  snapshots: HubDataRow[];
  candidates: HubDataRow[];
} {
  const snapshots: HubDataRow[] = [];
  const candidates: HubDataRow[] = [];
  let seq = 0;

  const store: LocalElectionHubStore = {
    getLatestSnapshot(dataset: string): Promise<HubDataRow | null> {
      const filtered = snapshots.filter((row) =>
        row.metadata.dataset === dataset
      );
      return Promise.resolve(
        filtered.length > 0 ? filtered[filtered.length - 1] : null,
      );
    },
    findSnapshotById(id: string): Promise<HubDataRow | null> {
      return Promise.resolve(snapshots.find((row) => row.id === id) ?? null);
    },
    listRecentSnapshots(): Promise<HubDataRow[]> {
      return Promise.resolve([...snapshots]);
    },
    insertSnapshot(metadata: JsonRecord) {
      const existing = snapshots.find((row) =>
        row.metadata.dataset === metadata.dataset &&
        row.metadata.snapshot_hash === metadata.snapshot_hash
      );
      if (existing) {
        return Promise.resolve({ row: existing, created: false });
      }
      seq += 1;
      const row: HubDataRow = {
        id: `snap-${seq}`,
        source: "local_election_dataset_snapshot",
        metadata: structuredClone(metadata),
        created_at: String(metadata.observed_at ?? "2026-11-28T10:00:00.000Z"),
      };
      snapshots.push(row);
      return Promise.resolve({ row, created: true });
    },
    insertPostCandidate(metadata: JsonRecord) {
      const existing = candidates.find((row) =>
        row.metadata.candidate_key === metadata.candidate_key
      );
      if (existing) {
        return Promise.resolve({ row: existing, created: false });
      }
      seq += 1;
      const row: HubDataRow = {
        id: `cand-${seq}`,
        source: "x_post_candidate",
        metadata: structuredClone(metadata),
        created_at: String(
          metadata.generated_at ?? "2026-11-28T10:00:00.000Z",
        ),
      };
      candidates.push(row);
      return Promise.resolve({ row, created: true });
    },
  };

  return { store, snapshots, candidates };
}

Deno.test(
  "buildJcpMemberSnapshot normalizes 47 short and full prefecture keys and sorts tallies",
  () => {
    const mixedPayload = {
      source: JCP_MEMBER_PAGE_URL,
      prefectures: {
        ...REAL_JCP_BENCHMARK_PAYLOAD.prefectures,
        // Overwrite short key with canonical full form for Tokyo and Osaka.
      } as Record<string, number>,
    };
    delete mixedPayload.prefectures["東京"];
    delete mixedPayload.prefectures["大阪"];
    mixedPayload.prefectures["東京都"] = 195;
    mixedPayload.prefectures["大阪府"] = 95;

    assertEquals(normalizeJcpPrefectureName("東京"), "東京都");
    assertEquals(normalizeJcpPrefectureName("東京都"), "東京都");
    assertEquals(normalizeJcpPrefectureName("未知県"), null);

    const snapshot = buildJcpMemberSnapshot(mixedPayload);
    assertEquals(snapshot !== null, true);
    const s = snapshot as JcpMemberSnapshot;
    assertEquals(s.totalLocalMembers, 2139);
    assertEquals(s.reportedPrefectureCount, 47);
    assertEquals(s.activePrefectureCount, 47);
    assertEquals(s.missingPrefectures.length, 0);
    assertEquals(s.prefectures[0], { prefecture: "東京都", count: 195 });
    assertEquals(s.prefectures[1], { prefecture: "北海道", count: 148 });
    assertEquals(s.prefectures[2], { prefecture: "埼玉県", count: 132 });
    assertEquals(s.prefectures[3], { prefecture: "長野県", count: 111 });
    assertEquals(parseJcpSnapshotRecord(s)?.totalLocalMembers, 2139);
  },
);

Deno.test(
  "buildJcpMemberSnapshot fails closed on thin coverage, thin total, invalid counts, or duplicate aliases",
  () => {
    const thinCoverage = {
      source: JCP_MEMBER_PAGE_URL,
      prefectures: Object.fromEntries(
        Object.entries(REAL_JCP_BENCHMARK_PAYLOAD.prefectures).slice(0, 39),
      ),
    };
    assertEquals(buildJcpMemberSnapshot(thinCoverage), null);

    const thinTotal = {
      source: JCP_MEMBER_PAGE_URL,
      prefectures: Object.fromEntries(
        Object.keys(REAL_JCP_BENCHMARK_PAYLOAD.prefectures).map((k) => [k, 5]),
      ),
    };
    assertEquals(buildJcpMemberSnapshot(thinTotal), null);

    const negativeCount = {
      source: JCP_MEMBER_PAGE_URL,
      prefectures: {
        ...REAL_JCP_BENCHMARK_PAYLOAD.prefectures,
        "東京": -1,
      },
    };
    assertEquals(buildJcpMemberSnapshot(negativeCount), null);

    const floatCount = {
      source: JCP_MEMBER_PAGE_URL,
      prefectures: {
        ...REAL_JCP_BENCHMARK_PAYLOAD.prefectures,
        "東京": 195.5,
      },
    };
    assertEquals(buildJcpMemberSnapshot(floatCount), null);

    const unknownKey = {
      source: JCP_MEMBER_PAGE_URL,
      prefectures: {
        ...REAL_JCP_BENCHMARK_PAYLOAD.prefectures,
        "架空県": 10,
      },
    };
    assertEquals(buildJcpMemberSnapshot(unknownKey), null);

    const duplicateAlias = {
      source: JCP_MEMBER_PAGE_URL,
      prefectures: {
        ...REAL_JCP_BENCHMARK_PAYLOAD.prefectures,
        "東京都": 195,
      },
    };
    assertEquals(buildJcpMemberSnapshot(duplicateAlias), null);
  },
);

Deno.test(
  "persistJcpSnapshot creates silent baseline first and deduplicates identical retries",
  async () => {
    const { store, snapshots, candidates } = createMemoryStore();
    const baseline = buildJcpMemberSnapshot(
      REAL_JCP_BENCHMARK_PAYLOAD,
    ) as JcpMemberSnapshot;

    const first = await persistJcpSnapshot(
      store,
      baseline,
      "2026-11-28T23:45:00.000Z",
    );
    assertEquals(first.dataset, JCP_DATASET);
    assertEquals(first.baselineCreated, true);
    assertEquals(first.snapshotCreated, true);
    assertEquals(first.deduplicated, false);
    assertEquals(first.hasChanges, false);
    assertEquals(first.candidateCount, 0);
    assertEquals(snapshots.length, 1);
    assertEquals(candidates.length, 0);

    const retry = await persistJcpSnapshot(
      store,
      baseline,
      "2026-11-29T23:45:00.000Z",
    );
    assertEquals(retry.baselineCreated, false);
    assertEquals(retry.snapshotCreated, false);
    assertEquals(retry.deduplicated, true);
    assertEquals(retry.hasChanges, false);
    assertEquals(retry.candidateCount, 0);
    assertEquals(snapshots.length, 1);
    assertEquals(candidates.length, 0);
  },
);

Deno.test(
  "persistJcpSnapshot queues HITL data_report candidate on count delta and suppresses sourceUrl-only noise",
  async () => {
    const { store, snapshots, candidates } = createMemoryStore();
    const baseline = buildJcpMemberSnapshot(
      REAL_JCP_BENCHMARK_PAYLOAD,
    ) as JcpMemberSnapshot;

    const sameCountsDifferentUrl = buildJcpMemberSnapshot({
      source: `${JCP_MEMBER_PAGE_URL}?cache=1`,
      prefectures: REAL_JCP_BENCHMARK_PAYLOAD.prefectures,
    }) as JcpMemberSnapshot;

    await persistJcpSnapshot(store, baseline, "2026-11-28T23:45:00.000Z");
    const urlNoiseRetry = await persistJcpSnapshot(
      store,
      sameCountsDifferentUrl,
      "2026-11-29T00:15:00.000Z",
    );
    assertEquals(urlNoiseRetry.deduplicated, true);
    assertEquals(urlNoiseRetry.hasChanges, false);
    assertEquals(urlNoiseRetry.candidateCount, 0);
    assertEquals(snapshots.length, 1);
    assertEquals(candidates.length, 0);

    const updated = buildJcpMemberSnapshot({
      source: JCP_MEMBER_PAGE_URL,
      prefectures: {
        ...REAL_JCP_BENCHMARK_PAYLOAD.prefectures,
        "東京": 197,
      },
    }) as JcpMemberSnapshot;

    const next = await persistJcpSnapshot(
      store,
      updated,
      "2026-11-30T23:45:00.000Z",
    );
    assertEquals(next.snapshotCreated, true);
    assertEquals(next.hasChanges, true);
    assertEquals(next.candidateCount, 1);
    assertEquals(next.candidatesCreated, 1);
    assertEquals(candidates.length, 1);

    const meta = candidates[0].metadata;
    assertEquals(meta.status, "pending_approval");
    assertEquals(meta.requires_human_approval, true);
    assertEquals(meta.auto_publish, false);
    assertEquals(meta.variant, JCP_TRACKER_VARIANT);
    assertEquals(meta.content_archetype, "data_report");
    assertEquals((meta.post_payload as JsonRecord).linkInReply, true);

    const lead = String(meta.text ?? "");
    const replies = (meta.reply_texts ?? []) as string[];
    assertStringIncludes(lead, "日本共産党 地方議員データ集計・更新");
    assertStringIncludes(lead, "2,139→2,141人 (+2)");
    assertStringIncludes(lead, "東京都: 195→197人 (+2)");
    assertStringIncludes(replies[0] ?? "", "日本共産党 地方議員 都道府県別内訳");
    assertStringIncludes(replies[1] ?? "", JCP_MEMBER_PAGE_URL);
    assertEquals(classifyPostArchetype(lead), "data_report");
  },
);
