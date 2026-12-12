import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_web_app/pages/blog_analytics_page.dart';
import 'package:my_web_app/pages/public_blog_post_page.dart';
import 'package:my_web_app/services/blog_engagement_service.dart';
import 'package:my_web_app/widgets/blog_engagement_widgets.dart';

class FakeEngagementApi implements BlogEngagementApi {
  FakeEngagementApi({this.userId});

  String? userId;
  bool liked = false;
  int likes = 4;
  final Set<String> bookmarks = {};
  final List<BlogComment> comments = [];
  final List<String> tracked = [];

  @override
  String? get currentUserId => userId;

  @override
  Future<Map<String, BlogPostStats>> fetchPublicStats(List<String> ids) async =>
      const {};

  @override
  Future<BlogLikeState> fetchLikeState(String postId) async =>
      BlogLikeState(liked: liked, likes: likes);

  @override
  Future<BlogLikeState> toggleLike(String postId) async {
    liked = !liked;
    likes += liked ? 1 : -1;
    return BlogLikeState(liked: liked, likes: likes);
  }

  @override
  Future<void> track(
    String postId,
    String event, {
    String? channel,
    String? referrer,
  }) async {
    tracked.add(channel == null ? event : '$event:$channel');
  }

  @override
  Future<Set<String>> fetchBookmarkedIds() async => {...bookmarks};

  @override
  Future<bool> setBookmarked(String postId, bool bookmarked) async {
    bookmarked ? bookmarks.add(postId) : bookmarks.remove(postId);
    return bookmarked;
  }

  @override
  Future<List<BlogComment>> fetchComments(String postId) async =>
      List.of(comments);

  @override
  Future<BlogComment> addComment(String postId, String body) async {
    final c = BlogComment(
      id: 'c${comments.length + 1}',
      postId: postId,
      authorName: 'テスト読者',
      body: body,
      createdAt: DateTime.utc(2026, 11, 29, 1),
      userId: userId,
    );
    comments.insert(0, c);
    return c;
  }

  @override
  Future<void> deleteComment(String commentId) async {
    comments.removeWhere((c) => c.id == commentId);
  }
}

const _postId = '11111111-2222-3333-4444-555555555555';

Widget _app(FakeEngagementApi api) {
  return MaterialApp(
    routes: {
      '/': (_) => const Scaffold(body: Text('トップ体験画面')),
      '/login': (_) => const Scaffold(body: Text('ログイン画面')),
    },
    initialRoute: '/blog/post',
    onGenerateRoute: (settings) => MaterialPageRoute<void>(
      settings: settings,
      // 体験導線は `/?lp_intent=trial...` へ遷移する。
      builder: (_) => (settings.name?.startsWith('/?') ?? false)
          ? const Scaffold(body: Text('トップ体験画面'))
          : PublicBlogPostPage(
              postId: _postId,
              currentUserIdProvider: () => api.userId,
              engagementApi: api,
              relatedLoader: () async => [
                {
                  'id': 'other-1',
                  'title': '関連する別の記事',
                  'tags': ['集中力'],
                },
                {
                  'id': 'other-2',
                  'title': 'タグ違いの記事',
                  'tags': ['家計'],
                },
              ],
              postLoader: (_) async => {
                'id': _postId,
                'title': '通知を3段に分ける',
                'posted_at': '2026-11-28T22:00:00Z',
                'status': 'posted',
                'tags': ['集中力'],
                'content': '本文です。',
              },
            ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ja');
  });

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.platformDispatcher.views.first.physicalSize = const Size(
      1200,
      2400,
    );
    binding.platformDispatcher.views.first.devicePixelRatio = 1.0;
  });

  testWidgets('tracks a view, toggles like and shows related posts', (
    tester,
  ) async {
    final api = FakeEngagementApi();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    expect(api.tracked, contains('view'));
    expect(find.text('4'), findsWidgets);
    expect(find.text('関連する別の記事'), findsOneWidget);

    await tester.tap(find.byKey(const Key('blog_like_button')).first);
    await tester.pumpAndSettle();
    expect(api.liked, isTrue);
    expect(find.text('5'), findsWidgets);
  });

  testWidgets('top and bottom action bars share one like state', (
    tester,
  ) async {
    final api = FakeEngagementApi();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    final likeButtons = find.byKey(const Key('blog_like_button'));
    expect(likeButtons, findsNWidgets(2));
    await tester.tap(likeButtons.first);
    await tester.pumpAndSettle();

    expect(find.byTooltip('いいねを取り消す'), findsNWidgets(2));
    expect(find.text('5 いいね'), findsOneWidget);
  });

  testWidgets('anonymous readers are asked to log in to bookmark or comment', (
    tester,
  ) async {
    final api = FakeEngagementApi();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    expect(find.text('コメントや保存にはログインが必要です'), findsOneWidget);
    expect(find.byKey(const Key('blog_comment_field')), findsNothing);

    await tester.tap(find.byKey(const Key('blog_bookmark_button')).first);
    await tester.pump();
    expect(find.text('保存にはログインが必要です'), findsOneWidget);
    expect(api.bookmarks, isEmpty);
  });

  testWidgets(
    'logged-in readers can bookmark, comment and delete own comment',
    (tester) async {
      final api = FakeEngagementApi(userId: 'user-1');
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('blog_bookmark_button')).first);
      await tester.pumpAndSettle();
      expect(api.bookmarks, {_postId});

      await tester.enterText(
        find.byKey(const Key('blog_comment_field')),
        '参考になりました',
      );
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('blog_comment_submit')));
      await tester.tap(find.byKey(const Key('blog_comment_submit')));
      await tester.pumpAndSettle();
      expect(find.text('参考になりました'), findsOneWidget);
      expect(find.text('コメント 1'), findsOneWidget);

      await tester.tap(find.byTooltip('コメントを削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();
      expect(api.comments, isEmpty);
      expect(find.text('コメント 0'), findsOneWidget);
    },
  );

  testWidgets('copy-link share records the channel and CTA click is tracked', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final api = FakeEngagementApi();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('blog_share_button')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('リンクをコピー'));
    await tester.pumpAndSettle();
    expect(api.tracked, contains('share:copy'));
    expect(find.text('リンクをコピーしました'), findsOneWidget);

    await tester.ensureVisible(find.text('無料で1件AI体験を試す').first);
    await tester.tap(find.text('無料で1件AI体験を試す').first);
    await tester.pumpAndSettle();
    expect(api.tracked, contains('cta_click'));
    expect(find.text('トップ体験画面'), findsOneWidget);
  });

  testWidgets(
    'clipboard denial exposes the article link without counting a share',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          expect(call.arguments, {'text': blogPostPublicUrl(_postId)});
          throw PlatformException(code: 'clipboard-denied');
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final api = FakeEngagementApi();
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('blog_share_button')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('リンクをコピー'));
      await tester.pumpAndSettle();

      expect(api.tracked, isNot(contains('share:copy')));
      expect(find.text('リンクをコピーしました'), findsNothing);
      expect(find.text('リンクを選択してコピー'), findsOneWidget);
      expect(
        find.widgetWithText(SelectableText, blogPostPublicUrl(_postId)),
        findsOneWidget,
      );
      await tester.tap(find.text('閉じる'));
      await tester.pumpAndSettle();
      expect(find.text('リンクを選択してコピー'), findsNothing);
    },
  );

  testWidgets('top bar trial button is tracked as a CTA click', (tester) async {
    final api = FakeEngagementApi();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    expect(api.tracked, isNot(contains('cta_click')));

    await tester.tap(find.byKey(const Key('blog_top_trial_button')));
    await tester.pumpAndSettle();
    expect(api.tracked, contains('cta_click'));
    expect(find.text('トップ体験画面'), findsOneWidget);
  });

  testWidgets('trial CTA sits right after the article, above the bottom bar',
      (tester) async {
    final api = FakeEngagementApi();
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();

    final ctaTop = tester.getTopLeft(find.text('無料で1件AI体験を試す').first).dy;
    final barTop =
        tester.getTopLeft(find.byKey(const Key('blog_action_bar_bottom'))).dy;
    expect(ctaTop, lessThan(barTop));
  });

  test('share intents encode title and url for each channel', () {
    final uri = blogShareIntentUri(
      'x',
      url: blogPostPublicUrl(_postId),
      title: '通知 & 集中',
    )!;
    expect(uri.host, 'x.com');
    expect(uri.queryParameters['text'], '通知 & 集中');
    final sharedArticle = Uri.parse(uri.queryParameters['url']!);
    expect(sharedArticle.path, '/blog/post');
    expect(sharedArticle.queryParameters, {'id': _postId, 'card': '1'});

    final facebook = blogShareIntentUri(
      'facebook',
      url: blogPostPublicUrl(_postId),
      title: '通知 & 集中',
    )!;
    expect(facebook.queryParameters['u'], blogPostPublicUrl(_postId));
    expect(blogShareIntentUri('copy', url: 'u', title: 't'), isNull);
  });

  test('related posts prefer shared tags and skip the current post', () {
    final picked = pickRelatedBlogPosts(
      {
        'id': 'a',
        'tags': ['家計'],
      },
      [
        {
          'id': 'a',
          'tags': ['家計'],
        },
        {
          'id': 'b',
          'tags': ['習慣'],
        },
        {
          'id': 'c',
          'tags': ['家計'],
        },
      ],
      limit: 2,
    );
    expect(picked.map((p) => p['id']), ['c', 'b']);
  });

  group('BlogAnalyticsPage', () {
    testWidgets('shows KPIs, daily bars and per-post rows for admins', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: BlogAnalyticsPage(
            isAdminLoader: () async => true,
            postsLoader: (days) async => [
              BlogAnalyticsPostRow(
                postId: _postId,
                title: '通知を3段に分ける',
                postedAt: DateTime.utc(2026, 11, 28, 22),
                views: 40,
                likes: 5,
                comments: 2,
                bookmarks: 3,
                shares: 4,
                ctaClicks: 2,
                topReferrer: 'x.com',
              ),
            ],
            dailyLoader: (days) async => [
              for (var i = 0; i < days; i++)
                BlogAnalyticsDay(
                  day: DateTime(2026, 11, 16).add(Duration(days: i)),
                  views: i < 7 ? 2 : 6,
                  likes: 0,
                  comments: 0,
                  bookmarks: 0,
                  shares: 0,
                  ctaClicks: i < 7 ? 0 : 1,
                ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ブログ解析'), findsOneWidget);
      expect(find.text('42'), findsOneWidget); // 直近7日の閲覧 6×7
      expect(find.text('+200% 前期間比'), findsOneWidget); // 14 → 42
      expect(find.text('通知を3段に分ける'), findsOneWidget);
      expect(find.text('x.com'), findsOneWidget);
      expect(find.text('5.0%'), findsOneWidget); // 2/40
    });

    testWidgets('non-admins see an access message only', (tester) async {
      var loaded = false;
      await tester.pumpWidget(
        MaterialApp(
          home: BlogAnalyticsPage(
            isAdminLoader: () async => false,
            postsLoader: (_) async {
              loaded = true;
              return const [];
            },
            dailyLoader: (_) async => const [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ブログ解析は管理者のみ利用できます'), findsOneWidget);
      expect(loaded, isFalse);
    });
  });
}
