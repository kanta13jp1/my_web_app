import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/legal_document_page.dart';

void main() {
  testWidgets(
    'LegalDocumentPage navigates in-app for relative links in terms.md',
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

      final selectableFinder = find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            (widget.textSpan?.toPlainText().contains('プライバシーポリシー') ?? false),
      );
      expect(selectableFinder, findsWidgets);

      GestureRecognizer? linkRecognizer;
      for (final element in selectableFinder.evaluate()) {
        final selectable = element.widget as SelectableText;
        selectable.textSpan?.visitChildren((span) {
          if (span is TextSpan &&
              span.text == 'プライバシーポリシー' &&
              span.recognizer is TapGestureRecognizer) {
            linkRecognizer = span.recognizer;
            return false;
          }
          return true;
        });
        if (linkRecognizer != null) break;
      }

      expect(linkRecognizer, isA<TapGestureRecognizer>());
      (linkRecognizer! as TapGestureRecognizer).onTap?.call();
      await tester.pumpAndSettle();

      expect(find.text('プライバシー画面'), findsOneWidget);
    },
  );
}
