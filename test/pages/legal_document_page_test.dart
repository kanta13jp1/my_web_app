import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/legal_document_page.dart';

GestureRecognizer? _findLinkRecognizer(WidgetTester tester, String label) {
  final selectableFinder = find.byWidgetPredicate(
    (widget) =>
        widget is SelectableText &&
        (widget.textSpan?.toPlainText().contains(label) ?? false),
  );
  for (final element in selectableFinder.evaluate()) {
    final selectable = element.widget as SelectableText;
    GestureRecognizer? match;
    selectable.textSpan?.visitChildren((span) {
      if (span is TextSpan &&
          span.text == label &&
          span.recognizer is TapGestureRecognizer) {
        match = span.recognizer;
        return false;
      }
      return true;
    });
    if (match != null) return match;
  }
  return null;
}

void main() {
  testWidgets(
    'LegalDocumentPage renders separated privacy and tokusho links in terms.md',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          routes: {
            '/privacy': (_) => const Scaffold(body: Text('プライバシー画面')),
            '/tokusho': (_) => const Scaffold(body: Text('特商法画面')),
          },
          home: const LegalDocumentPage(
            assetPath: 'assets/legal/terms.md',
            appBarTitle: '利用規約',
            heading: 'TERMS',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final privacyBlock = find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            (widget.textSpan?.toPlainText().contains('個人情報の取扱いについては') ?? false),
      );
      expect(privacyBlock, findsOneWidget);
      expect(
        (tester.widget<SelectableText>(privacyBlock).textSpan?.toPlainText() ??
                '')
            .contains('特定商取引法に基づく表記'),
        isFalse,
      );

      final privacyLink = _findLinkRecognizer(tester, 'プライバシーポリシー');
      expect(privacyLink, isA<TapGestureRecognizer>());
      (privacyLink! as TapGestureRecognizer).onTap?.call();
      await tester.pumpAndSettle();
      expect(find.text('プライバシー画面'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          routes: {
            '/privacy': (_) => const Scaffold(body: Text('プライバシー画面')),
            '/tokusho': (_) => const Scaffold(body: Text('特商法画面')),
          },
          home: const LegalDocumentPage(
            assetPath: 'assets/legal/terms.md',
            appBarTitle: '利用規約',
            heading: 'TERMS',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tokushoLink = _findLinkRecognizer(tester, '特定商取引法に基づく表記');
      expect(tokushoLink, isA<TapGestureRecognizer>());
      (tokushoLink! as TapGestureRecognizer).onTap?.call();
      await tester.pumpAndSettle();
      expect(find.text('特商法画面'), findsOneWidget);
    },
  );
}
