import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/data/dpj_official_endorsements.dart';
import 'package:my_web_app/data/kokumin_local_election_verified_facts.dart';
import 'package:my_web_app/pages/election_management_dashboard.dart';

/// `/election-dashboard` の表示契約:
/// AI 生成 JSON の未検証数値（都道府県配分・年齢・紹介文）を出さず、
/// 出典と基準日を確認した値だけを表示する。
void main() {
  Future<void> pumpDashboard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: ElectionManagementDashboard()),
    );
    await tester.pumpAndSettle();
  }

  Finder textContaining(String pattern) => find.byWidgetPredicate(
        (widget) =>
            (widget is Text &&
                (widget.data ?? widget.textSpan?.toPlainText() ?? '')
                    .contains(pattern)) ||
            (widget is SelectableText && (widget.data ?? '').contains(pattern)),
      );

  test('出典付き固定値は一次情報どおり', () {
    const goal = kokuminLocalMemberGoal20260405;
    expect(goal.baselineApproxCount, 340);
    expect(goal.targetCount, 700);
    expect(goal.statedOn, '2026-04-05');
    expect(goal.sourceUrl, 'https://new-kokumin.jp/news/business/22060405_1');

    const count = kokuminCandidatePageCount20261225;
    expect(count.totalCount, 528);
    expect(
      count.newcomerCount + count.incumbentCount + count.formerCount,
      count.totalCount,
    );
    expect(count.latestDecisionOn, '2026-12-23');
    expect(count.searchAsOf, '2026-12-25');

    expect(
      kokuminMonthlyElections202701
          .map((e) => '${e.electionDate} ${e.name} ${e.prefecture}'),
      <String>[
        '2027-01-24 中央市議選 山梨県',
        '2027-01-31 田原市議選 愛知県',
        '2027-01-31 下関市議選 山口県',
      ],
    );
  });

  testWidgets('KPIタブは基準日付きの目標と候補者数だけを出典付きで表示する', (tester) async {
    await pumpDashboard(tester);

    expect(textContaining('約340名 → 700名'), findsOneWidget);
    expect(textContaining('現在の現職数ではありません'), findsOneWidget);
    expect(
      textContaining('https://new-kokumin.jp/news/business/22060405_1'),
      findsOneWidget,
    );
    expect(textContaining('2026/04/05時点'), findsOneWidget);
    expect(textContaining('最新決定 2026/12/23'), findsOneWidget);
    expect(textContaining('https://new-kokumin.jp/election-local'), findsOneWidget);
    expect(textContaining('528名'), findsOneWidget);
    expect(textContaining('新人 317名'), findsOneWidget);
    expect(textContaining('現職 198名'), findsOneWidget);
    expect(textContaining('元職 13名'), findsOneWidget);
    expect(textContaining('2026/12/25現在'), findsOneWidget);
    expect(textContaining('代表挨拶に都道府県別の配分数値はありません'), findsOneWidget);

    expect(textContaining('現在の現職数:'), findsNothing);
    expect(textContaining('必要な純増'), findsNothing);
    expect(find.byType(DataTable), findsNothing);
  });

  for (final entry in const {
    'live-data': '推薦 35件',
    'schedule': '2027/01/24 中央市議選',
  }.entries) {
    testWidgets('共有URLから ${entry.key} タブを復元する', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          initialRoute: '/election-dashboard?tab=${entry.key}',
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const ElectionManagementDashboard(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
    });
  }

  testWidgets('公認データタブは党公式PDFの正本を表示し年齢を出さない', (tester) async {
    await pumpDashboard(tester);
    await tester.tap(find.text('公認データ (党公式)'));
    await tester.pumpAndSettle();

    expect(dpjOfficialEndorsementSourceAsOf, '2026-12-25');
    expect(find.text('公認 505件（44都道府県）'), findsOneWidget);
    expect(find.text('推薦 35件'), findsOneWidget);
    expect(textContaining('2026/12/25版'), findsOneWidget);
    expect(textContaining(dpjOfficialEndorsementSourceUrl), findsOneWidget);
    expect(textContaining('歳'), findsNothing);
    expect(textContaining('年齢・経歴など候補者個人の情報はこの画面では表示しません'), findsOneWidget);
  });

  testWidgets('選挙スケジュールタブは今月の選挙3件を出典・取得日付きで表示する', (tester) async {
    await pumpDashboard(tester);
    await tester.tap(find.text('選挙スケジュール'));
    await tester.pumpAndSettle();

    expect(textContaining('2027/01/01取得'), findsOneWidget);
    expect(textContaining('2027/01/24 中央市議選'), findsOneWidget);
    expect(textContaining('2027/01/31 田原市議選'), findsOneWidget);
    expect(textContaining('2027/01/31 下関市議選'), findsOneWidget);
    expect(textContaining('スケジュールデータがありません'), findsNothing);
  });
}
