import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_web_app/models/election_intelligence.dart';
import 'package:my_web_app/ui/features/election_victory/widgets/kokumin_candidate_counter_card.dart';
import 'package:my_web_app/ui/features/election_victory/widgets/kokumin_representative_announcement_card.dart';
import 'package:my_web_app/ui/features/election_victory/widgets/official_endorsement_summary_card.dart';

/// Pins the user-visible strings of the Kokumin cards after the headline-KPI
/// restyles: totals are promoted to a hero figure and chip values / digit
/// runs are emphasised, but every rendered string (and thus every semantics
/// label) must stay byte-identical.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ja_JP');
  });

  Future<void> verifyCounters(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: KokuminCandidateCounterCard(onOpenSource: (_) {}),
          ),
        ),
      ),
    );

    expect(find.text('候補者・予定候補者 532人'), findsOneWidget);
    expect(find.text('現職 198人'), findsOneWidget);
    expect(find.text('新人 320人'), findsOneWidget);
    expect(find.text('元職 14人'), findsOneWidget);
  }

  testWidgets('counter card keeps the exact total and breakdown labels',
      verifyCounters);
  testWidgets('counter card retains all labels at 344 logical pixels',
      (tester) async {
    tester.view.physicalSize = const Size(344, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await verifyCounters(tester);
  });

  testWidgets('announcement card keeps the exact title and fact labels',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: KokuminRepresentativeAnnouncementCard(onOpenSource: (_) {}),
          ),
        ),
      ),
    );

    expect(find.text('党代表発表（2026/12/11）'), findsOneWidget);
    expect(find.text('現職 426人'), findsOneWidget);
    expect(find.text('新人・元職 335人'), findsOneWidget);
    expect(find.text('全国自治体議員 700人目標'), findsOneWidget);
  });

  testWidgets('summary card keeps the exact total and prefecture labels',
      (tester) async {
    final snapshot = ElectionIntelligenceSnapshot.fromJson({
      'schemaVersion': 1,
      'selectedMode': 'local',
      'modes': <Map<String, dynamic>>[],
      'goals': <Map<String, dynamic>>[],
      'achievements': <Map<String, dynamic>>[],
      'officialEndorsements': {
        'sourceCountsComplete': true,
        'sourceUrl': 'https://new-kokumin.jp/local-election-list',
        'sourceAsOf': '2026-11-27',
        'sourceDocumentSha256': List.filled(64, 'a').join(),
        'totalCount': 463,
        'incumbentCount': 183,
        'newcomerCount': 269,
        'formerCount': 11,
        'recommendationCount': 25,
        'prefectureCount': 43,
        'prefecturalCount': 100,
        'municipalCount': 363,
        'prefectures': [
          {
            'prefecture': '北海道',
            'totalCount': 11,
            'incumbentCount': 2,
            'newcomerCount': 8,
            'formerCount': 1,
            'prefecturalCount': 1,
            'municipalCount': 10,
          },
        ],
      },
    }).officialEndorsements;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OfficialEndorsementSummaryCard(
              snapshot: snapshot,
              onOpenSource: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('公認掲載 463件'), findsOneWidget);
    expect(find.text('掲載内の現職 183件'), findsOneWidget);
    expect(find.text('掲載内の新人 269件'), findsOneWidget);
    expect(find.text('掲載内の元職 11件'), findsOneWidget);

    await tester.tap(find.text('都道府県別の公認掲載件数'));
    await tester.pumpAndSettle();
    expect(
      find.text('北海道 11件 (現職2 / 新人8 / 元職1) [都道府県議1 / 市区町村議10]'),
      findsOneWidget,
    );
  });
}
