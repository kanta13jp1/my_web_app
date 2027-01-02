import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/note_hub_page.dart';

void main() {
  const expectedRoutes = <String>{
    '/note-list',
    '/note-editor',
    '/notes-library',
    '/reality-check',
    '/voice-memo',
    '/ai-search',
    '/semantic-search',
    '/memory-search',
    '/note-collections',
    '/note-tags',
    '/note-tasks',
    '/note-navigation',
    '/categories',
    '/public-memos',
    '/note-comments',
    '/memo-reactions',
    '/medical-notes',
  };

  test('noteHubDestinations has 17 entries matching expected routes', () {
    expect(noteHubDestinations, hasLength(17));
    expect(
      noteHubDestinations.map((d) => d.route).toSet(),
      equals(expectedRoutes),
    );
  });

  test('noteHubDestinations has no duplicate routes', () {
    final routes = noteHubDestinations.map((d) => d.route).toList();
    expect(routes.toSet().length, routes.length);
  });

  testWidgets('NoteHubPage shows title and representative items',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: NoteHubPage()));
    await tester.pumpAndSettle();

    expect(find.text('ノート統合'), findsOneWidget);

    final scrollable = find.byType(Scrollable).first;
    for (final label in <String>['メモ一覧', '音声メモ・文字起こし', 'AIノート検索']) {
      await tester.scrollUntilVisible(
        find.text(label),
        200,
        scrollable: scrollable,
      );
      expect(find.text(label), findsOneWidget);
    }
  });
}
