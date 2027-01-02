import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart';

import '../services/blog_engagement_service.dart';
import '../utils/blog_content_utils.dart';
import '../widgets/blog_cover_image.dart';
import '../widgets/blog_reading_theme.dart';

class BlogPage extends StatefulWidget {
  static const String blogPostsSelectColumns =
      'id, title, content, excerpt:content_preview, url, '
      'posted_at, published_at:posted_at, created_at, '
      'target_platforms, tags, notes, cover_image_url, cover_image_alt';

  final SupabaseClient? supabaseClient;
  final BlogEngagementService? engagementService;

  const BlogPage({super.key, this.supabaseClient, this.engagementService});

  @override
  State<BlogPage> createState() => _BlogPageState();
}

class _BlogPageState extends State<BlogPage> {
  SupabaseClient get _supabase =>
      widget.supabaseClient ?? Supabase.instance.client;
  List<Map<String, dynamic>> _posts = [];
  Map<String, Map<String, dynamic>> _engagement = {};
  bool _loading = true;
  String? _error;
  String _platformFilter = 'all';

  /// 'latest' 新着 / 'popular' 人気 / 'saved' 保存した記事
  String _view = 'latest';
  Map<String, BlogPostStats> _stats = const {};
  Set<String> _bookmarked = const {};
  bool _isAdmin = false;

  late final BlogEngagementService _engagementService =
      widget.engagementService ??
          BlogEngagementService(client: widget.supabaseClient);

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// いいね・コメント・閲覧数や保存状態は補助情報なので、失敗しても一覧は出す。
  Future<void> _loadEngagement(List<Map<String, dynamic>> posts) async {
    final ids = [
      for (final p in posts)
        if (p['id'] != null) p['id'].toString(),
    ];
    _engagementService.trackImpressions(ids).catchError((_) {});
    try {
      final stats = await _engagementService.fetchPublicStats(ids);
      if (mounted) setState(() => _stats = stats);
    } catch (_) {}
    try {
      final saved = await _engagementService.fetchBookmarkedIds();
      if (mounted) setState(() => _bookmarked = saved);
    } catch (_) {}
    try {
      final admin = await _engagementService.fetchIsAdmin();
      if (mounted) setState(() => _isAdmin = admin);
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _supabase
            .from('blog_posts')
            .select(BlogPage.blogPostsSelectColumns)
            .eq('status', 'posted')
            .order('posted_at', ascending: false)
            .limit(100),
        _supabase
            .from('blog_engagement')
            .select(
              'platform, article_id, title, likes_count, views_count, comments_count, url',
            )
            .order('likes_count', ascending: false)
            .limit(200),
      ]);
      if (mounted) {
        final posts = List<Map<String, dynamic>>.from(results[0] as List);
        final engagement = Map<String, Map<String, dynamic>>.fromEntries(
          (results[1] as List).map((e) {
            final m = e as Map<String, dynamic>;
            final key = '${m['platform']}_${m['article_id']}';
            return MapEntry(key, m);
          }),
        );
        setState(() {
          _posts = posts;
          _engagement = engagement;
          _loading = false;
        });
        _loadEngagement(posts);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> get _filtered {
    var list = _platformFilter == 'all'
        ? List<Map<String, dynamic>>.of(_posts)
        : _posts.where((p) {
            final raw = p['target_platforms'];
            final platforms = (raw is List)
                ? raw.map((x) => x.toString().toLowerCase()).toList()
                : <String>[];
            return platforms.contains(_platformFilter);
          }).toList();
    if (_view == 'saved') {
      list =
          list.where((p) => _bookmarked.contains(p['id']?.toString())).toList();
    } else if (_view == 'popular') {
      final scores = {for (final p in list) p: _popularity(p)};
      list.sort((a, b) => scores[b]!.compareTo(scores[a]!));
    }
    return list;
  }

  BlogPostStats _combinedStats(Map<String, dynamic> post) {
    final own = _stats[post['id']?.toString()] ?? BlogPostStats.empty;
    return BlogPostStats(
      likes: own.likes + _postMetric(post, 'likes_count'),
      comments: own.comments + _postMetric(post, 'comments_count'),
      views: own.views + _postMetric(post, 'views_count'),
    );
  }

  int _popularity(Map<String, dynamic> post) => _combinedStats(post).popularity;

  List<String> get _allPlatforms {
    final set = <String>{};
    for (final p in _posts) {
      final raw = p['target_platforms'];
      if (raw is List) {
        for (final x in raw) {
          set.add(x.toString().toLowerCase());
        }
      }
    }
    return set.toList()..sort();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 600;
    final gutter = BlogReadingTheme.gutter(width);
    return Scaffold(
      backgroundColor: BlogReadingTheme.background,
      appBar: BlogTopBar(
        actions: [
          if (_isAdmin)
            IconButton(
              key: const Key('blog_analytics_button'),
              icon: const Icon(Icons.insights_outlined, size: 20),
              color: BlogReadingTheme.sub,
              tooltip: 'ブログ解析',
              onPressed: () => Navigator.pushNamed(context, '/blog/analytics'),
            ),
          if (!compact)
            TextButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/blog/compose'),
              style: TextButton.styleFrom(
                foregroundColor: BlogReadingTheme.sub,
                minimumSize: const Size(48, 44),
              ),
              icon: const Icon(Icons.edit_note, size: 18),
              label: const Text('記事を書く'),
            ),
          IconButton(
            icon: const Icon(Icons.refresh, size: 20),
            color: BlogReadingTheme.sub,
            onPressed: _load,
            tooltip: '更新',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        color: BlogReadingTheme.accent,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            _centeredSliver(gutter, _buildHeader(compact)),
            // 絞り込みバーはスクロールしても上部に固定し、読みながら
            // 切り替えられるようにする（Zenn / note のスティッキーバー）。
            SliverPersistentHeader(
              pinned: true,
              delegate: _BlogFilterHeaderDelegate(
                gutter: gutter,
                child: _buildFilterBar(),
              ),
            ),
            ..._buildBodySlivers(gutter, compact),
            const SliverToBoxAdapter(child: SizedBox(height: 64)),
          ],
        ),
      ),
    );
  }

  Widget _centered(double gutter, Widget child) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: BlogReadingTheme.listMaxWidth + gutter * 2,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: child,
        ),
      ),
    );
  }

  Widget _centeredSliver(double gutter, Widget child) {
    return SliverToBoxAdapter(child: _centered(gutter, child));
  }

  Widget _buildHeader(bool compact) {
    return Padding(
      padding: EdgeInsets.only(top: compact ? 32 : 56, bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              '自分株式会社 公式ブログ',
              style: TextStyle(
                fontSize: compact ? 28 : 40,
                fontWeight: FontWeight.w800,
                color: BlogReadingTheme.ink,
                height: 1.25,
                letterSpacing: -0.4,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            '家計・習慣・タスク・AI活用の実践記録と開発ログを毎日公開しています。'
            '気になった記事から、無料で1件AI体験を試せます。',
            style: TextStyle(
              color: BlogReadingTheme.sub,
              fontSize: 16,
              height: 1.8,
            ),
          ),
          const SizedBox(height: 16),
          const BlogListHeaderCta(),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    const views = {'latest': '新着', 'popular': '人気', 'saved': '保存した記事'};
    final platforms = ['all', ..._allPlatforms];
    String platformLabel(String p) =>
        p == 'all' ? 'すべて' : formatBlogPlatformLabel(p);
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: BlogReadingTheme.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: views.entries.map((e) {
                  final selected = _view == e.key;
                  return Padding(
                    padding: const EdgeInsets.only(right: 20),
                    child: Semantics(
                      selected: selected,
                      button: true,
                      child: InkWell(
                        key: Key('blog_view_${e.key}'),
                        onTap: () => setState(() => _view = e.key),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 44),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: selected
                                    ? BlogReadingTheme.ink
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Text(
                            e.value,
                            style: TextStyle(
                              fontSize: 14,
                              color: selected
                                  ? BlogReadingTheme.ink
                                  : BlogReadingTheme.mute,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          PopupMenuButton<String>(
            key: const Key('blog_platform_filter'),
            tooltip: '媒体で絞り込む',
            initialValue: _platformFilter,
            position: PopupMenuPosition.under,
            onSelected: (p) => setState(() => _platformFilter = p),
            itemBuilder: (_) => [
              for (final p in platforms)
                PopupMenuItem(value: p, child: Text(platformLabel(p))),
            ],
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 48),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _loading || _error != null
                        ? platformLabel(_platformFilter)
                        : '${platformLabel(_platformFilter)} · ${_filtered.length}件',
                    style: const TextStyle(
                      fontSize: 13,
                      color: BlogReadingTheme.sub,
                    ),
                  ),
                  const Icon(
                    Icons.arrow_drop_down,
                    color: BlogReadingTheme.sub,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildBodySlivers(double gutter, bool compact) {
    if (_loading) {
      return [_centeredSliver(gutter, const BlogListSkeleton())];
    }
    if (_error != null) {
      return [
        _centeredSliver(
          gutter,
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Column(
              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 40),
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
                const SizedBox(height: 12),
                ElevatedButton(onPressed: _load, child: const Text('再試行')),
              ],
            ),
          ),
        ),
      ];
    }
    final posts = _filtered;
    if (posts.isEmpty) {
      final emptyText = _view == 'saved'
          ? (_engagementService.currentUserId == null
              ? 'ログインすると、保存した記事をここで読み返せます'
              : '保存した記事はまだありません。記事の「保存」から追加できます')
          : '記事がまだありません';
      return [
        _centeredSliver(
          gutter,
          Padding(
            padding: const EdgeInsets.only(top: 64),
            child: Center(
              child: Text(
                emptyText,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: BlogReadingTheme.mute,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ),
      ];
    }
    return [
      SliverList.builder(
        itemCount: posts.length,
        itemBuilder: (ctx, i) => _centered(
          gutter,
          Builder(
            builder: (_) {
              final stats = _combinedStats(posts[i]);
              return BlogListItem(
                post: posts[i],
                compact: compact,
                // 新着・絞り込みなしの先頭だけ最新記事としてカード化し、
                // 一覧に視覚的な階層を作る（Featured Hero + リスト型）。
                featured:
                    i == 0 && _view == 'latest' && _platformFilter == 'all',
                likes: stats.likes,
                views: stats.views,
                comments: stats.comments,
              );
            },
          ),
        ),
      ),
      // 一覧を最後まで見た読者は記事選びに迷っていることが多いため、
      // 一覧の末尾にも無料体験の導線を置く（ヘッダーのボタンと同じ遷移先）。
      _centeredSliver(
        gutter,
        const Padding(
          padding: EdgeInsets.only(top: 24, bottom: 40),
          child: BlogListFooterCta(),
        ),
      ),
    ];
  }

  int _postMetric(Map<String, dynamic> post, String field) {
    final url = post['url']?.toString() ?? '';
    final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    final slug = segments.isEmpty ? '' : segments.last;
    for (final entry in _engagement.values) {
      final engagementUrl = entry['url']?.toString() ?? '';
      if (url.isNotEmpty && engagementUrl == url) {
        return _asInt(entry[field]);
      }
      if (slug.isNotEmpty && engagementUrl.contains(slug)) {
        return _asInt(entry[field]);
      }
    }
    return 0;
  }
}

int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

/// 一覧の1記事。見出し画像がある記事だけサムネイルを出す
/// （先頭の最新記事カードは上部に全幅、通常行は右側に固定サイズ）。
class BlogListItem extends StatelessWidget {
  final Map<String, dynamic> post;
  final bool compact;

  /// 新着一覧の先頭記事。カード化して大きく見せ、一覧の入口にする。
  final bool featured;
  final int likes;
  final int views;
  final int comments;
  const BlogListItem({
    super.key,
    required this.post,
    required this.compact,
    this.featured = false,
    required this.likes,
    required this.views,
    required this.comments,
  });

  static const _metaStyle = TextStyle(
    color: BlogReadingTheme.mute,
    fontSize: 12.5,
  );

  @override
  Widget build(BuildContext context) {
    final title = post['title']?.toString() ?? '無題';
    final url = post['url']?.toString() ?? '';
    final postedAt = parseBlogDateJst(
      post['posted_at'] ?? post['published_at'] ?? post['created_at'],
    );
    final dateLabel = postedAt == null
        ? ''
        : DateFormat(compact ? 'M月d日' : 'yyyy年M月d日').format(postedAt);
    final rawPlatforms = post['target_platforms'];
    final platforms = (rawPlatforms is List)
        ? rawPlatforms.map((p) => p.toString().toLowerCase()).toList()
        : <String>[];
    final platformLabel = platforms.map(formatBlogPlatformLabel).join(' / ');
    final rawTags = post['tags'];
    final tags = (rawTags is List)
        ? rawTags.map((t) => t.toString()).toList()
        : <String>[];
    final excerpt = extractBlogExcerpt(post);
    final postId = post['id']?.toString() ?? '';
    final minutes = estimateBlogReadingMinutes(post['content']?.toString());
    final double titleFontSize =
        featured ? (compact ? 22 : 27) : (compact ? 18 : 21);
    final metaParts = <String>[
      if (dateLabel.isNotEmpty) dateLabel,
      compact ? '$minutes分' : '$minutes分で読める',
    ];
    final metrics = <String>[
      if (likes > 0) 'いいね ${_formatCount(likes)}',
      if (views > 0) '閲覧 ${_formatCount(views)}',
      if (comments > 0) 'コメント $comments',
    ];

    return InkWell(
      key: featured ? const Key('blog_featured_item') : null,
      onTap: postId.isEmpty
          ? null
          : () => Navigator.pushNamed(
                context,
                '/blog/post',
                arguments: {'id': postId},
              ),
      borderRadius: featured ? BorderRadius.circular(14) : null,
      child: Container(
        width: double.infinity,
        margin: featured ? const EdgeInsets.only(top: 20) : null,
        padding: featured
            ? EdgeInsets.all(compact ? 20 : 24)
            : const EdgeInsets.symmetric(vertical: 28),
        decoration: featured
            ? BoxDecoration(
                color: BlogReadingTheme.soft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: BlogReadingTheme.line),
              )
            : const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: BlogReadingTheme.line),
                ),
              ),
        child: _withCover(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (featured) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: BlogReadingTheme.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    '最新の記事',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text.rich(
                TextSpan(
                  children: [
                    if (platformLabel.isNotEmpty)
                      TextSpan(
                        text: '$platformLabel  ·  ',
                        style: const TextStyle(
                          color: BlogReadingTheme.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    TextSpan(text: metaParts.join('  ·  ')),
                  ],
                ),
                style: _metaStyle.copyWith(letterSpacing: 0.2),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: TextStyle(
                  color: BlogReadingTheme.ink,
                  fontSize: titleFontSize,
                  fontWeight: FontWeight.w800,
                  height: 1.5,
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              if (excerpt.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  excerpt,
                  style: const TextStyle(
                    color: BlogReadingTheme.sub,
                    fontSize: 15,
                    height: 1.85,
                  ),
                  maxLines: featured ? 3 : 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              if (tags.isNotEmpty || metrics.isNotEmpty || url.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ...tags
                        .take(compact ? 2 : 4)
                        .map((t) => Text('#$t', style: _metaStyle)),
                    ...metrics.map((m) => Text(m, style: _metaStyle)),
                    if (url.isNotEmpty)
                      InkWell(
                        onTap: () async {
                          final uri = Uri.tryParse(url);
                          if (uri != null) {
                            await launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            );
                          }
                        },
                        child: Text(
                          '外部で読む ↗',
                          style: _metaStyle.copyWith(
                            color: BlogReadingTheme.sub,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 見出し画像がある記事だけサムネイルを添える。無い記事は [content] をそのまま返し、
  /// 従来と同じレイアウトにする。
  Widget _withCover(Widget content) {
    final coverUrl = blogCoverImageUrl(post);
    if (coverUrl == null) return content;
    final alt = blogCoverImageAlt(post);
    if (featured) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BlogCoverImage(
            key: const Key('blog_list_cover_image'),
            url: coverUrl,
            semanticLabel: alt,
            padding: const EdgeInsets.only(bottom: 16),
          ),
          content,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: content),
        BlogCoverImage(
          key: const Key('blog_list_cover_image'),
          url: coverUrl,
          semanticLabel: alt,
          width: compact ? 96 : 144,
          borderRadius: 8,
          padding: const EdgeInsets.only(left: 16, top: 4),
        ),
      ],
    );
  }

  String _formatCount(int value) {
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(0)}K';
    return '$value';
  }
}

/// ブログ一覧の冒頭（説明文の直下）に置く無料体験の導線。
///
/// 説明文だけでは押せないため、同じ文言のボタンを置いて体験へつなぐ。
/// トップ冒頭ではなく体験セクションへ直行させる（記事末尾の導線と同じ遷移先）。
/// 最初に目に入る導線なので、記事末尾・一覧末尾と同じ確認ポイント
/// （登録不要・無料で1件・約1分）をボタンの直前に置き、押す前の不安を解消する。
class BlogListHeaderCta extends StatelessWidget {
  const BlogListHeaderCta({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const BlogTrialCtaPoints(key: Key('blog_header_trial_cta_points')),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('blog_header_trial_cta'),
          onPressed: () => Navigator.pushNamed(
            context,
            blogTrialRouteFor(BlogTrialPlacement.listHeader),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: BlogReadingTheme.accent,
            foregroundColor: Colors.white,
            minimumSize: const Size(48, 48),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('無料で1件AI体験を試す'),
        ),
      ],
    );
  }
}

/// ブログ一覧の末尾に置く無料体験の導線。
///
/// 遷移先は記事末尾の導線と同じ体験セクション（[blogTrialRouteFor]、UTM 付き）。
class BlogListFooterCta extends StatelessWidget {
  const BlogListFooterCta({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('blog_list_footer_cta'),
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: BlogReadingTheme.soft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BlogReadingTheme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '読むだけで終わらせず、1件だけ試してみませんか？',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: BlogReadingTheme.ink,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '記事で読んだ手順を、そのままアプリで試せます。',
            style: TextStyle(
              fontSize: 13,
              color: BlogReadingTheme.sub,
              height: 1.7,
            ),
          ),
          const SizedBox(height: 10),
          // 記事末尾の導線と同じ確認ポイントで、押す前の不安を解消する。
          const BlogTrialCtaPoints(key: Key('blog_list_footer_cta_points')),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('blog_list_footer_trial_button'),
            onPressed: () => Navigator.pushNamed(
              context,
              blogTrialRouteFor(BlogTrialPlacement.listFooter),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: BlogReadingTheme.accent,
              foregroundColor: Colors.white,
              minimumSize: const Size(48, 48),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('無料で1件AI体験を試す'),
          ),
        ],
      ),
    );
  }
}

/// 一覧の読み込み中に、実アイテムと同じ骨格のプレースホルダを行で見せる
/// スケルトンローディング（note / Medium 型）。
///
/// スピナーだけでは読み込み後に一覧の形が分からず、表示が切り替わった
/// ときのレイアウトの跳ねも大きい。行の骨格（メタ行・タイトル・要約）を
/// 先に出し、明滅で読み込み中であることを伝える。
class BlogListSkeleton extends StatefulWidget {
  const BlogListSkeleton({super.key});

  @override
  State<BlogListSkeleton> createState() => _BlogListSkeletonState();
}

class _BlogListSkeletonState extends State<BlogListSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Opacity(
            opacity: 0.45 + 0.55 * _controller.value,
            child: const Column(
              key: Key('blog_list_skeleton'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _BlogSkeletonRow(),
                _BlogSkeletonRow(),
                _BlogSkeletonRow(),
                _BlogSkeletonRow(),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// スケルトンの1行分。実アイテム（メタ行・タイトル2行・要約2行）の
/// 骨格に合わせ、下端の罫線で区切る。
class _BlogSkeletonRow extends StatelessWidget {
  const _BlogSkeletonRow();

  Widget _bar({required double height, double width = double.infinity}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: BlogReadingTheme.line,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: BlogReadingTheme.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _bar(height: 10, width: 150),
          const SizedBox(height: 14),
          _bar(height: 20),
          const SizedBox(height: 8),
          FractionallySizedBox(
            widthFactor: 0.55,
            alignment: Alignment.centerLeft,
            child: _bar(height: 20),
          ),
          const SizedBox(height: 12),
          _bar(height: 12),
          const SizedBox(height: 6),
          FractionallySizedBox(
            widthFactor: 0.7,
            alignment: Alignment.centerLeft,
            child: _bar(height: 12),
          ),
        ],
      ),
    );
  }
}

/// 絞り込みバーを一覧の上部に固定表示するためのデリゲート。
///
/// バー本体は通常のスライバと同じ中央カラム幅に揃え、背景色で本文と
/// 重なっても読めるようにする。高さはバーの実寸（タブの最小高さ 44 +
/// 下端の罫線）に余白を見て固定する。
class _BlogFilterHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double gutter;
  final Widget child;

  const _BlogFilterHeaderDelegate({required this.gutter, required this.child});

  @override
  double get minExtent => 46;

  @override
  double get maxExtent => 46;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      color: BlogReadingTheme.background,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: BlogReadingTheme.listMaxWidth + gutter * 2,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: child,
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _BlogFilterHeaderDelegate oldDelegate) {
    return oldDelegate.child != child || oldDelegate.gutter != gutter;
  }
}
