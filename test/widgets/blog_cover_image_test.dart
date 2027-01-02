import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/blog_page.dart';
import 'package:my_web_app/widgets/blog_cover_image.dart';

/// 1x1 の透明 PNG。ネットワークを使わずに見出し画像を描画する。
final Uint8List _transparentPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  final originalProvider = BlogCoverImage.imageProviderFor;
  setUp(() {
    BlogCoverImage.imageProviderFor = (_) => MemoryImage(_transparentPng);
  });
  tearDown(() => BlogCoverImage.imageProviderFor = originalProvider);

  group('blogCoverImageUrl / blogCoverImageAlt', () {
    test('https URL only; blank or other schemes mean no image', () {
      expect(
        blogCoverImageUrl({'cover_image_url': ' https://x.test/a.png '}),
        'https://x.test/a.png',
      );
      expect(blogCoverImageUrl({}), isNull);
      expect(blogCoverImageUrl({'cover_image_url': null}), isNull);
      expect(blogCoverImageUrl({'cover_image_url': '  '}), isNull);
      expect(blogCoverImageUrl({'cover_image_url': 'http://x.test/a'}), isNull);
    });

    test('alt falls back to the title', () {
      expect(
        blogCoverImageAlt({'title': '記事', 'cover_image_alt': ' 海の写真 '}),
        '海の写真',
      );
      expect(blogCoverImageAlt({'title': '記事', 'cover_image_alt': ''}), '記事');
      expect(blogCoverImageAlt({'title': '記事'}), '記事');
    });
  });

  testWidgets('BlogCoverImage exposes alt as image semantics at 16:9',
      (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: BlogCoverImage(
                url: 'https://x.test/a.png',
                semanticLabel: '夕焼けの海',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.bySemanticsLabel('夕焼けの海'), findsOneWidget);
      expect(tester.getSize(find.byType(AspectRatio)), const Size(320, 180));
    } finally {
      handle.dispose();
    }
  });

  testWidgets('BlogCoverImage collapses with its padding when loading fails',
      (tester) async {
    BlogCoverImage.imageProviderFor =
        (_) => MemoryImage(Uint8List.fromList(const [0, 1, 2, 3]));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BlogCoverImage(
                key: Key('cover'),
                url: 'https://x.test/broken.png',
                semanticLabel: '壊れた画像',
                padding: EdgeInsets.only(top: 20),
              ),
            ],
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(tester.getSize(find.byKey(const Key('cover'))), Size.zero);
    expect(find.byType(AspectRatio), findsNothing);
  });

  group('BlogHeadingImageField', () {
    Future<void> pumpField(
      WidgetTester tester, {
      required String? url,
      required TextEditingController alt,
      VoidCallback? onPick,
      VoidCallback? onRemove,
      bool dark = false,
      bool uploading = false,
      bool enabled = true,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: BlogHeadingImageField(
                url: url,
                altController: alt,
                uploading: uploading,
                enabled: enabled,
                onPick: onPick ?? () {},
                onRemove: onRemove ?? () {},
                dark: dark,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('without an image shows only 画像を追加', (tester) async {
      final alt = TextEditingController();
      addTearDown(alt.dispose);
      var picked = 0;
      await pumpField(tester, url: null, alt: alt, onPick: () => picked++);

      expect(find.text('見出し画像'), findsOneWidget);
      expect(find.text('画像を追加'), findsOneWidget);
      expect(find.text('変更'), findsNothing);
      expect(find.text('削除'), findsNothing);
      expect(find.byKey(const Key('blog_heading_image_alt')), findsNothing);
      await tester.tap(find.text('画像を追加'));
      expect(picked, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with an image shows 変更 / 削除 / 代替テキスト at 390px',
        (tester) async {
      final alt = TextEditingController(text: '海');
      addTearDown(alt.dispose);
      var removed = 0;
      await pumpField(
        tester,
        url: 'https://x.test/a.png',
        alt: alt,
        onRemove: () => removed++,
        dark: true,
      );
      await tester.pump();

      expect(find.text('変更'), findsOneWidget);
      expect(find.text('削除'), findsOneWidget);
      expect(find.text('代替テキスト'), findsOneWidget);
      await tester.tap(find.text('削除'));
      expect(removed, 1);
      // 390px 幅でもボタンやプレビューがはみ出さない。
      expect(tester.takeException(), isNull);
    });

    testWidgets('change / delete are disabled while saving or uploading',
        (tester) async {
      final alt = TextEditingController(text: '海');
      addTearDown(alt.dispose);
      for (final state in [
        (uploading: false, enabled: false),
        (uploading: true, enabled: true),
      ]) {
        var calls = 0;
        await pumpField(
          tester,
          url: 'https://x.test/a.png',
          alt: alt,
          onPick: () => calls++,
          onRemove: () => calls++,
          uploading: state.uploading,
          enabled: state.enabled,
        );
        await tester.pump();
        for (final key in const [
          Key('blog_heading_image_pick'),
          Key('blog_heading_image_remove'),
        ]) {
          final finder = find.byKey(key);
          if (finder.evaluate().isEmpty) continue;
          expect(
            tester.widget<ButtonStyleButton>(finder).onPressed,
            isNull,
            reason: '$state $key',
          );
          await tester.tap(finder, warnIfMissed: false);
        }
        expect(calls, 0, reason: '$state');
        // 代替テキストも同じ条件で編集できない。
        final altField = find.byKey(const Key('blog_heading_image_alt'));
        expect(
          tester.widget<TextField>(altField).enabled,
          isFalse,
          reason: '$state',
        );
        await tester.tap(altField, warnIfMissed: false);
        await tester.pump();
        expect(tester.testTextInput.isVisible, isFalse);
        expect(alt.text, '海', reason: '$state');
      }
    });

    testWidgets('alt is editable when not saving or uploading', (tester) async {
      final alt = TextEditingController(text: '海');
      addTearDown(alt.dispose);
      await pumpField(tester, url: 'https://x.test/a.png', alt: alt);
      await tester.pump();
      final altField = find.byKey(const Key('blog_heading_image_alt'));
      expect(tester.widget<TextField>(altField).enabled, isTrue);
      await tester.enterText(altField, '夕焼けの海');
      expect(alt.text, '夕焼けの海');
    });

    testWidgets('alt counter counts code points like the server',
        (tester) async {
      final alt = TextEditingController(text: '😀' * 300);
      addTearDown(alt.dispose);
      await pumpField(tester, url: 'https://x.test/a.png', alt: alt);
      await tester.pump();
      final counter = find.byKey(const Key('blog_heading_image_alt_counter'));
      expect(tester.widget<Text>(counter).data, '300/300');

      // ZWJ 結合絵文字は見た目 1 文字でも 5 文字として数える (DB と同じ)。
      alt.text = '👨‍👩‍👧' * 61;
      await tester.pump();
      expect(tester.widget<Text>(counter).data, startsWith('305/300'));
    });
  });

  group('alt length', () {
    test('counts trimmed code points, not UTF-16 units', () {
      expect(blogCoverAltLength(' 海 '), 1);
      expect('😀'.length, 2);
      expect(blogCoverAltLength('😀' * 300), 300);
      expect(
        blogCoverAltLength('😀' * 301),
        greaterThan(blogCoverAltMaxLength),
      );
      expect(blogCoverAltLength('👨‍👩‍👧'), 5);
    });
  });

  group('BlogCoverDraft', () {
    const a = 'https://x.test/a.png';
    const b = 'https://x.test/b.png';

    test('unchanged cover sends nothing (even if alt only differs by spaces)',
        () {
      final draft = BlogCoverDraft()..load(a, '海');
      expect(draft.pendingChange(' 海 '), isNull);
      final empty = BlogCoverDraft()..load(null, '');
      expect(empty.pendingChange(''), isNull);
    });

    test('replaced image or edited alt sends the new values', () {
      final draft = BlogCoverDraft()..load(a, '海');
      draft.url = b;
      final change = draft.pendingChange('山')!;
      expect((change.url, change.alt), (b, '山'));
      final altOnly = BlogCoverDraft()..load(a, '海');
      expect(altOnly.pendingChange('夕焼けの海')!.url, a);
    });

    test('deleted image is a change with a null url', () {
      final draft = BlogCoverDraft()..load(a, '海');
      draft.url = null;
      final change = draft.pendingChange('')!;
      expect(change.url, isNull);
      expect(change.alt, '');
    });

    test('markSaved resets the baseline', () {
      final draft = BlogCoverDraft()..load(a, '海');
      draft.url = b;
      draft.markSaved(draft.pendingChange('山')!);
      expect(draft.pendingChange('山'), isNull);

      draft.url = null;
      draft.markSaved(draft.pendingChange('')!);
      expect(draft.pendingChange(''), isNull);

      final fresh = BlogCoverDraft()..load(null, '');
      fresh.url = a;
      fresh.markSaved(fresh.pendingChange('')!);
      expect(fresh.pendingChange(''), isNull);
      expect(fresh.pendingChange('海')!.alt, '海');
    });

    test('edits made while a save is in flight stay pending', () {
      final draft = BlogCoverDraft()..load(a, '海');
      draft.url = null;
      final sent = draft.pendingChange('')!;
      // 保存の完了前に別の画像を選んだ。
      draft.url = b;
      draft.markSaved(sent);
      final next = draft.pendingChange('')!;
      expect(next.url, b);
    });
  });

  group('BlogListItem cover thumbnail', () {
    Map<String, dynamic> post({String? cover}) => {
          'id': 'p1',
          'title': 'とても長いタイトルの記事でサムネイルと並べても折り返して表示される',
          'content': '本文です。',
          'posted_at': '2026-12-01T00:00:00Z',
          'target_platforms': ['app'],
          'tags': ['flutter'],
          if (cover != null) 'cover_image_url': cover,
          if (cover != null) 'cover_image_alt': 'カバー',
        };

    Future<void> pumpItem(
      WidgetTester tester,
      Map<String, dynamic> post, {
      bool featured = false,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: BlogListItem(
                post: post,
                compact: true,
                featured: featured,
                likes: 0,
                views: 0,
                comments: 0,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('shows a fixed-size thumbnail when the post has a cover',
        (tester) async {
      await pumpItem(tester, post(cover: 'https://x.test/c.png'));
      final thumb = find.byKey(const Key('blog_list_cover_image'));
      expect(thumb, findsOneWidget);
      expect(tester.getSize(find.byType(AspectRatio)), const Size(96, 54));
      expect(tester.takeException(), isNull);
    });

    testWidgets('featured card shows the cover full width', (tester) async {
      await pumpItem(
        tester,
        post(cover: 'https://x.test/c.png'),
        featured: true,
      );
      expect(find.byKey(const Key('blog_list_cover_image')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders no thumbnail when the post has no cover',
        (tester) async {
      await pumpItem(tester, post());
      expect(find.byKey(const Key('blog_list_cover_image')), findsNothing);
      expect(find.byType(BlogCoverImage), findsNothing);
      expect(find.byType(Row), findsNothing);
    });
  });
}
