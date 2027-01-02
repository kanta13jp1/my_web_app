import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:my_web_app/data/kokumin_local_election_verified_facts.dart';
import 'package:my_web_app/data/repositories/official_endorsement_repository.dart';
import 'package:my_web_app/utils/tab_route_url_sync.dart';

/// `/election-dashboard`: 統一地方選 700人目標の出典付きデータ。
///
/// 以前は ai-hub `election.analyze` の AI 生成 JSON（都道府県配分・議員の年齢や
/// 紹介文・スケジュール）をそのまま表示していた。いまは出典 URL と基準日を
/// 確認した固定値と、党公式 PDF 由来の公認データ（正本）だけを表示する。
/// 計画・県連別の運用は `/local-election-700`（700必達管理室）に集約している。
class ElectionManagementDashboard extends StatefulWidget {
  const ElectionManagementDashboard({super.key});

  @override
  State<ElectionManagementDashboard> createState() =>
      _ElectionManagementDashboardState();
}

class _ElectionManagementDashboardState
    extends State<ElectionManagementDashboard>
    with SingleTickerProviderStateMixin, TabRouteUrlSync {
  // タブ: 目標と候補者数 (KPI) / 公認データ (党公式) / 選挙スケジュール
  // 既存の共有リンク (?tab=live-data 等) を壊さないためスラッグは据え置く。
  @override
  List<String> get tabUrlSlugs => const <String>[
        'kpi',
        'live-data',
        'schedule',
      ];

  @override
  TabController get tabUrlController => _tabController;

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _openUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _openVictoryRoom() {
    Navigator.of(context).pushNamed('/local-election-700');
  }

  static String _slashDate(String isoDate) => isoDate.replaceAll('-', '/');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('統一地方選 700人目標 出典付きデータ'),
        actions: [
          IconButton(
            onPressed: _openVictoryRoom,
            tooltip: '700必達管理室を開く',
            icon: const Icon(Icons.how_to_vote),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.analytics), text: '目標と候補者数 (KPI)'),
            Tab(icon: Icon(Icons.people), text: '公認データ (党公式)'),
            Tab(icon: Icon(Icons.calendar_month), text: '選挙スケジュール'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildKpiTab(),
          _buildOfficialDataTab(),
          _buildSchedulesTab(),
        ],
      ),
    );
  }

  Widget _buildKpiTab() {
    const goal = kokuminLocalMemberGoal20260405;
    const count = kokuminCandidatePageCount20261225;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        _SourcedCard(
          title: '党全体の目標（${_slashDate(goal.statedOn)} ${goal.sourceTitle}）',
          sourceLabel: '出典: 国民民主党公式 ${goal.sourceTitle}',
          sourceUrl: goal.sourceUrl,
          onOpenSource: _openUrl,
          children: [
            Text(
              '約${goal.baselineApproxCount}名 → ${goal.targetCount}名',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '地方議員を2027年の統一地方選挙終了までに約${goal.baselineApproxCount}名から'
              '${goal.targetCount}名へ倍増させることが必達目標と示されました。',
              style: const TextStyle(height: 1.5),
            ),
            const SizedBox(height: 4),
            Text(
              '※約${goal.baselineApproxCount}名は${_slashDate(goal.statedOn)}時点の'
              '基準値で、現在の現職数ではありません。',
              style: textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SourcedCard(
          title: '候補者・予定候補者（党公式ページ）',
          sourceLabel: '出典: 国民民主党公式 地方自治体選挙情報',
          sourceUrl: count.sourceUrl,
          onOpenSource: _openUrl,
          children: [
            Text(
              '${count.totalCount}名',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(label: Text('新人 ${count.newcomerCount}名')),
                Chip(label: Text('現職 ${count.incumbentCount}名')),
                Chip(label: Text('元職 ${count.formerCount}名')),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '最新決定 ${_slashDate(count.latestDecisionOn)}・'
              '候補者検索 ${_slashDate(count.searchAsOf)}現在'
              '（${_slashDate(count.retrievedOn)}取得）',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              '候補者・予定候補者の人数です。当選者数や所属議員数とは異なります。',
              style: textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SourcedCard(
          title: '都道府県連ごとの配分',
          children: [
            const Text(
              '代表挨拶に都道府県別の配分数値はありません',
              style: TextStyle(fontWeight: FontWeight.bold, height: 1.5),
            ),
            const SizedBox(height: 4),
            Text(
              '党大会では各都道府県連ごとに擁立目標を定める方針が示されましたが、'
              'ここでは推定による配分を表示しません。',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _openVictoryRoom,
                icon: const Icon(Icons.how_to_vote, size: 16),
                label: const Text('700必達管理室を開く'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildOfficialDataTab() {
    final snapshot = const OfficialEndorsementRepository().fallbackSnapshot;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        Text(
          '党公式の公認予定候補一覧（PDF）から取り込んだ集計です。',
          style: textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        _SourcedCard(
          title: '公認予定候補一覧（${_slashDate(snapshot.sourceAsOf)}版）',
          sourceLabel: '出典: 国民民主党公式 公認予定候補一覧',
          sourceUrl: snapshot.sourceUrl,
          onOpenSource: _openUrl,
          children: [
            Text(
              '公認 ${snapshot.totalCount}件（${snapshot.prefectureCount}都道府県）',
              style: textTheme.titleLarge,
            ),
            Text('推薦 ${snapshot.recommendationCount}件'),
            const SizedBox(height: 8),
            const Text('PDFの掲載件数です。候補者検索の人数とは別の集計です。'),
          ],
        ),
        const SizedBox(height: 16),
        _SourcedCard(
          title: '候補者個人の情報',
          sourceLabel: '国民民主党公式 地方自治体選挙情報',
          sourceUrl: kokuminCandidatePageCount20261225.sourceUrl,
          onOpenSource: _openUrl,
          children: [
            Text(
              '年齢・経歴など候補者個人の情報はこの画面では表示しません。'
              '各候補者のプロフィールは党公式ページで確認してください。',
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSchedulesTab() {
    final textTheme = Theme.of(context).textTheme;
    final elections = [...kokuminMonthlyElections202701]
      ..sort((a, b) => a.electionDate.compareTo(b.electionDate));

    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        Text(
          '党公式ページ「今月の選挙」'
          '（${_slashDate(kokuminMonthlyElectionsRetrievedOn)}取得）',
          style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        for (final election in elections)
          Card(
            margin: const EdgeInsets.only(bottom: 12.0),
            child: ListTile(
              leading: const Icon(Icons.event),
              title: Text(
                '${_slashDate(election.electionDate)} ${election.name}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  height: 1.5,
                ),
              ),
              subtitle: Text(election.prefecture),
            ),
          ),
        Text(
          '候補者数は出典で確認していないため表示していません。'
          '最新の日程と候補者は党公式ページで確認してください。',
          style: textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => _openUrl(kokuminMonthlyElectionsSourceUrl),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('出典: 国民民主党公式 地方自治体選挙情報'),
          ),
        ),
      ],
    );
  }
}

class _SourcedCard extends StatelessWidget {
  const _SourcedCard({
    required this.title,
    required this.children,
    this.sourceLabel,
    this.sourceUrl,
    this.onOpenSource,
  });

  final String title;
  final List<Widget> children;
  final String? sourceLabel;
  final String? sourceUrl;
  final ValueChanged<String>? onOpenSource;

  @override
  Widget build(BuildContext context) {
    final url = sourceUrl;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            ...children,
            if (url != null) ...[
              const SizedBox(height: 8),
              SelectableText(url, style: Theme.of(context).textTheme.bodySmall),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => onOpenSource?.call(url),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: Text(sourceLabel ?? '出典を開く'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
