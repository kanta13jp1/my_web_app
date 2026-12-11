import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/utils/blog_content_utils.dart';

void main() {
  group('stripBlogFrontmatter', () {
    test('removes leading YAML frontmatter while keeping mid-article hr', () {
      const raw = '---\ntitle: "Sample"\npublished: false\n---\n\n'
          '# 見出し\n\n---\n\n本文です。';
      expect(
        stripBlogFrontmatter(raw),
        '# 見出し\n\n---\n\n本文です。',
      );
    });

    test('supports CRLF frontmatter and null/empty inputs', () {
      const crlf = '---\r\ntitle: "CRLF"\r\n---\r\n本文';
      expect(stripBlogFrontmatter(crlf), '本文');
      expect(stripBlogFrontmatter(null), '');
      expect(stripBlogFrontmatter('   '), '');
    });
  });

  group('extractBlogExcerpt', () {
    test('strips frontmatter and markdown when explicit excerpt is empty', () {
      final excerpt = extractBlogExcerpt({
        'excerpt': '',
        'content': '---\ntitle: "YAML"\npublished: false\n---\n\n'
            '# タイトル\n\nこれは**実用**ガイドです。[詳細](https://example.com)',
      });
      expect(excerpt, 'これは実用ガイドです。詳細');
      expect(excerpt, isNot(contains('published: false')));
    });

    test('prefers explicit excerpt after stripping leading frontmatter', () {
      final excerpt = extractBlogExcerpt({
        'excerpt': '明示サマリ',
        'content': '本文',
      });
      expect(excerpt, '明示サマリ');
    });

    test('truncates long text to maxLength with ellipsis', () {
      final excerpt = extractBlogExcerpt(
        {'content': 'あ' * 200},
        maxLength: 10,
      );
      expect(excerpt, '${'あ' * 10}…');
    });
  });

  group('formatBlogPlatformLabel', () {
    test('maps known and fallback platform codes safely', () {
      expect(formatBlogPlatformLabel('app'), '公式ブログ');
      expect(formatBlogPlatformLabel('qiita'), 'Qiita');
      expect(formatBlogPlatformLabel('devto'), 'dev.to');
      expect(formatBlogPlatformLabel('zenn'), 'Zenn');
      expect(formatBlogPlatformLabel('medium'), 'Medium');
      expect(formatBlogPlatformLabel(''), '');
    });
  });

  group('parseBlogDateJst', () {
    test('converts UTC timestamps to the JST calendar day', () {
      final d = parseBlogDateJst('2026-11-28T22:00:00Z')!;
      expect([d.year, d.month, d.day, d.hour], [2026, 11, 29, 7]);
    });

    test('keeps offset timestamps on the same JST day', () {
      final d = parseBlogDateJst('2026-07-01T09:30:00+09:00')!;
      expect([d.month, d.day, d.hour, d.minute], [7, 1, 9, 30]);
    });

    test('returns null for missing or invalid values', () {
      expect(parseBlogDateJst(null), isNull);
      expect(parseBlogDateJst('not-a-date'), isNull);
    });
  });

  group('estimateBlogReadingMinutes', () {
    test('uses about 500 Japanese characters per minute', () {
      expect(estimateBlogReadingMinutes(''), 1);
      expect(estimateBlogReadingMinutes('あ' * 500), 1);
      expect(estimateBlogReadingMinutes('あ' * 501), 2);
      expect(estimateBlogReadingMinutes('[リンク](https://example.com)'), 1);
    });
  });

  group('splitBlogSections', () {
    test('splits on H2 headings and ignores headings inside code fences', () {
      final sections = splitBlogSections(
        '導入です。\n\n## 手順1\n本文1\n```\n## コード内\n```\n## 手順2 ##\n本文2',
      );
      expect(sections.map((s) => s.heading).toList(), [null, '手順1', '手順2']);
      expect(sections[1].markdown, contains('## コード内'));
      expect(sections[2].markdown, contains('本文2'));
    });
  });

  group('blogBodyStartsWith', () {
    test('detects an excerpt that repeats the opening paragraph', () {
      const body = '会議のメモが長いほど、次の日に「誰が何をするか」を探す時間が増えます。\n\n## 決定';
      expect(blogBodyStartsWith(body, '会議のメモが長いほど、次の日に「誰が何をするか」を探す…'), isTrue);
      expect(blogBodyStartsWith(body, '決定・担当・確認日の3行で翌日の作業に変える手順です。'), isFalse);
      expect(blogBodyStartsWith(body, ''), isFalse);
    });
  });
}
