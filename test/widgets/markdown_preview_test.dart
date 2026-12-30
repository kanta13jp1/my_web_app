import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/widgets/markdown_preview.dart';

void main() {
  testWidgets(
    'MarkdownPreview renders callout, expandable toggle, and selectable wikilinks',
    (tester) async {
      String? tappedLink;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MarkdownPreview(
                data: '> [!NOTE]\n'
                    '> コールアウト本文\n\n'
                    '<details>\n<summary>クリックで展開</summary>\n\n隠れた詳細テキスト\n</details>\n\n'
                    '関連: [[次のノート]]',
                onWikiLinkTap: (target) => tappedLink = target,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('NOTE'), findsOneWidget);
      expect(find.text('コールアウト本文'), findsOneWidget);
      expect(find.text('クリックで展開'), findsOneWidget);

      await tester.tap(find.text('クリックで展開'));
      await tester.pumpAndSettle();
      expect(find.text('隠れた詳細テキスト'), findsOneWidget);

      final selectableFinder = find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            (widget.textSpan?.toPlainText().contains('次のノート') ?? false),
      );
      expect(selectableFinder, findsOneWidget);

      final SelectableText selectable = tester.widget<SelectableText>(
        selectableFinder,
      );
      GestureRecognizer? linkRecognizer;
      selectable.textSpan?.visitChildren((span) {
        if (span is TextSpan && span.text == '次のノート') {
          linkRecognizer = span.recognizer;
          return false;
        }
        return true;
      });
      expect(linkRecognizer, isA<TapGestureRecognizer>());
      (linkRecognizer! as TapGestureRecognizer).onTap?.call();
      await tester.pumpAndSettle();
      expect(tappedLink, '次のノート');
    },
  );

  testWidgets(
    'MarkdownPreview triggers onWikiLinkTap on tap when selectable is false',
    (tester) async {
      String? tappedLink;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MarkdownPreview(
                selectable: false,
                data: '[[次のノート]]',
                onWikiLinkTap: (target) => tappedLink = target,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final richTextFinder = find.textContaining('次のノート', findRichText: true);
      expect(richTextFinder, findsOneWidget);

      await tester
          .tapAt(tester.getTopLeft(richTextFinder) + const Offset(12, 8));
      await tester.pumpAndSettle();
      expect(tappedLink, '次のノート');
    },
  );

  testWidgets(
    'MarkdownPreview safely ignores malformed link URIs without throwing',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MarkdownPreview(
                selectable: false,
                data: '[不正リンク](http://[::1)',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final linkFinder = find.textContaining('不正リンク', findRichText: true);
      expect(linkFinder, findsOneWidget);

      await tester.tapAt(tester.getTopLeft(linkFinder) + const Offset(12, 8));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MarkdownPreview navigates in-app for relative route links',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          routes: {
            '/tokushoho': (_) => const Scaffold(body: Text('特商法ルート')),
          },
          home: const Scaffold(
            body: SingleChildScrollView(
              child: MarkdownPreview(
                selectable: false,
                data: '[特商法](/tokushoho)',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final linkFinder = find.textContaining('特商法', findRichText: true);
      expect(linkFinder, findsOneWidget);

      await tester.tapAt(tester.getTopLeft(linkFinder) + const Offset(12, 8));
      await tester.pumpAndSettle();
      expect(find.text('特商法ルート'), findsOneWidget);
    },
  );

  group('extractEmbeddedPngBase64', () {
    test('returns base64 body when SVG embeds a PNG', () {
      const String svg = '<svg xmlns="http://www.w3.org/2000/svg" '
          'xmlns:xlink="http://www.w3.org/1999/xlink" width="10" height="10">'
          '<image width="10" height="10" '
          'href="data:image/png;base64,iVBORw0K\nGgoAAAANSUhEUg==" />'
          '</svg>';
      expect(extractEmbeddedPngBase64(svg), 'iVBORw0KGgoAAAANSUhEUg==');
    });

    test('returns null for vector SVG without embedded PNG', () {
      const String svg = '<svg xmlns="http://www.w3.org/2000/svg">'
          '<rect width="10" height="10" fill="#000" /></svg>';
      expect(extractEmbeddedPngBase64(svg), isNull);
    });
  });

  group('isEmbeddedPngSvgPath', () {
    test('matches .svg and .svg.xml paths', () {
      expect(isEmbeddedPngSvgPath('/blog-images/a-heading.svg'), isTrue);
      expect(isEmbeddedPngSvgPath('/blog-images/a-heading.svg.xml'), isTrue);
      expect(isEmbeddedPngSvgPath('/blog-images/A-HEADING.SVG.XML'), isTrue);
    });

    test('does not match other image or xml paths', () {
      expect(isEmbeddedPngSvgPath('/blog-images/a.png'), isFalse);
      expect(isEmbeddedPngSvgPath('/sitemap.xml'), isFalse);
    });
  });

  testWidgets(
    'MarkdownPreview renders data URI images with Image.memory',
    (tester) async {
      const String pngBase64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MarkdownPreview(
                selectable: false,
                data: '![埋め込み画像](data:image/png;base64,$pngBase64)',
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // デコード前の Image は 0x0 で、Markdown の ListView 項目が高さ 0 になり
      // 既定の finder では offstage 扱いになるため skipOffstage: false で探す。
      final imageFinder = find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is MemoryImage &&
            listEquals(
              (widget.image as MemoryImage).bytes,
              base64Decode(pngBase64),
            ),
        skipOffstage: false,
      );
      expect(imageFinder, findsOneWidget);

      // 実際にデコードさせ、errorBuilder に落ちず表示されることを確認する。
      final Image image = tester.widget<Image>(imageFinder);
      await tester.runAsync(
        () => precacheImage(image.image, tester.element(imageFinder)),
      );
      await tester.pumpAndSettle();

      expect(tester.getSize(imageFinder), const Size(1, 1));
      expect(find.byType(MarkdownImageFallback), findsNothing);
      expect(find.text('!埋め込み画像'), findsNothing);
    },
  );

  testWidgets(
    'MarkdownPreview shows alt caption without "!" for unsupported image paths',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MarkdownPreview(
                selectable: false,
                data: '![見出し画像: 説明文](images/missing.png)',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('見出し画像: 説明文'), findsOneWidget);
      expect(find.textContaining('!見出し画像'), findsNothing);
      expect(find.byType(MarkdownImageFallback), findsOneWidget);
    },
  );

  testWidgets(
    'MarkdownPreview falls back to alt caption when a network image fails',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MarkdownPreview(
                selectable: false,
                data: '![読込失敗画像](https://example.com/missing.png)',
              ),
            ),
          ),
        ),
      );

      // 読込前の Image は 0x0 で offstage 扱いになるため skipOffstage: false。
      final imageFinder = find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is NetworkImage &&
            (widget.image as NetworkImage).url ==
                'https://example.com/missing.png',
        skipOffstage: false,
      );
      expect(imageFinder, findsOneWidget);

      // flutter_test の HttpClient は常に 400 を返すため読込は失敗する。
      // 失敗の通知は実時間で届くので、フォールバックが出るまで上限付きで待つ。
      for (int i = 0;
          i < 50 && find.byType(MarkdownImageFallback).evaluate().isEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }

      expect(find.byType(MarkdownImageFallback), findsOneWidget);
      expect(find.text('読込失敗画像'), findsOneWidget);
      expect(find.textContaining('!読込失敗画像'), findsNothing);
    },
  );
}
