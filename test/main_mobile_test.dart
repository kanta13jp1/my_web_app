import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/main_mobile.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('tasks validate empty input, add, toggle, and persist locally', (
    final WidgetTester tester,
  ) async {
    await tester.pumpWidget(const JibunMobileApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('add-task-button')));
    await tester.pumpAndSettle();
    expect(find.text('タスク名を入力してください'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('task-input')),
      '朝の1件を片付ける',
    );
    await tester.tap(find.byKey(const ValueKey<String>('add-task-button')));
    await tester.pumpAndSettle();

    expect(find.text('朝の1件を片付ける'), findsOneWidget);
    expect(find.text('完了 0 / 1 件'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('task-toggle-t1')));
    await tester.pumpAndSettle();
    expect(find.text('完了 1 / 1 件'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const JibunMobileApp());
    await tester.pumpAndSettle();
    expect(find.text('朝の1件を片付ける'), findsOneWidget);
    expect(find.text('完了 1 / 1 件'), findsOneWidget);
  });

  testWidgets('habits and ledger calculate totals and reject invalid amounts', (
    final WidgetTester tester,
  ) async {
    await tester.pumpWidget(const JibunMobileApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('nav-habits')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('habit-toggle-meal_set')),
    );
    await tester.pumpAndSettle();
    expect(find.text('本日の達成 1 / 4'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('nav-ledger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('add-ledger-button')));
    await tester.pumpAndSettle();
    expect(find.text('1以上の整数（円）を入力してください'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('ledger-amount-input')),
      '1200',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('ledger-note-input')),
      'ランチ',
    );
    await tester.tap(find.byKey(const ValueKey<String>('add-ledger-button')));
    await tester.pumpAndSettle();
    expect(find.text('収支差額: ¥-1200'), findsOneWidget);

    await tester.tap(find.text('収入'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('ledger-amount-input')),
      '5000',
    );
    await tester.tap(find.byKey(const ValueKey<String>('add-ledger-button')));
    await tester.pumpAndSettle();
    expect(find.text('収支差額: ¥3800'), findsOneWidget);
  });

  testWidgets('settings show disclaimer, open legal route, and clear data', (
    final WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'jibun_mobile_tasks_v1':
          '[{"id":"t1","title":"削除確認タスク","done":false}]',
    });
    await tester.pumpWidget(const JibunMobileApp());
    await tester.pumpAndSettle();
    expect(find.text('削除確認タスク'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('nav-settings')));
    await tester.pumpAndSettle();
    expect(find.text('ご利用上の注意（非医療免責事項）'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('legal-privacy')));
    await tester.pumpAndSettle();
    expect(find.text('Privacy Policy'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('ご利用上の注意（非医療免責事項）'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('clear-all-data-button')),
      200,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('clear-all-data-button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('confirm-clear-data-button')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('nav-tasks')));
    await tester.pumpAndSettle();
    expect(find.text('削除確認タスク'), findsNothing);
    expect(find.text('完了 0 / 0 件'), findsOneWidget);
  });
}
