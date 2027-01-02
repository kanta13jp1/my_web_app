import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String source;

  setUpAll(() {
    source = File(
      'lib/pages/gemini_university_v2_page.dart',
    ).readAsStringSync();
  });

  group('AI大学 表示整理の契約', () {
    test('学び方ストリップに見出しと3手順がある', () {
      expect(source, contains('Widget _buildUniversityGuide()'));
      expect(source, contains("Key('ai_university_guide')"));
      expect(source, contains("'学び方'"));
      expect(source, contains('1 会社を選ぶ（タブ／検索）'));
      expect(source, contains('2 入口を選ぶ（動画／ジャンル）'));
      expect(source, contains('3 教材で学ぶ'));
      expect(source, contains('Wrap('));
    });

    test('入口は初期状態で折りたたまれた ExpansionTile', () {
      expect(source, contains("Key('ai_university_entry_expansion')"));
      expect(source, contains('入口を選ぶ（動画・ジャンル）'));
      expect(source, contains('initiallyExpanded: false'));
      final expansion = source.indexOf("Key('ai_university_entry_expansion')");
      final banner = source.indexOf('_buildPublishedVideoBanner(),', expansion);
      final shelf = source.indexOf('_buildGenreShelf(),', expansion);
      expect(banner, greaterThan(expansion));
      expect(shelf, greaterThan(banner));
    });

    test('教材見出しと Key がある', () {
      expect(source, contains("Key('ai_university_materials_heading')"));
      expect(source, contains("'教材'"));
    });

    test('body の並び順は 案内→入口→教材見出し→教材エリア', () {
      final body = source.indexOf('body: Column(');
      expect(body, greaterThan(-1));
      final guide = source.indexOf('_buildUniversityGuide(),', body);
      final entry = source.indexOf(
        "Key('ai_university_entry_expansion')",
        body,
      );
      final heading = source.indexOf(
        "Key('ai_university_materials_heading')",
        body,
      );
      final materials = source.indexOf('child: isCompact', body);
      final error = source.indexOf('if (_error != null)', body);
      final mobile = source.indexOf(
        'if (isCompact) _buildMobileProviderSelector(tc),',
        body,
      );
      expect(error, greaterThan(body));
      expect(guide, greaterThan(error));
      expect(mobile, greaterThan(guide));
      expect(entry, greaterThan(mobile));
      expect(heading, greaterThan(entry));
      expect(materials, greaterThan(heading));
    });
  });
}
