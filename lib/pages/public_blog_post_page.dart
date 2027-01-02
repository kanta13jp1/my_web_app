import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/blog_engagement_service.dart';
import '../services/blog_publish_service.dart';
import '../utils/blog_content_utils.dart';
import '../utils/blog_referrer.dart';
import '../widgets/blog_cover_image.dart';
import '../widgets/blog_engagement_widgets.dart';
import '../widgets/blog_reading_theme.dart';
import '../widgets/markdown_preview.dart';

class PublicBlogPostPage extends StatefulWidget {
  final String? postId;
  final Future<Map<String, dynamic>?> Function(String id)? postLoader;
  final String? Function()? currentUserIdProvider;

  /// いいね・保存・コメント・計測の操作先（テストで差し替え可能）。
  final BlogEngagementApi? engagementApi;

  /// 関連記事の候補（公開済みの新しい記事）を返す。
  final Future<List<Map<String, dynamic>>> Function()? relatedLoader;

  const PublicBlogPostPage({
    super.key,
    this.postId,
    this.postLoader,
    this.currentUserIdProvider,
    this.engagementApi,
    this.relatedLoader,
  });

  @override
  State<PublicBlogPostPage> createState() => _PublicBlogPostPageState();
}

class _PublicBlogPostPageState extends State<PublicBlogPostPage> {
  late Future<Map<String, dynamic>?> _future;
  String? _postId;
  late final BlogEngagementApi _api =
      widget.engagementApi ?? BlogEngagementService();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    // アプリ内ナビの arguments を優先しつつ、URL クエリ (/blog/post?id=X) からも
    // id を解決する。クローラー / 直リンク / SNS 共有からの直接アクセスを可能にし、
    // 公開ブログをインデックス可能にする (SEO 監査 H7)。
    final id = widget.postId ??
        (args is Map ? args['id']?.toString() : null) ??
        Uri.base.queryParameters['id'];
    if (id != null && id != _postId) {
      _postId = id;
      _future = (widget.postLoader ?? BlogPublishService.getPostById)(id);
    }
  }

  /// 上部バーの体験ボタンも、本文下の導線と同じく記事の成果として数える。
  void _onTopTrialTap() {
    final postId = _postId;
    if (postId == null || postId.isEmpty) return;
    _future.then((post) {
      if (post == null || post['status'] != 'posted') return;
      unawaitedTrack(_api, postId, 'cta_click');
      // 登録後にこの記事の成果として数えるため、端末に残す。
      BlogAttributionStore.save(postId).catchError((_) {});
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (_postId == null) {
      return const Scaffold(
        backgroundColor: BlogReadingTheme.background,
        appBar: BlogTopBar(
          showBack: true,
          contentMaxWidth: BlogReadingTheme.articleMaxWidth,
        ),
        body: Center(child: Text('記事が見つかりません')),
      );
    }

    return Scaffold(
      backgroundColor: BlogReadingTheme.background,
      appBar: BlogTopBar(
        showBack: true,
        contentMaxWidth: BlogReadingTheme.articleMaxWidth,
        onTrialTap: _onTopTrialTap,
      ),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: BlogReadingTheme.accent),
            );
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.red,
                      size: 40,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '記事の読み込みに失敗しました: ${snap.error}',
                      style: const TextStyle(color: Color(0xFFB91C1C)),
                    ),
                  ],
                ),
              ),
            );
          }
          final post = snap.data;
          if (post == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '記事が見つかりません',
                    style: TextStyle(color: BlogReadingTheme.sub),
                  ),
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: () => Navigator.pushNamedAndRemoveUntil(
                      context,
                      '/blog',
                      (route) => false,
                    ),
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('記事一覧へ'),
                  ),
                ],
              ),
            );
          }
          return _PostBody(
            post: post,
            currentUserIdProvider: widget.currentUserIdProvider,
            api: _api,
            relatedLoader: widget.relatedLoader ?? _loadRecentPosts,
          );
        },
      ),
    );
  }
}

Future<List<Map<String, dynamic>>> _loadRecentPosts() async {
  final rows = await Supabase.instance.client
      .from('blog_posts')
      .select('id, title, tags, posted_at')
      .eq('status', 'posted')
      .order('posted_at', ascending: false)
      .limit(40);
  return [
    for (final row in rows as List) Map<String, dynamic>.from(row as Map),
  ];
}

class _PostBody extends StatefulWidget {
  final Map<String, dynamic> post;
  final String? Function()? currentUserIdProvider;
  final BlogEngagementApi api;
  final Future<List<Map<String, dynamic>>> Function() relatedLoader;

  const _PostBody({
    required this.post,
    required this.api,
    required this.relatedLoader,
    this.currentUserIdProvider,
  });

  @override
  State<_PostBody> createState() => _PostBodyState();
}

class _PostBodyState extends State<_PostBody> {
  /// 目次を表示する H2 の最小数。短い記事では目次を出さない。
  static const int _minTocEntries = 3;

  /// 途中の体験導線を出す最小の区切り数（短い記事では末尾の導線だけにする）。
  static const int _minInlineCtaSections = 3;

  late List<BlogSection> _sections;
  late List<GlobalKey> _sectionKeys;
  final GlobalKey _commentsKey = GlobalKey();

  /// 読書進捗バーの進捗（0.0〜1.0）。スクロール通知で更新し、バーだけを
  /// 再描画するため ValueNotifier で持つ（本文全体は再構築しない）。
  final ValueNotifier<double> _readProgress = ValueNotifier<double>(0);

  /// 目次で「今読んでいる見出し」を指すセクション番号（[_sections] の添字）。
  /// 見出しがまだ判定線に届いていない場合は -1。進捗バーと同じく
  /// ValueNotifier で持ち、目次だけを再描画する。
  final ValueNotifier<int> _activeSection = ValueNotifier<int>(-1);

  /// スクロールスパイの判定線（画面上端からの論理ピクセル）。上部バー
  /// （60px）の下に余白を見た位置を、読み進めた見出しの境界にする。
  static const double _scrollSpyLine = 160;

  /// ワイド画面で目次を右レールの固定サイド表示に切り替える幅。
  /// 本文カラム（680 + 左右ガター 48）とレール（264）が収まる幅にする。
  static const double _sideTocBreakpoint = 1100;

  /// サイド目次レールの幅（Zenn の記事レイアウトと同じ右レール型）。
  static const double _sideTocWidth = 264;
  int _commentCount = 0;
  BlogPostReaction? _reaction;
  List<Map<String, dynamic>> _related = const [];

  String get _postId => widget.post['id']?.toString() ?? '';

  @override
  void initState() {
    super.initState();
    _prepareSections();
    _onPostShown();
  }

  @override
  void didUpdateWidget(covariant _PostBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post != widget.post) {
      _readProgress.value = 0;
      _activeSection.value = -1;
      _prepareSections();
      _onPostShown();
    }
  }

  @override
  void dispose() {
    _reaction?.dispose();
    _readProgress.dispose();
    _activeSection.dispose();
    super.dispose();
  }

  /// スクロール量から読書進捗を更新する。通知は消費せず false を返す
  /// （目次ジャンプ等の既存のスクロール処理に影響させない）。
  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final maxExtent = notification.metrics.maxScrollExtent;
    final progress =
        maxExtent <= 0 ? 0.0 : notification.metrics.pixels / maxExtent;
    _readProgress.value = progress.clamp(0.0, 1.0);
    _updateActiveSection();
    return false;
  }

  /// 各セクションの上端位置から、判定線を最後に通過した見出しを
  /// 「今読んでいる見出し」として目次に伝える（Zenn / note 型の
  /// スクロールスパイ）。見出しのない先頭区間だけが上に来ている間は
  /// -1 のままにし、目次のどれも強調しない。
  void _updateActiveSection() {
    var active = -1;
    for (var i = 0; i < _sections.length; i++) {
      if (_sections[i].heading == null) continue;
      final renderObject = _sectionKeys[i].currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) continue;
      if (renderObject.localToGlobal(Offset.zero).dy <= _scrollSpyLine) {
        active = i;
      } else {
        break;
      }
    }
    if (active != _activeSection.value) {
      _activeSection.value = active;
    }
  }

  void _onPostShown() {
    _reaction?.dispose();
    _reaction = null;
    if (_postId.isEmpty || widget.post['status'] != 'posted') return;
    _reaction = BlogPostReaction(postId: _postId, api: widget.api)..load();
    unawaitedTrack(
      widget.api,
      _postId,
      'view',
      referrer: currentDocumentReferrer(),
    );
    _loadRelated();
  }

  Future<void> _loadRelated() async {
    try {
      final candidates = await widget.relatedLoader();
      if (!mounted) return;
      setState(() => _related = pickRelatedBlogPosts(widget.post, candidates));
    } catch (_) {
      // 関連記事は補助情報のため、取得失敗時は表示しない。
    }
  }

  void _scrollToComments() {
    final target = _commentsKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  void _prepareSections() {
    final content = stripBlogFrontmatter(widget.post['content']?.toString());
    _sections = splitBlogSections(content);
    _sectionKeys = List.generate(_sections.length, (_) => GlobalKey());
  }

  void _jumpTo(int index) {
    final target = _sectionKeys[index].currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 600;
    final gutter = BlogReadingTheme.gutter(width);
    final title = post['title']?.toString() ?? '';
    final content = stripBlogFrontmatter(post['content']?.toString());
    final postedAt = parseBlogDateJst(post['posted_at']);
    final dateLabel =
        postedAt == null ? '' : DateFormat('yyyy年M月d日', 'ja').format(postedAt);
    final minutes = estimateBlogReadingMinutes(content);
    final rawPlatforms = post['target_platforms'];
    final platforms = (rawPlatforms is List)
        ? rawPlatforms.map((p) => p.toString().toLowerCase()).toList()
        : <String>[];
    final rawTags = post['tags'];
    final tags = (rawTags is List)
        ? rawTags.map((t) => t.toString()).toList()
        : <String>[];
    final kicker = [
      if (platforms.isNotEmpty) formatBlogPlatformLabel(platforms.first),
      if (tags.isNotEmpty && !compact) tags.first,
    ].join('  ·  ');
    final rawExcerpt = (post['excerpt'] ?? post['content_preview'])?.toString();
    // 要約が本文の書き出しと同じ場合は、同じ文を2回見せないよう表示しない。
    // 見出し画像の alt が漏れた要約（旧データの `!alt`）も表示しない。
    final excerpt = rawExcerpt == null ||
            blogBodyStartsWith(content, rawExcerpt) ||
            isBlogExcerptImageAltLeak(content, rawExcerpt)
        ? null
        : rawExcerpt;
    final externalUrl = post['url']?.toString();
    final coverUrl = blogCoverImageUrl(post);
    final postId = post['id']?.toString() ?? '';
    final isPublished = postId.isNotEmpty && post['status'] == 'posted';
    // 本文下・ページ末尾どちらの体験導線も、この記事の成果として数える。
    void onTrialTap() {
      if (!isPublished) return;
      unawaitedTrack(widget.api, postId, 'cta_click');
      // 登録後にこの記事の成果として数えるため、端末に残す。
      BlogAttributionStore.save(postId).catchError((_) {});
    }

    final tocEntries = <int>[
      for (var i = 0; i < _sections.length; i++)
        if (_sections[i].heading != null) i,
    ];
    final markdownStyle = BlogReadingTheme.articleMarkdown(
      context,
      compact: compact,
    );

    final showSideToc =
        width >= _sideTocBreakpoint && tocEntries.length >= _minTocEntries;
    final articleScrollView = NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: BlogReadingTheme.articleMaxWidth + gutter * 2,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                gutter,
                compact ? 28 : 48,
                gutter,
                64,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (kicker.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: BlogReadingTheme.line),
                      ),
                      child: Text(
                        kicker,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: BlogReadingTheme.accent,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      key: const Key('blog_article_title'),
                      style: TextStyle(
                        // 長文タイトル（柱記事など）は段階的に縮め、
                        // 冒頭で本文が画面外へ押し出されないようにする
                        // （note / Medium の可変タイトル階層）。
                        fontSize: compact
                            ? (title.length > 40 ? 23 : 26)
                            : (title.length > 60
                                ? 29
                                : title.length > 36
                                    ? 32
                                    : 36),
                        fontWeight: FontWeight.w800,
                        color: BlogReadingTheme.ink,
                        height: 1.35,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  if (excerpt != null && excerpt.trim().isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      stripBlogFrontmatter(excerpt).trim(),
                      style: const TextStyle(
                        fontSize: 17,
                        color: BlogReadingTheme.sub,
                        height: 1.8,
                      ),
                      // 狭幅でもリード文は出す（Medium / Substack 型）。
                      // ただし本文の開始位置が下がりすぎないよう
                      // 3行までに抑える。
                      maxLines: compact ? 3 : null,
                      overflow:
                          compact ? TextOverflow.ellipsis : TextOverflow.clip,
                    ),
                  ],
                  const SizedBox(height: 20),
                  _Byline(
                    dateLabel: dateLabel,
                    minutes: minutes,
                    isDraft: post['status'] == 'draft',
                  ),
                  _EditButton(
                    postId: postId,
                    createdBy: post['created_by']?.toString(),
                    currentUserIdProvider: widget.currentUserIdProvider,
                  ),
                  if (isPublished) ...[
                    const SizedBox(height: 8),
                    BlogActionBar(
                      key: const Key('blog_action_bar_top'),
                      postId: postId,
                      title: title,
                      api: widget.api,
                      reaction: _reaction,
                      commentCount: _commentCount,
                      onCommentsTap: _scrollToComments,
                    ),
                  ],
                  // 見出し画像（タイトル・著者行の下に置く note 型）。
                  // 画像なし・読み込み失敗時は何も描画せず従来の配置のまま。
                  if (coverUrl != null)
                    BlogCoverImage(
                      key: const Key('blog_article_cover_image'),
                      url: coverUrl,
                      semanticLabel: blogCoverImageAlt(post),
                      padding: const EdgeInsets.only(top: 20),
                    ),
                  if (tocEntries.length >= _minTocEntries && !showSideToc)
                    ValueListenableBuilder<int>(
                      valueListenable: _activeSection,
                      builder: (context, activeSection, _) => _TableOfContents(
                        entries: [
                          for (final i in tocEntries)
                            (index: i, label: _sections[i].heading!),
                        ],
                        activeIndex: activeSection,
                        onTap: _jumpTo,
                      ),
                    )
                  else
                    const SizedBox(height: 28),
                  if (content.trim().isNotEmpty)
                    SelectionArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < _sections.length; i++) ...[
                            KeyedSubtree(
                              key: _sectionKeys[i],
                              child: MarkdownPreview(
                                data: _sections[i].markdown,
                                selectable: false,
                                styleOverride: markdownStyle,
                              ),
                            ),
                            // 長い記事は末尾まで読まれにくいため、
                            // 1つ目の区切りの直後にも小さな体験導線を置く。
                            if (i == 0 &&
                                _sections.length >= _minInlineCtaSections)
                              _InlineTrialCta(onTap: onTrialTap),
                          ],
                        ],
                      ),
                    )
                  else if (externalUrl != null && externalUrl.isNotEmpty)
                    Container(
                      key: const Key('blog_external_article_notice'),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: BlogReadingTheme.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'この記事は外部メディアで公開されています。下のボタンまたは「外部記事リンク」から全文をお読みいただけます。',
                            style: TextStyle(
                              color: BlogReadingTheme.ink,
                              fontSize: 14,
                              height: 1.6,
                            ),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final uri = Uri.tryParse(externalUrl);
                              if (uri != null) {
                                await launchUrl(
                                  uri,
                                  mode: LaunchMode.externalApplication,
                                );
                              }
                            },
                            icon: const Icon(Icons.open_in_new, size: 18),
                            label: const Text('外部記事を開く'),
                          ),
                        ],
                      ),
                    )
                  else
                    const Text(
                      'コンテンツがありません',
                      style: TextStyle(
                        color: BlogReadingTheme.sub,
                        height: 1.5,
                      ),
                    ),
                  // 読了直後に体験導線を見せる（スキ・共有バーより前に置く）。
                  const SizedBox(height: 36),
                  _TrialCta(
                    onTap: onTrialTap,
                    placement: BlogTrialPlacement.postEnd,
                  ),
                  if (externalUrl != null && externalUrl.isNotEmpty) ...[
                    const SizedBox(height: 32),
                    const Divider(color: BlogReadingTheme.line),
                    const SizedBox(height: 12),
                    const Text(
                      '外部記事リンク',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: BlogReadingTheme.sub,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () async {
                        final uri = Uri.tryParse(externalUrl);
                        if (uri != null) await launchUrl(uri);
                      },
                      child: Text(
                        externalUrl,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF1D4ED8),
                          decoration: TextDecoration.underline,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                  if (isPublished) ...[
                    const SizedBox(height: 36),
                    BlogActionBar(
                      key: const Key('blog_action_bar_bottom'),
                      postId: postId,
                      title: title,
                      api: widget.api,
                      reaction: _reaction,
                      showLabels: !compact,
                    ),
                  ],
                  if (isPublished) ...[
                    const SizedBox(height: 40),
                    KeyedSubtree(
                      key: _commentsKey,
                      child: BlogCommentsSection(
                        postId: postId,
                        api: widget.api,
                        onCountChanged: (count) {
                          if (mounted) {
                            setState(() => _commentCount = count);
                          }
                        },
                      ),
                    ),
                  ],
                  if (_related.isNotEmpty) ...[
                    const SizedBox(height: 40),
                    BlogRelatedPosts(posts: _related),
                    // コメント・関連記事まで読み進めた読者は本文下の導線から
                    // 離れているため、ページ末尾でもう一度体験導線を見せる。
                    const SizedBox(height: 32),
                    _TrialCta(
                      key: const Key('blog_trial_cta_footer'),
                      onTap: onTrialTap,
                      placement: BlogTrialPlacement.postFooter,
                    ),
                  ],
                  const SizedBox(height: 40),
                  const _AuthorCard(),
                  const SizedBox(height: 24),
                  TextButton.icon(
                    onPressed: () => Navigator.pushNamedAndRemoveUntil(
                      context,
                      '/blog',
                      (route) => false,
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: BlogReadingTheme.sub,
                      minimumSize: const Size(48, 48),
                    ),
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('記事一覧へ'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Stack(
      children: [
        if (showSideToc)
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: articleScrollView),
              SizedBox(
                width: _sideTocWidth,
                child: ValueListenableBuilder<int>(
                  valueListenable: _activeSection,
                  builder: (context, activeSection, _) => _SideTableOfContents(
                    entries: [
                      for (final i in tocEntries)
                        (index: i, label: _sections[i].heading!),
                    ],
                    activeIndex: activeSection,
                    onTap: _jumpTo,
                  ),
                ),
              ),
            ],
          )
        else
          articleScrollView,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<double>(
            valueListenable: _readProgress,
            builder: (context, progress, _) =>
                BlogReadingProgressBar(progress: progress),
          ),
        ),
      ],
    );
  }
}

class _Byline extends StatelessWidget {
  final String dateLabel;
  final int minutes;
  final bool isDraft;

  const _Byline({
    required this.dateLabel,
    required this.minutes,
    required this.isDraft,
  });

  @override
  Widget build(BuildContext context) {
    const metaStyle = TextStyle(
      fontSize: 13,
      color: BlogReadingTheme.mute,
      height: 1.5,
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(
        border: Border.symmetric(
          horizontal: BorderSide(color: BlogReadingTheme.line),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: BlogReadingTheme.ink,
              shape: BoxShape.circle,
            ),
            child: const Text(
              '自',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '自分株式会社',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: BlogReadingTheme.ink,
                    height: 1.5,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (dateLabel.isNotEmpty) Text(dateLabel, style: metaStyle),
                    Text('·  $minutes分で読める', style: metaStyle),
                    if (isDraft)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '下書き',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF92400E),
                            fontWeight: FontWeight.w600,
                            height: 1.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 記事の末尾に置く著者カード（Substack / note 型）。
///
/// 冒頭のバイラインは日付と読了時間の表示が主で、書き手の説明は
/// 一覧のヘッダーにしかなかった。本文と関連記事を読み終えた
/// タイミングで、著者の説明つきでもう一度顔を出す。
class _AuthorCard extends StatelessWidget {
  const _AuthorCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('blog_author_card'),
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: BlogReadingTheme.soft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BlogReadingTheme.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: BlogReadingTheme.ink,
              shape: BoxShape.circle,
            ),
            child: const Text(
              '自',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '自分株式会社',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: BlogReadingTheme.ink,
                    height: 1.5,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  '家計・習慣・タスク・AI活用の実践記録と開発ログを毎日公開しています。',
                  style: TextStyle(
                    fontSize: 13,
                    color: BlogReadingTheme.sub,
                    height: 1.7,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 記事の目次。タップで該当見出しへジャンプし、スクロールに連動して
/// 今読んでいる見出しを強調する（スクロールスパイ）。
class _TableOfContents extends StatelessWidget {
  final List<({int index, String label})> entries;

  /// 今読んでいる見出しのセクション番号。該当なしは -1。
  final int activeIndex;
  final ValueChanged<int> onTap;

  const _TableOfContents({
    required this.entries,
    required this.activeIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('blog_toc'),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 28),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      decoration: BoxDecoration(
        color: BlogReadingTheme.soft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '目次',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: BlogReadingTheme.mute,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          for (final entry in entries)
            InkWell(
              onTap: () => onTap(entry.index),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.only(left: 12),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: entry.index == activeIndex
                          ? BlogReadingTheme.accent
                          : Colors.transparent,
                      width: 3,
                    ),
                  ),
                ),
                child: Text(
                  entry.label,
                  style: TextStyle(
                    fontSize: 14,
                    color: entry.index == activeIndex
                        ? BlogReadingTheme.accent
                        : BlogReadingTheme.ink,
                    fontWeight: entry.index == activeIndex
                        ? FontWeight.w700
                        : FontWeight.w400,
                    height: 1.6,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// ワイド画面で記事の右レールに固定表示する目次（Zenn 型）。
///
/// 本文のスクロール領域の外に置くため、読み進めても目次は動かない。
/// 項目が多い場合はレール内だけがスクロールする。スクロールスパイの
/// 強調ルール（色・太さ）は記事冒頭のインライン目次と共通。
class _SideTableOfContents extends StatelessWidget {
  final List<({int index, String label})> entries;

  /// 今読んでいる見出しのセクション番号。該当なしは -1。
  final int activeIndex;
  final ValueChanged<int> onTap;

  const _SideTableOfContents({
    required this.entries,
    required this.activeIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const Key('blog_toc_side'),
      padding: const EdgeInsets.fromLTRB(16, 48, 24, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '目次',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: BlogReadingTheme.mute,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          for (final entry in entries)
            InkWell(
              onTap: () => onTap(entry.index),
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.only(left: 12),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: entry.index == activeIndex
                          ? BlogReadingTheme.accent
                          : BlogReadingTheme.line,
                      width: 3,
                    ),
                  ),
                ),
                child: Text(
                  entry.label,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: entry.index == activeIndex
                        ? BlogReadingTheme.accent
                        : BlogReadingTheme.ink,
                    fontWeight: entry.index == activeIndex
                        ? FontWeight.w700
                        : FontWeight.w400,
                    height: 1.6,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 記事の途中に置く小さな体験導線。末尾の [_TrialCta] と同じ遷移・計測を使う。
class _InlineTrialCta extends StatelessWidget {
  final VoidCallback? onTap;
  const _InlineTrialCta({this.onTap});

  /// 押す前の確認ポイント（[BlogTrialCtaPoints.points]）を1行にした文言。
  static String get inlinePointsLabel => BlogTrialCtaPoints.points.join('・');

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF7ED),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: BlogReadingTheme.line),
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'この手順、AIで1件だけ試せます（無料）',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: BlogReadingTheme.ink,
                    height: 1.6,
                  ),
                ),
                // 末尾の導線と同じ確認ポイントを、読書を妨げない1行で添える。
                Text(
                  inlinePointsLabel,
                  key: const Key('blog_inline_trial_points'),
                  style: const TextStyle(
                    fontSize: 12,
                    color: BlogReadingTheme.sub,
                    height: 1.5,
                  ),
                ),
              ],
            ),
            TextButton.icon(
              onPressed: () {
                onTap?.call();
                Navigator.pushNamed(
                  context,
                  blogTrialRouteFor(BlogTrialPlacement.postInline),
                );
              },
              style: TextButton.styleFrom(
                foregroundColor: BlogReadingTheme.accent,
                minimumSize: const Size(48, 48),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: const Icon(Icons.auto_awesome, size: 16),
              // 押す前に「無料・1件だけ」が分かるよう、ボタン自体に条件を書く。
              label: const Text(
                '無料で1件試す',
                key: Key('blog_inline_trial_button_label'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrialCta extends StatelessWidget {
  final VoidCallback? onTap;

  /// 計測用の置き場所（[BlogTrialPlacement]）。
  final String placement;
  const _TrialCta({
    super.key,
    this.onTap,
    this.placement = BlogTrialPlacement.postEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFF7ED), Colors.white],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BlogReadingTheme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'まずは無料で1件、AI体験を試してみませんか？',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: BlogReadingTheme.ink,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 6),
          // 「登録不要」は直下の確認ポイントで伝えるため、説明文では
          // 体験で得られること（記事の手順を試して結果を残せる）を伝える。
          const Text(
            '記事で読んだ手順をそのままアプリで試して、結果を保存できます。',
            key: Key('blog_trial_cta_benefit'),
            style: TextStyle(
              fontSize: 14,
              color: BlogReadingTheme.sub,
              height: 1.7,
            ),
          ),
          const SizedBox(height: 10),
          // 押す前の不安（登録・費用・所要時間）をボタンの直前で短く解消する。
          const BlogTrialCtaPoints(key: Key('blog_trial_cta_points')),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () {
              onTap?.call();
              Navigator.pushNamed(context, blogTrialRouteFor(placement));
            },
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
      ),
    );
  }
}

class _EditButton extends StatelessWidget {
  final String postId;
  final String? createdBy;
  final String? Function()? currentUserIdProvider;

  const _EditButton({
    required this.postId,
    this.createdBy,
    this.currentUserIdProvider,
  });

  @override
  Widget build(BuildContext context) {
    final userId = currentUserIdProvider != null
        ? currentUserIdProvider!()
        : Supabase.instance.client.auth.currentUser?.id;
    if (createdBy == null || userId != createdBy) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextButton.icon(
        onPressed: () => Navigator.pushNamed(
          context,
          '/blog/compose',
          arguments: {'id': postId},
        ),
        icon: const Icon(Icons.edit, size: 15),
        label: const Text('編集', style: TextStyle(fontSize: 12)),
      ),
    );
  }
}
