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

      final privacyLink = find.textContaining(
        'プライバシーポリシー',
        findRichText: true,
      );
      expect(privacyLink, findsWidgets);
      await tester.tapAt(tester.getCenter(privacyLink.first));
      await tester.pumpAndSettle();

      expect(find.text('プライバシー画面'), findsOneWidget);
    },
  );
}
