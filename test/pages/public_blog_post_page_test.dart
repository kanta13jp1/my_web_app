import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_web_app/pages/public_blog_post_page.dart';
import 'package:my_web_app/widgets/blog_cover_image.dart';
import 'package:my_web_app/widgets/blog_reading_theme.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ja');
  });

  Widget buildApp({
    required Future<Map<String, dynamic>?> Function(String id) loader,
    String? postId = 'post-1',
    Size? surfaceSize,
    double textScale = 1.0,
    Future<List<Map<String, dynamic>>> Function()? relatedLoader,
  }) {
    return MaterialApp(
      key: ValueKey(postId),
      routes: {
        '/': (_) => Scaffold(
              appBar: AppBar(title: const Text('無料AI体験トップ')),
              body: const Text('トップ体験画面'),
            ),
        '/blog': (_) => Scaffold(
              appBar: AppBar(title: const Text('ブログ一覧')),
              body: const Text('一覧画面'),
            ),
      },
      initialRoute: '/blog/post',
      onGenerateRoute: (settings) {
        // 体験導線は `/?lp_intent=trial...` へ遷移する。遷移先 URL を表示して
        // テストから検証できるようにする。
        if (settings.name?.startsWith('/?') ?? false) {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('無料AI体験トップ')),
              body: Column(
                children: [
                  const Text('トップ体験画面'),
                  Text('route:${settings.name}'),
                ],
              ),
            ),
          );
        }
        if (settings.name == '/blog/post') {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (context) {
              final child = PublicBlogPostPage(
                postId: postId,
                postLoader: loader,
                relatedLoader: relatedLoader ?? () async => const [],
                currentUserIdProvider: () => null,
              );
              if (textScale == 1.0) return child;
              return MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(textScale),
                ),
                child: child,
              );
            },
          );
        }
        return null;
      },
    );
  }

  testWidgets('strips raw YAML frontmatter and navigates from AI trial CTA',
      (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        buildApp(
          loader: (_) async => {
            'id': 'post-1',
            'title': '収支棚卸し手順',
            'posted_at': '2026-11-27T00:00:00Z',
            'status': 'posted',
            'content': '---\ntitle: "収支棚卸し手順"\npublished: false\n---\n\n'
                '## 3つの確認ポイント\n\nまずは1件だけ試せます。',
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('収支棚卸し手順'), findsOneWidget);
      expect(find.textContaining('published: false'), findsNothing);
      expect(find.textContaining('3つの確認ポイント'), findsOneWidget);
      expect(find.text('まずは無料で1件、AI体験を試してみませんか？'), findsOneWidget);
      expect(find.text('無料で1件AI体験を試す'), findsOneWidget);
      // 説明文は確認ポイントと重複させず、体験で得られることを伝える。
      expect(find.byKey(const Key('blog_trial_cta_benefit')), findsOneWidget);
      expect(find.textContaining('登録不要で1件試して'), findsNothing);
      // ボタンの直前で登録・費用・所要時間の不安を解消する確認ポイント。
      expect(find.byKey(const Key('blog_trial_cta_points')), findsOneWidget);
      expect(find.text('登録不要'), findsOneWidget);
      expect(find.text('無料で1件'), findsOneWidget);
      expect(find.text('約1分で完了'), findsOneWidget);

      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      await tester.ensureVisible(find.text('無料で1件AI体験を試す'));
      await tester.tap(find.text('無料で1件AI体験を試す'));
      await tester.pumpAndSettle();

      expect(find.text('トップ体験画面'), findsOneWidget);
      // LP 冒頭ではなく体験セクションへ直行し、ブログ経由と計測できること。
      expect(
        find.text('route:${blogTrialRouteFor(BlogTrialPlacement.postEnd)}'),
        findsOneWidget,
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets('shows a footer AI trial CTA after related posts',
      (tester) async {
    await tester.pumpWidget(
      buildApp(
        loader: (_) async => {
          'id': 'post-1',
          'title': '収支棚卸し手順',
          'posted_at': '2026-11-27T00:00:00Z',
          'status': 'posted',
          'content': '## 手順\n\nまずは1件だけ試せます。',
        },
        relatedLoader: () async => [
          {
            'id': 'post-2',
            'title': '関連する手順記事',
            'posted_at': '2026-11-26T00:00:00Z',
            'status': 'posted',
            'content': '本文',
          },
        ],
      ),
    );
    await tester.pumpAndSettle();

    final footer = find.byKey(const Key('blog_trial_cta_footer'));
    expect(footer, findsOneWidget);
    expect(find.text('無料で1件AI体験を試す'), findsNWidgets(2));

    final footerButton = find.descendant(
      of: footer,
      matching: find.text('無料で1件AI体験を試す'),
    );
    await tester.ensureVisible(footerButton);
    await tester.tap(footerButton);
    await tester.pumpAndSettle();

    expect(find.text('トップ体験画面'), findsOneWidget);
  });

  testWidgets('hides the footer CTA when there are no related posts',
      (tester) async {
    await tester.pumpWidget(
      buildApp(
        loader: (_) async => {
          'id': 'post-1',
          'title': '収支棚卸し手順',
          'posted_at': '2026-11-27T00:00:00Z',
          'status': 'posted',
          'content': '## 手順\n\n本文',
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('blog_trial_cta_footer')), findsNothing);
    expect(find.text('無料で1件AI体験を試す'), findsOneWidget);
  });

  testWidgets('renders empty and error states without crashing',
      (tester) async {
    await tester.pumpWidget(
      buildApp(
        postId: 'post-empty',
        loader: (_) async => null,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('記事が見つかりません'), findsOneWidget);

    await tester.pumpWidget(
      buildApp(
        postId: 'post-error',
        loader: (_) async => throw Exception('network timeout'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('記事の読み込みに失敗しました'), findsOneWidget);
  });

  testWidgets('does not overflow at 320x568 with 2x text scaling',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      buildApp(
        textScale: 2.0,
        loader: (_) async => {
          'id': 'post-2',
          'title': '狭幅と拡大文字での表示テスト記事タイトル',
          'posted_at': '2026-11-27T00:00:00Z',
          'status': 'posted',
          'content': '本文テストです。',
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('無料で1件AI体験を試す'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows JST date, reading time and a tappable table of contents',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      buildApp(
        loader: (_) async => {
          'id': 'post-3',
          'title': '週次ふりかえり',
          // UTC 22:00 は日本時間で翌日 07:00。
          'posted_at': '2026-11-28T22:00:00Z',
          'status': 'posted',
          'target_platforms': ['app'],
          'content': '導入です。\n\n## 手順A\n${'本文' * 200}\n\n'
              '## 手順B\n${'本文' * 200}\n\n## 手順C\n最後の本文です。',
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2026年11月29日'), findsOneWidget);
    expect(find.text('2026年11月28日'), findsNothing);
    expect(find.textContaining('分で読める'), findsOneWidget);
    expect(find.text('目次'), findsOneWidget);
    expect(find.text('手順C'), findsWidgets);

    await tester.tap(find.text('手順C').first);
    await tester.pumpAndSettle();
    expect(find.text('最後の本文です。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a mid-article trial CTA only for long posts',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      buildApp(
        loader: (_) async => {
          'id': 'post-long',
          'title': '長い記事',
          'posted_at': '2026-11-27T00:00:00Z',
          'status': 'posted',
          'content': '導入です。\n\n## 手順1\n\n一つ目。\n\n## 手順2\n\n二つ目。',
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('この手順、AIで1件だけ試せます（無料）'), findsOneWidget);
    // 途中の導線にも末尾と同じ確認ポイントを1行で添える。
    expect(find.byKey(const Key('blog_inline_trial_points')), findsOneWidget);
    expect(find.text('登録不要・無料で1件・約1分で完了'), findsOneWidget);
    expect(find.text('無料で1件AI体験を試す'), findsOneWidget);
    await tester.ensureVisible(find.text('無料で1件試す'));
    await tester.tap(find.text('無料で1件試す'));
    await tester.pumpAndSettle();
    expect(find.text('トップ体験画面'), findsOneWidget);
    // 途中の導線も末尾と同じく体験セクションへ直行すること。
    expect(
      find.text('route:${blogTrialRouteFor(BlogTrialPlacement.postInline)}'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      buildApp(
        postId: 'post-short',
        loader: (_) async => {
          'id': 'post-short',
          'title': '短い記事',
          'posted_at': '2026-11-27T00:00:00Z',
          'status': 'posted',
          'content': '本文だけです。',
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('この手順、AIで1件だけ試せます（無料）'), findsNothing);
    expect(find.byKey(const Key('blog_inline_trial_points')), findsNothing);
  });

  testWidgets('table of contents highlights the section being read',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      buildApp(
        loader: (_) async => {
          'id': 'post-spy',
          'title': 'スクロールスパイ確認',
          'posted_at': '2026-11-27T00:00:00Z',
          'status': 'posted',
          'content': '導入です。\n\n## 手順A\n${'本文' * 400}\n\n'
              '## 手順B\n${'本文' * 400}\n\n## 手順C\n${'本文' * 400}',
        },
      ),
    );
    await tester.pumpAndSettle();

    Text tocEntry(String label) => tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('blog_toc')),
            matching: find.text(label),
          ),
        );

    // 先頭ではどの見出しも現在位置として強調されていない。
    for (final label in ['手順A', '手順B', '手順C']) {
      expect(tocEntry(label).style?.color, BlogReadingTheme.ink, reason: label);
    }

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -2200),
    );
    await tester.pumpAndSettle();

    // 本文の見出しのうち、画面上部の判定線（上端から160px）を最後に
    // 通過したものが、目次で現在位置として強調される。
    String? expectedActive;
    for (final label in ['手順A', '手順B', '手順C']) {
      if (tester.getTopLeft(find.text(label).last).dy <= 160) {
        expectedActive = label;
      }
    }
    expect(expectedActive, isNotNull);
    for (final label in ['手順A', '手順B', '手順C']) {
      final isActive = label == expectedActive;
      expect(
        tocEntry(label).style?.color,
        isActive ? BlogReadingTheme.accent : BlogReadingTheme.ink,
        reason: label,
      );
      expect(
        tocEntry(label).style?.fontWeight,
        isActive ? FontWeight.w700 : FontWeight.w400,
        reason: label,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the excerpt lede on compact widths', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      buildApp(
        loader: (_) async => {
          'id': 'post-lede',
          'title': 'リード文の表示テスト',
          'posted_at': '2026-11-27T00:00:00Z',
          'status': 'posted',
          'excerpt': 'この記事の要約リード文です。',
          'content': '本文はここから始まります。',
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('この記事の要約リード文です。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a fixed side table of contents on wide screens',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      buildApp(
        loader: (_) async => {
          'id': 'post-wide',
          'title': 'ワイド画面の目次テスト',
          'posted_at': '2026-11-27T00:00:00Z',
          'status': 'posted',
          'content': '導入です。\n\n## 手順A\n${'本文' * 200}\n\n'
              '## 手順B\n${'本文' * 200}\n\n## 手順C\n最後の本文です。',
        },
      ),
    );
    await tester.pumpAndSettle();

    // ワイド幅では目次は右レールの固定サイド表示になり、
    // 記事冒頭のインライン目次は出ない。
    expect(find.byKey(const Key('blog_toc_side')), findsOneWidget);
    expect(find.byKey(const Key('blog_toc')), findsNothing);
    expect(find.text('目次'), findsOneWidget);

    final sideEntry = find.descendant(
      of: find.byKey(const Key('blog_toc_side')),
      matching: find.text('手順C'),
    );
    expect(sideEntry, findsOneWidget);
    await tester.tap(sideEntry);
    await tester.pumpAndSettle();
    expect(find.text('最後の本文です。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('shows an author card at the end of the article', (tester) async {
    await tester.pumpWidget(
      buildApp(
        loader: (_) async => {
          'id': 'post-1',
          'title': '収支棚卸し手順',
          'posted_at': '2026-11-27T00:00:00Z',
          'status': 'posted',
          'content': '## 手順\n\nまずは1件だけ試せます。',
        },
      ),
    );
    await tester.pumpAndSettle();

    final card = find.byKey(const Key('blog_author_card'));
    expect(card, findsOneWidget);
    expect(
      find.descendant(
        of: card,
        matching: find.text('家計・習慣・タスク・AI活用の実践記録と開発ログを毎日公開しています。'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(card);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'shows external article notice instead of empty-content text when url exists',
    (tester) async {
      await tester.pumpWidget(
        buildApp(
          loader: (_) async => {
            'id': 'post-external',
            'title': '外部記事クロスポスト',
            'posted_at': '2026-04-12T00:00:00Z',
            'status': 'posted',
            'content': '',
            'url': 'https://dev.to/kanta13jp1/example-post',
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('blog_external_article_notice')),
        findsOneWidget,
      );
      expect(find.text('外部記事を開く'), findsOneWidget);
      expect(find.text('コンテンツがありません'), findsNothing);
    },
  );

  testWidgets(
    'shows empty-content text when both content and external url are empty',
    (tester) async {
      await tester.pumpWidget(
        buildApp(
          loader: (_) async => {
            'id': 'post-no-content',
            'title': '本文未設定記事',
            'posted_at': '2026-04-12T00:00:00Z',
            'status': 'posted',
            'content': '',
            'url': '',
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('コンテンツがありません'), findsOneWidget);
      expect(
        find.byKey(const Key('blog_external_article_notice')),
        findsNothing,
      );
    },
  );

  testWidgets('shrinks very long article titles on wide screens',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      buildApp(
        loader: (_) async => {
          'id': 'post-long-title',
          'title': 'オブジェクトストレージ・S3/R2 ライフサイクル・'
              'イミュータブル Object Lock（WORM）＆転送量コスト監査の'
              '14一次仕様チェックリスト（第159柱）',
          'posted_at': '2026-12-23T00:00:00Z',
          'status': 'posted',
          'content': '本文です。',
        },
      ),
    );
    await tester.pumpAndSettle();
    final title = tester.widget<Text>(
      find.byKey(const Key('blog_article_title')),
    );
    expect(title.style!.fontSize, lessThan(36));
    expect(tester.takeException(), isNull);
  });

  group('heading image', () {
    final originalProvider = BlogCoverImage.imageProviderFor;
    setUp(() {
      // ネットワークを使わず、読み込みが終わらない (失敗もしない) 画像にする。
      BlogCoverImage.imageProviderFor = (_) => const _PendingImage();
    });
    tearDown(() => BlogCoverImage.imageProviderFor = originalProvider);

    Map<String, dynamic> post({String? cover, String? alt}) => {
          'id': 'post-1',
          'title': '見出し画像つきの記事',
          'posted_at': '2026-11-27T00:00:00Z',
          'status': 'posted',
          'content': '## 手順\n\n本文です。',
          if (cover != null) 'cover_image_url': cover,
          if (alt != null) 'cover_image_alt': alt,
        };

    testWidgets('shows the cover below the title with alt semantics at 390px',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          buildApp(
            loader: (_) async => post(
              cover: 'https://example.com/cover.png',
              alt: '作業机の写真',
            ),
          ),
        );
        await tester.pumpAndSettle();

        final cover = find.byKey(const Key('blog_article_cover_image'));
        expect(cover, findsOneWidget);
        expect(find.bySemanticsLabel('作業机の写真'), findsOneWidget);
        final title = find.byKey(const Key('blog_article_title'));
        expect(
          tester.getTopLeft(cover).dy,
          greaterThan(tester.getBottomLeft(title).dy),
        );
        final image = tester.getSize(find.byType(AspectRatio).first);
        expect(image.width, lessThanOrEqualTo(390));
        expect(image.width / image.height, closeTo(16 / 9, 0.01));
        expect(tester.takeException(), isNull);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('uses the title as alt when alt text is empty', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          buildApp(
            loader: (_) async =>
                post(cover: 'https://example.com/cover.png', alt: ''),
          ),
        );
        await tester.pumpAndSettle();
        final cover = find.byKey(const Key('blog_article_cover_image'));
        expect(cover, findsOneWidget);
        // 記事タイトル自体の Semantics で成立しないよう、画像の部分木に限定する。
        final imageSemantics = find.descendant(
          of: cover,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.image == true,
          ),
        );
        expect(imageSemantics, findsOneWidget);
        expect(
          tester.widget<Semantics>(imageSemantics).properties.label,
          '見出し画像つきの記事',
        );
        expect(
          tester.getSemantics(imageSemantics),
          containsSemantics(label: '見出し画像つきの記事', isImage: true),
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('renders nothing extra when the post has no cover',
        (tester) async {
      await tester.pumpWidget(buildApp(loader: (_) async => post()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('blog_article_cover_image')), findsNothing);
      expect(find.byType(BlogCoverImage), findsNothing);
      expect(find.text('見出し画像つきの記事'), findsOneWidget);
    });
  });
}

/// 読み込みが終わらない (失敗もしない) 画像。ネットワークを使わずに
/// 見出し画像の配置と代替テキストだけを検証する。
class _PendingImage extends ImageProvider<_PendingImage> {
  const _PendingImage();

  @override
  Future<_PendingImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _PendingImage key,
    ImageDecoderCallback decode,
  ) =>
      OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
}
