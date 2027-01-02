import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/widgets/home_primary_action_card.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('fits a 390px viewport in $brightness mode', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final colorScheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF4F46E5),
        brightness: brightness,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: colorScheme),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: HomePrimaryActionCard(
                accentColor: const Color(0xFFFFC107),
                icon: Icons.wb_sunny,
                title: 'モーニング・ブリーフィングを先に実施',
                detail: '朝の優先順位を確定してから他のメニューへ進みます。',
                buttonLabel: 'ブリーフィングへ',
                onPressed: () {},
                aiNudge: '最初の10分で、確認先を1つに絞りましょう。',
                pendingCriticalTaskCount: 2,
              ),
            ),
          ),
        ),
      );

      expect(find.text('今日の1件'), findsOneWidget);
      expect(find.text('ブリーフィングへ'), findsOneWidget);
      expect(find.textContaining('AIの提案:'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  Future<void> pumpCard(WidgetTester tester, String? aiNudge) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomePrimaryActionCard(
            accentColor: const Color(0xFFFFC107),
            icon: Icons.wb_sunny,
            title: 'タイトル',
            detail: '詳細',
            buttonLabel: '開く',
            onPressed: () {},
            aiNudge: aiNudge,
          ),
        ),
      ),
    );
  }

  group('HomePrimaryActionCard.displayAiNudge', () {
    test('returns null for null or empty input', () {
      expect(HomePrimaryActionCard.displayAiNudge(null), isNull);
      expect(HomePrimaryActionCard.displayAiNudge(''), isNull);
      expect(HomePrimaryActionCard.displayAiNudge('   '), isNull);
    });

    test('extracts recommendation from full JSON', () {
      expect(
        HomePrimaryActionCard.displayAiNudge(
          '{"recommendation": "支出だけでは判断できません。", "reason": "x"}',
        ),
        '支出だけでは判断できません。',
      );
    });

    test('falls back to other known keys in order', () {
      expect(
        HomePrimaryActionCard.displayAiNudge('{"foo": 1, "message": "やあ"}'),
        'やあ',
      );
    });

    test('strips markdown code fences', () {
      expect(
        HomePrimaryActionCard.displayAiNudge(
          '```json\n{"recommendation": "朝に確認しましょう"}\n```',
        ),
        '朝に確認しましょう',
      );
    });

    test('extracts body from truncated JSON', () {
      expect(
        HomePrimaryActionCard.displayAiNudge(
          '{"recommendation": "支出だけでは判断できません", "re...',
        ),
        '支出だけでは判断できません',
      );
      expect(
        HomePrimaryActionCard.displayAiNudge(
          '{"recommendation": "家計簿を\\"今日\\"見直す…',
        ),
        '家計簿を"今日"見直す',
      );
    });

    test('returns plain text unchanged (trimmed)', () {
      expect(
        HomePrimaryActionCard.displayAiNudge('  最初の10分で確認しましょう。  '),
        '最初の10分で確認しましょう。',
      );
    });

    test('returns null for JSON without known keys', () {
      expect(HomePrimaryActionCard.displayAiNudge('{"foo": "bar"}'), isNull);
      expect(HomePrimaryActionCard.displayAiNudge('{"foo": "ba'), isNull);
    });
  });

  testWidgets('shows only recommendation body for full JSON nudge', (
    tester,
  ) async {
    await pumpCard(
      tester,
      '{"recommendation": "支出だけでは判断できません。", "reason": "x"}',
    );

    expect(find.text('支出だけでは判断できません。'), findsOneWidget);
    expect(find.textContaining('{'), findsNothing);
    expect(find.textContaining('recommendation'), findsNothing);
  });

  testWidgets('shows extracted body for truncated JSON nudge', (tester) async {
    await pumpCard(tester, '{"recommendation": "支出だけでは判断できません", "re...');

    expect(find.text('支出だけでは判断できません'), findsOneWidget);
    expect(find.textContaining('{'), findsNothing);
    expect(find.textContaining('recommendation'), findsNothing);
  });

  testWidgets('shows plain text nudge unchanged', (tester) async {
    await pumpCard(tester, '最初の10分で、確認先を1つに絞りましょう。');

    expect(find.text('最初の10分で、確認先を1つに絞りましょう。'), findsOneWidget);
  });

  testWidgets('shows nothing for JSON nudge without known keys', (
    tester,
  ) async {
    await pumpCard(tester, '{"foo": "bar"}');

    expect(find.textContaining('{'), findsNothing);
    expect(find.textContaining('foo'), findsNothing);
    expect(find.textContaining('bar'), findsNothing);
  });
}
