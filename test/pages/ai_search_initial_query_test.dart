import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/ai_search_page.dart';

void main() {
  testWidgets(
    'prefills search field when initialQuery is provided',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AiSearchPage(
            initialQuery: 'flutter',
            search: (_) async => const <String, dynamic>{
              'results': <Map<String, dynamic>>[],
            },
          ),
        ),
      );
      await tester.pump();

      final textField = tester.widget<TextField>(find.byType(TextField).first);
      expect(textField.controller?.text, 'flutter');
    },
  );
}
