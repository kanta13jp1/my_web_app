import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/daily_number_game.dart';
import 'package:my_web_app/pages/daily_number_game_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: DailyNumberGamePage()));
    await tester.pumpAndSettle();
  }

  Future<void> enterDigits(WidgetTester tester, List<int> digits) async {
    for (var i = 0; i < digits.length; i++) {
      await tester.enterText(
        find.byKey(Key('daily_number_digit_input_$i')),
        '${digits[i]}',
      );
    }
  }

  testWidgets('タイトルと残り回数が表示される', (tester) async {
    await pumpPage(tester);

    expect(find.text('日替わり数字当て'), findsOneWidget);
    expect(find.text('残り6回'), findsOneWidget);
    expect(find.byKey(const Key('daily_number_submit')), findsOneWidget);
  });

  testWidgets('重複した数字はエラーになり回数を消費しない', (tester) async {
    await pumpPage(tester);

    await enterDigits(tester, const [1, 1, 1, 1]);
    await tester.tap(find.byKey(const Key('daily_number_submit')));
    await tester.pump();

    expect(find.text('同じ数字は使えません。重複のない4桁にしてください'), findsOneWidget);
    expect(find.text('残り6回'), findsOneWidget);
    expect(find.byKey(const Key('daily_number_result')), findsNothing);
  });

  testWidgets('未入力ではエラーになり回数を消費しない', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byKey(const Key('daily_number_submit')));
    await tester.pump();

    expect(find.text('4つの欄すべてに数字を入力してください'), findsOneWidget);
    expect(find.text('残り6回'), findsOneWidget);
  });

  testWidgets('正解を入力すると正解表示になり履歴が残る', (tester) async {
    await pumpPage(tester);

    final answer = DailyNumberGame.answerForDate(DateTime.now());
    await enterDigits(tester, answer);
    await tester.tap(find.byKey(const Key('daily_number_submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('daily_number_result')), findsOneWidget);
    expect(find.text('正解です！'), findsOneWidget);
    expect(find.text('1回目'), findsOneWidget);
  });

  testWidgets('間違った予想は履歴に残り残り回数が減る', (tester) async {
    await pumpPage(tester);

    // 答えの先頭は0にならないため、この予想は必ず不正解になる。
    await enterDigits(tester, const [0, 1, 2, 3]);
    await tester.tap(find.byKey(const Key('daily_number_submit')));
    await tester.pumpAndSettle();

    expect(find.text('残り5回'), findsOneWidget);
    expect(find.text('1回目'), findsOneWidget);
    expect(find.byKey(const Key('daily_number_result')), findsNothing);
  });
}
