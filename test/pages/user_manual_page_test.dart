import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/user_manual_page.dart';

void main() {
  testWidgets('explains supported import formats and archive limitations', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: UserManualPage()));
    await tester.scrollUntilVisible(
      find.textContaining('ZIP を解凍し、中の .csv'),
      500,
      maxScrolls: 30,
    );

    expect(find.textContaining('ZIP を解凍し、中の .csv'), findsOneWidget);
    expect(find.textContaining('「Excel (XLSX)」を選び'), findsOneWidget);
    expect(find.textContaining('「内容」列の値を本文として'), findsOneWidget);
    expect(
      find.textContaining('金額・日付を会計データとして復元する機能ではありません'),
      findsOneWidget,
    );
    expect(find.textContaining('直接インポート未対応'), findsOneWidget);
    expect(find.textContaining('.md または .txt'), findsOneWidget);
    expect(find.textContaining('.tar.gz 形式'), findsOneWidget);
    expect(find.textContaining('ダウンロードした ZIP を選択'), findsNothing);
    expect(find.textContaining('ツイート履歴をノートとして取り込みます'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'discloses paid plans instead of claiming every feature is free',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: UserManualPage()));

      expect(find.textContaining('主要機能は無料で始められます'), findsOneWidget);
      expect(find.textContaining('Pro・Teamなどの有料プラン'), findsOneWidget);
      expect(find.textContaining('料金・対象機能・解約条件'), findsOneWidget);
      expect(find.textContaining('完全無料'), findsNothing);
    },
  );

  testWidgets(
    'frames feature comparison factually without unverified superiority claims',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: UserManualPage()));
      await tester.scrollUntilVisible(
        find.text('4. 独自機能・機能差の一覧（比較条件の明記）'),
        500,
        maxScrolls: 30,
      );

      expect(find.textContaining('競合21製品を上回る'), findsNothing);
      expect(find.text('4. 独自機能・機能差の一覧（比較条件の明記）'), findsOneWidget);
      expect(
        find.textContaining('顧客成果の優位性を実証したものではありません'),
        findsOneWidget,
      );
      expect(find.textContaining('実ユーザー比較成果は未検証です'), findsOneWidget);
    },
  );

  testWidgets(
    'shows FAQ section with pricing, cancellation, and legal route guidance',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: UserManualPage()));
      await tester.scrollUntilVisible(
        find.text('よくある質問（FAQ）'),
        500,
        maxScrolls: 40,
      );

      expect(find.text('よくある質問（FAQ）'), findsOneWidget);
      expect(find.textContaining('Q1. 登録不要・無料で試せますか？'), findsOneWidget);
      expect(find.textContaining('/pricing・/billing'), findsOneWidget);
      expect(find.textContaining('/tokushoho'), findsOneWidget);
      expect(find.textContaining('完全無料'), findsNothing);
    },
  );

  testWidgets(
    'opens feedback form route from FAQ support button',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          routes: <String, WidgetBuilder>{
            '/feedback': (_) => const Scaffold(body: Text('お問い合わせフォーム')),
          },
          home: const UserManualPage(),
        ),
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('user_manual_open_feedback_button')),
        500,
        maxScrolls: 40,
      );

      expect(find.text('ご意見・お問い合わせフォームを開く'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('user_manual_open_feedback_button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('お問い合わせフォーム'), findsOneWidget);
    },
  );
}
