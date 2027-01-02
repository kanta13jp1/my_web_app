/// 統一地方選 700人目標まわりで、党公式ページを直接確認できた固定値だけを置く。
///
/// `/election-dashboard` は以前 ai-hub の `election.analyze`（AI 生成 JSON）を
/// そのまま表示しており、都道府県別配分・年齢 0 歳・汎用紹介文が事実のように
/// 見えていた。ここには出典 URL と基準日を確認した数値だけを入れ、推測値・
/// AI 生成値は入れない。新しい値へ更新するときは出典を読み直してから差し替える。
library;

/// 党大会代表挨拶で示された「約340名 → 700名」の必達目標。
///
/// 340 は 2026-04-05 時点の基準値（「約」付き）で、現在の現職数ではない。
/// 都道府県連ごとの擁立目標を定める方針は示されたが、配分数値は出典に無い。
class KokuminLocalMemberGoal {
  const KokuminLocalMemberGoal({
    required this.baselineApproxCount,
    required this.targetCount,
    required this.statedOn,
    required this.sourceTitle,
    required this.sourceUrl,
  });

  final int baselineApproxCount;
  final int targetCount;
  final String statedOn;
  final String sourceTitle;
  final String sourceUrl;
}

const kokuminLocalMemberGoal20260405 = KokuminLocalMemberGoal(
  baselineApproxCount: 340,
  targetCount: 700,
  statedOn: '2026-04-05',
  sourceTitle: '第6回定期党大会 代表挨拶',
  sourceUrl: 'https://new-kokumin.jp/news/business/22060405_1',
);

/// 党公式「候補者・予定候補者」ページのカウンタ表示（2027-01-01 取得）。
///
/// 公式一覧 PDF の掲載件数とは別指標。
class KokuminCandidatePageCount {
  const KokuminCandidatePageCount({
    required this.totalCount,
    required this.newcomerCount,
    required this.incumbentCount,
    required this.formerCount,
    required this.latestDecisionOn,
    required this.searchAsOf,
    required this.retrievedOn,
    required this.sourceUrl,
  });

  final int totalCount;
  final int newcomerCount;
  final int incumbentCount;
  final int formerCount;
  final String latestDecisionOn;
  final String searchAsOf;
  final String retrievedOn;
  final String sourceUrl;
}

const kokuminCandidatePageCount20261225 = KokuminCandidatePageCount(
  totalCount: 528,
  newcomerCount: 317,
  incumbentCount: 198,
  formerCount: 13,
  latestDecisionOn: '2026-12-23',
  searchAsOf: '2026-12-25',
  retrievedOn: '2027-01-01',
  sourceUrl: 'https://new-kokumin.jp/election-local',
);

/// 党公式ページ「今月の選挙」に掲載された選挙。
///
/// 候補者数・告示日などは出典で確認していないため持たない。
class KokuminScheduledLocalElection {
  const KokuminScheduledLocalElection({
    required this.electionDate,
    required this.name,
    required this.prefecture,
  });

  final String electionDate;
  final String name;
  final String prefecture;
}

const String kokuminMonthlyElectionsSourceUrl =
    'https://new-kokumin.jp/election-local';
const String kokuminMonthlyElectionsRetrievedOn = '2027-01-01';

const List<KokuminScheduledLocalElection> kokuminMonthlyElections202701 =
    <KokuminScheduledLocalElection>[
  KokuminScheduledLocalElection(
    electionDate: '2027-01-24',
    name: '中央市議選',
    prefecture: '山梨県',
  ),
  KokuminScheduledLocalElection(
    electionDate: '2027-01-31',
    name: '田原市議選',
    prefecture: '愛知県',
  ),
  KokuminScheduledLocalElection(
    electionDate: '2027-01-31',
    name: '下関市議選',
    prefecture: '山口県',
  ),
];
