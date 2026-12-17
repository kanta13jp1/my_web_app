import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/material_tts_text.dart';

/// Text-preparation contract for Issue #6935 (material TTS).
///
/// These tests assert the user-visible contract of the speech text —
/// the wording of the material survives, the Markdown syntax does not —
/// without depending on any private implementation detail.
void main() {
  group('materialTtsPlainText', () {
    test('keeps the wording but strips heading, emphasis and link syntax', () {
      const markdown = '# 見出し\n\n'
          'これは **太字** と [リンク](https://example.com) と `code` です。';
      final plain = materialTtsPlainText(markdown);

      expect(plain, contains('見出し'));
      expect(plain, contains('太字'));
      expect(plain, contains('リンク'));
      expect(plain, contains('code'));
      expect(plain, isNot(contains('#')));
      expect(plain, isNot(contains('**')));
      expect(plain, isNot(contains('https://')));
      expect(plain, isNot(contains('`')));
    });

    test('drops code fences and HTML tags but keeps their text', () {
      const markdown = '```dart\nvoid main() {}\n```\n\n'
          '<p>段落です。</p>';
      final plain = materialTtsPlainText(markdown);

      expect(plain, contains('void main() {}'));
      expect(plain, contains('段落です。'));
      expect(plain, isNot(contains('```')));
      expect(plain, isNot(contains('<p>')));
    });

    test('drops table separator rows and collapses whitespace', () {
      const markdown = '| 項目 | 値 |\n| --- | --- |\n| 売上 | 100 |\n\n\n次の行。';
      final plain = materialTtsPlainText(markdown);

      expect(plain, contains('売上'));
      expect(plain, contains('100'));
      expect(plain, contains('次の行。'));
      expect(plain, isNot(contains('---')));
      expect(plain, isNot(contains('\n')));
    });
  });

  group('materialTtsSpeechText', () {
    test('speaks the title before the body', () {
      final speech = materialTtsSpeechText(
        title: 'LLMの基礎',
        body: '本文です。',
      );

      expect(speech.startsWith('LLMの基礎'), isTrue);
      expect(speech, contains('本文です。'));
    });

    test('falls back to whichever side has content', () {
      expect(materialTtsSpeechText(title: '', body: '本文のみ。'), '本文のみ。');
      expect(materialTtsSpeechText(title: '題のみ', body: ''), '題のみ');
      expect(materialTtsSpeechText(title: '', body: ''), '');
    });
  });

  group('materialTtsChunks', () {
    test('short text stays a single chunk', () {
      expect(materialTtsChunks('短い文です。'), ['短い文です。']);
    });

    test('empty text yields no chunks', () {
      expect(materialTtsChunks(''), isEmpty);
      expect(materialTtsChunks('   '), isEmpty);
    });

    test('long text splits into chunks within the limit, keeping sentences',
        () {
      const sentence = 'これはテストの文です。';
      final text = List.filled(30, sentence).join();
      final chunks = materialTtsChunks(text, maxChars: 50);

      expect(chunks.length, greaterThan(1));
      for (final chunk in chunks) {
        expect(chunk.length, lessThanOrEqualTo(50));
        expect(chunk.endsWith('。'), isTrue);
      }
      expect(chunks.join().replaceAll(' ', ''), text);
    });

    test('a single over-long sentence is hard-split within the limit', () {
      final text = List.filled(100, 'あ').join();
      final chunks = materialTtsChunks(text, maxChars: 30);

      expect(chunks.length, 4);
      for (final chunk in chunks) {
        expect(chunk.length, lessThanOrEqualTo(30));
      }
      expect(chunks.join(), text);
    });
  });
}
