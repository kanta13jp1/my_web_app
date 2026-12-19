import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/pillar_records_models.dart';
import 'package:my_web_app/pages/pillar_records_page.dart';
import 'package:my_web_app/services/pillar_records_service.dart';

/// Supabase を初期化せずに分岐を検証するためのフェイク。
class _FakePillarRecordsService extends PillarRecordsService {
  _FakePillarRecordsService({
    this.signedIn = true,
    this.records = const <PillarDailyRecord>[],
  }) : super();

  final bool signedIn;
  final List<PillarDailyRecord> records;

  @override
  bool get isSignedIn => signedIn;

  @override
  Future<List<PillarDailyRecord>> fetchRecords({
    required DateTime from,
    required DateTime to,
  }) async =>
      records;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fixedNow = DateTime(2026, 12, 19, 10);

  testWidgets('未ログインではログインが必要と表示し、記録は出さない', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PillarRecordsPage(
          service: _FakePillarRecordsService(signedIn: false),
          nowProvider: () => fixedNow,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('この機能はログインが必要です'), findsOneWidget);
    expect(find.text('未報告'), findsNothing);
  });

  testWidgets('記録が無い項目は「未報告」と明示される (未達と混同しない)', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: PillarRecordsPage(
          service: _FakePillarRecordsService(
            records: <PillarDailyRecord>[
              PillarDailyRecord(
                recordDate: DateTime(2026, 12, 19),
                itemKey: 'floor_zero',
                pillarNo: 99,
                status: PillarRecordStatus.done,
              ),
              PillarDailyRecord(
                recordDate: DateTime(2026, 12, 19),
                itemKey: 'no_smoking',
                pillarNo: 28,
                status: PillarRecordStatus.notDone,
              ),
            ],
          ),
          nowProvider: () => fixedNow,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 実施・未達・未報告の3状態が同時に出る。
    expect(find.text('実施'), findsWidgets);
    expect(find.text('未達'), findsWidgets);
    expect(find.text('未報告'), findsWidgets);
    // 項目名と柱の対応が見える。
    expect(find.text('床に物を置かない (Floor Zero)'), findsOneWidget);
    expect(find.textContaining('第28柱'), findsWidgets);
    // 禁煙は未達報告があるので連続日数は 0 日 (確定分)。
    final streak = find.textContaining('禁煙の連続日数 (確定分のみ)');
    await tester.scrollUntilVisible(
      streak,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(streak, findsOneWidget);
    expect(find.textContaining('0日 (最終報告日 12月19日時点)'), findsOneWidget);
  });
}
