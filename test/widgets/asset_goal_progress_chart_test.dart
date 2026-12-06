import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/widgets/asset_goal_progress_chart.dart';

void main() {
  Future<void> pumpChart(
    WidgetTester tester,
    Map<String, Map<String, double>> records, {
    DateTime? today,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AssetGoalProgressChart(
              dailyRecords: records,
              today: today ?? DateTime(2026, 1, 10),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('AssetGoalProgressChart', () {
    testWidgets('shows headline stats and a chart for multi-day records',
        (tester) async {
      await pumpChart(tester, const {
        '2026-01-01': {'bank': 500000, 'card': -200000},
        '2026-01-05': {'bank': 520000, 'card': -190000},
        '2026-01-10': {'bank': 540000, 'card': -180000},
      });

      expect(
        find.byKey(const Key('asset_goal_progress_chart')),
        findsOneWidget,
      );
      expect(find.text('目標進捗'), findsOneWidget);
      expect(find.text('現在の純資産'), findsOneWidget);
      // 純資産 = 540,000 - 180,000 = 360,000
      expect(find.text('¥360,000'), findsOneWidget);
      expect(find.text('目標まであと'), findsOneWidget);
      // 目標まで = 10,000,000 - 360,000 = 9,640,000
      expect(find.text('¥9,640,000'), findsOneWidget);
      expect(find.text('純資産の進捗率'), findsOneWidget);
      expect(find.text('3.6%'), findsOneWidget);
      expect(find.text('総負債の削減率'), findsOneWidget);
      // 削減率 = (200,000 - 180,000) / 200,000 = 10.0%
      expect(find.text('10.0%'), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);
    });

    testWidgets('switches to the liabilities view with the zero goal line',
        (tester) async {
      await pumpChart(tester, const {
        '2026-01-01': {'bank': 500000, 'card': -200000},
        '2026-01-10': {'bank': 540000, 'card': -180000},
      });

      await tester.tap(find.text('総負債'));
      await tester.pump();

      expect(find.byType(LineChart), findsOneWidget);
      expect(find.text('目標 ¥0（完済）'), findsOneWidget);
    });

    testWidgets('period chips switch the visible range', (tester) async {
      await pumpChart(tester, const {
        '2026-01-01': {'bank': 500000},
        '2026-01-10': {'bank': 540000},
      });

      await tester.tap(find.text('30日'));
      await tester.pump();

      expect(find.byType(LineChart), findsOneWidget);
      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, '30日'),
      );
      expect(chip.selected, isTrue);
    });

    testWidgets('shows current values with a note for a single record day',
        (tester) async {
      await pumpChart(
        tester,
        const {
          '2026-01-10': {'bank': 300000, 'card': -120000},
        },
        today: DateTime(2026, 1, 10),
      );

      expect(find.text('¥180,000'), findsOneWidget);
      expect(
        find.byKey(const Key('asset_goal_progress_empty')),
        findsOneWidget,
      );
      expect(find.byType(LineChart), findsNothing);
    });

    testWidgets('shows a placeholder when there are no records',
        (tester) async {
      await pumpChart(tester, const {});

      expect(
        find.byKey(const Key('asset_goal_progress_no_data')),
        findsOneWidget,
      );
      expect(find.byType(LineChart), findsNothing);
    });

    testWidgets('does not overflow on narrow width with large text scale',
        (tester) async {
      for (final direction in TextDirection.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: direction,
              child: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 640),
                  textScaler: TextScaler.linear(2.0),
                ),
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: SizedBox(
                      width: 280,
                      child: AssetGoalProgressChart(
                        dailyRecords: const {
                          '2026-01-01': {'bank': 500000, 'card': -200000},
                          '2026-01-10': {'bank': 540000, 'card': -180000},
                        },
                        today: DateTime(2026, 1, 10),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.text('目標進捗'), findsOneWidget);
        expect(find.text('最終記録 2026/01/10'), findsOneWidget);
      }
    });
  });
}
