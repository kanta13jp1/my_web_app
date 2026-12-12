import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/blog_engagement_service.dart';
import '../utils/blog_content_utils.dart';
import 'blog_reading_theme.dart';

const _likeColor = Color(0xFFBE123C);

/// 記事の公開 URL（canonical と同じ形）。
String blogPostPublicUrl(String postId) =>
    'https://my-web-app-b67f4.web.app/blog/post?id=$postId';

/// シェア先ごとの投稿用 URL。`copy` / `native` は null。
Uri? blogShareIntentUri(
  String channel, {
  required String url,
  required String title,
}) {
  if (channel == 'x') {
    final article = Uri.parse(url);
    // X can retain the old homepage card for previously shared article URLs.
    final cardUrl = article.replace(
      queryParameters: {...article.queryParametersAll, 'card': '1'},
    );
    return Uri.https('x.com', '/intent/post', {
      'text': title,
      'url': cardUrl.toString(),
    });
  }
  final u = Uri.encodeComponent(url);
  return switch (channel) {
    'bluesky' => Uri.parse(
        'https://bsky.app/intent/compose?text=${Uri.encodeComponent('$title $url')}',
      ),
    'line' => Uri.parse('https://social-plugins.line.me/lineit/share?url=$u'),
    'facebook' => Uri.parse('https://www.facebook.com/sharer/sharer.php?u=$u'),
    _ => null,
  };
}

void _showLoginPrompt(BuildContext context, String action) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('$actionにはログインが必要です'),
        action: SnackBarAction(
          label: 'ログイン',
          onPressed: () => Navigator.pushNamed(context, '/login'),
        ),
      ),
    );
}

/// 1つの記事のいいね・保存の状態。
///
/// 記事の上と末尾の操作バーで同じインスタンスを共有し、片方で押した結果が
/// もう片方にもすぐ反映されるようにする。
class BlogPostReaction extends ChangeNotifier {
  BlogPostReaction({required this.postId, required this.api});

  final String postId;
  final BlogEngagementApi api;

  bool liked = false;
  int likes = 0;
  bool bookmarked = false;
  bool _likeBusy = false;
  bool _bookmarkBusy = false;
  bool _disposed = false;

  bool get isLoggedIn => api.currentUserId != null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> load() async {
    try {
      final like = await api.fetchLikeState(postId);
      liked = like.liked;
      likes = like.likes;
      _notify();
    } catch (_) {
      // 集計の取得に失敗しても本文の閲覧は妨げない。
    }
    if (!isLoggedIn) return;
    try {
      final ids = await api.fetchBookmarkedIds();
      bookmarked = ids.contains(postId);
      _notify();
    } catch (_) {}
  }

  /// 失敗時は元に戻して false を返す。
  Future<bool> toggleLike() async {
    if (_likeBusy) return true;
    final before = (liked, likes);
    _likeBusy = true;
    liked = !liked;
    likes = (likes + (liked ? 1 : -1)).clamp(0, 1 << 30);
    _notify();
    try {
      final state = await api.toggleLike(postId);
      liked = state.liked;
      likes = state.likes;
      return true;
    } catch (_) {
      liked = before.$1;
      likes = before.$2;
      return false;
    } finally {
      _likeBusy = false;
      _notify();
    }
  }

  /// 失敗時は元に戻して false を返す。
  Future<bool> setBookmarked(bool next) async {
    if (_bookmarkBusy) return true;
    _bookmarkBusy = true;
    bookmarked = next;
    _notify();
    try {
      await api.setBookmarked(postId, next);
      return true;
    } catch (_) {
      bookmarked = !next;
      return false;
    } finally {
      _bookmarkBusy = false;
      _notify();
    }
  }
}

/// いいね・コメント数・保存・シェアを並べた記事の操作バー。
class BlogActionBar extends StatefulWidget {
  final String postId;
  final String title;
  final BlogEngagementApi api;
  final int commentCount;
  final VoidCallback? onCommentsTap;
  final bool showLabels;

  /// 複数のバーで状態を共有するときに渡す。省略時はバー単独で状態を持つ。
  final BlogPostReaction? reaction;

  const BlogActionBar({
    super.key,
    required this.postId,
    required this.title,
    required this.api,
    this.commentCount = 0,
    this.onCommentsTap,
    this.showLabels = false,
    this.reaction,
  });

  @override
  State<BlogActionBar> createState() => _BlogActionBarState();
}

class _BlogActionBarState extends State<BlogActionBar> {
  BlogPostReaction? _ownReaction;

  BlogPostReaction get _reaction => widget.reaction ?? _ownReaction!;

  @override
  void initState() {
    super.initState();
    if (widget.reaction == null) {
      _ownReaction = BlogPostReaction(postId: widget.postId, api: widget.api)
        ..load();
    }
  }

  @override
  void dispose() {
    _ownReaction?.dispose();
    super.dispose();
  }

  Future<void> _toggleLike() async {
    final ok = await _reaction.toggleLike();
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('いいねを保存できませんでした')));
    }
  }

  Future<void> _toggleBookmark() async {
    if (!_reaction.isLoggedIn) {
      _showLoginPrompt(context, '保存');
      return;
    }
    final next = !_reaction.bookmarked;
    final ok = await _reaction.setBookmarked(next);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            !ok ? '保存を更新できませんでした' : (next ? '保存しました' : '保存を解除しました'),
          ),
        ),
      );
  }

  Future<void> _share(String channel) async {
    final postId = widget.postId;
    final title = widget.title;
    final api = widget.api;
    final url = blogPostPublicUrl(postId);
    var completed = false;
    try {
      switch (channel) {
        case 'copy':
          await Clipboard.setData(ClipboardData(text: url));
          completed = true;
        case 'native':
          final box = context.findRenderObject();
          final result = await SharePlus.instance.share(
            ShareParams(
              text: '$title\n$url',
              subject: title,
              sharePositionOrigin: box is RenderBox && box.hasSize
                  ? box.localToGlobal(Offset.zero) & box.size
                  : null,
            ),
          );
          if (result.status == ShareResultStatus.dismissed) return;
          completed = result.status == ShareResultStatus.success;
        default:
          final uri = blogShareIntentUri(channel, url: url, title: title);
          if (uri == null) return;
          completed = await launchUrl(
            uri,
            mode: LaunchMode.externalApplication,
          );
      }
    } on Exception {
      // 端末やブラウザーがコピー・共有を拒否しても、公開URLは表示できる。
    }
    if (!completed) {
      if (mounted) await _showShareLink(url);
      return;
    }
    // 外部サービスは投稿完了を返さないため、投稿画面を開く要求を計測する。
    unawaitedTrack(api, postId, 'share', channel: channel);
    if (channel == 'copy' && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('リンクをコピーしました')));
    }
  }

  Future<void> _showShareLink(String url) => showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('リンクを選択してコピー'),
          content: SingleChildScrollView(child: SelectableText(url)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('閉じる'),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _reaction,
      builder: (context, _) => _buildBar(context),
    );
  }

  Widget _buildBar(BuildContext context) {
    final labels = widget.showLabels;
    final liked = _reaction.liked;
    final likes = _reaction.likes;
    final bookmarked = _reaction.bookmarked;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: const BoxDecoration(
        border: Border.symmetric(
          horizontal: BorderSide(color: BlogReadingTheme.line),
        ),
      ),
      child: Row(
        children: [
          _BarButton(
            key: const Key('blog_like_button'),
            tooltip: liked ? 'いいねを取り消す' : 'いいね',
            icon: liked ? Icons.favorite : Icons.favorite_border,
            color: liked ? _likeColor : BlogReadingTheme.sub,
            label: labels ? '$likes いいね' : '$likes',
            onTap: _toggleLike,
          ),
          if (widget.onCommentsTap != null)
            _BarButton(
              tooltip: 'コメントへ移動',
              icon: Icons.chat_bubble_outline,
              color: BlogReadingTheme.sub,
              label: '${widget.commentCount}',
              onTap: widget.onCommentsTap!,
            ),
          const Spacer(),
          _BarButton(
            key: const Key('blog_bookmark_button'),
            tooltip: bookmarked ? '保存を解除' : '保存',
            icon: bookmarked ? Icons.bookmark : Icons.bookmark_border,
            color: bookmarked ? BlogReadingTheme.ink : BlogReadingTheme.sub,
            label: labels ? (bookmarked ? '保存済み' : '保存') : null,
            onTap: _toggleBookmark,
          ),
          PopupMenuButton<String>(
            key: const Key('blog_share_button'),
            tooltip: 'シェア',
            onSelected: _share,
            position: PopupMenuPosition.under,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'x', child: Text('X でポスト')),
              PopupMenuItem(value: 'bluesky', child: Text('Bluesky でシェア')),
              PopupMenuItem(value: 'line', child: Text('LINE で送る')),
              PopupMenuItem(value: 'facebook', child: Text('Facebook でシェア')),
              PopupMenuItem(value: 'native', child: Text('その他のアプリ')),
              PopupMenuItem(value: 'copy', child: Text('リンクをコピー')),
            ],
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.ios_share,
                      size: 19,
                      color: BlogReadingTheme.sub,
                    ),
                    if (labels) ...[
                      const SizedBox(width: 6),
                      const Text(
                        'シェア',
                        style: TextStyle(
                          fontSize: 13,
                          color: BlogReadingTheme.sub,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final Color color;
  final String? label;
  final VoidCallback onTap;

  const _BarButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 19, color: color),
                  if (label != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      label!,
                      style: TextStyle(
                        fontSize: 13,
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 計測は失敗しても画面操作を止めない。
void unawaitedTrack(
  BlogEngagementApi api,
  String postId,
  String event, {
  String? channel,
  String? referrer,
}) {
  api
      .track(postId, event, channel: channel, referrer: referrer)
      .catchError((_) {});
}

/// コメント一覧と投稿欄。
class BlogCommentsSection extends StatefulWidget {
  final String postId;
  final BlogEngagementApi api;
  final ValueChanged<int>? onCountChanged;

  const BlogCommentsSection({
    super.key,
    required this.postId,
    required this.api,
    this.onCountChanged,
  });

  @override
  State<BlogCommentsSection> createState() => _BlogCommentsSectionState();
}

class _BlogCommentsSectionState extends State<BlogCommentsSection> {
  final _controller = TextEditingController();
  List<BlogComment> _comments = const [];
  bool _loading = true;
  bool _posting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final comments = await widget.api.fetchComments(widget.postId);
      if (!mounted) return;
      setState(() {
        _comments = comments;
        _loading = false;
      });
      widget.onCountChanged?.call(comments.length);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'コメントを読み込めませんでした';
        });
      }
    }
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _posting) return;
    setState(() => _posting = true);
    try {
      final comment = await widget.api.addComment(widget.postId, text);
      if (!mounted) return;
      _controller.clear();
      setState(() => _comments = [comment, ..._comments]);
      widget.onCountChanged?.call(_comments.length);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('コメントを投稿できませんでした')));
      }
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  Future<void> _delete(BlogComment comment) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('コメントを削除しますか？'),
        content: const Text('削除したコメントは元に戻せません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('削除する'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.api.deleteComment(comment.id);
      if (!mounted) return;
      setState(
        () => _comments = _comments.where((c) => c.id != comment.id).toList(),
      );
      widget.onCountChanged?.call(_comments.length);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('コメントを削除できませんでした')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = widget.api.currentUserId;
    final length = _controller.text.trim().length;
    const max = BlogEngagementService.maxCommentLength;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'コメント ${_comments.length}',
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: BlogReadingTheme.ink,
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (userId == null)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            decoration: BoxDecoration(
              color: BlogReadingTheme.soft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'コメントや保存にはログインが必要です',
                    style: TextStyle(fontSize: 14, color: BlogReadingTheme.sub),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pushNamed(context, '/login'),
                  style: TextButton.styleFrom(
                    foregroundColor: BlogReadingTheme.ink,
                    minimumSize: const Size(48, 48),
                  ),
                  child: const Text('ログイン'),
                ),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.fromLTRB(14, 4, 8, 8),
            decoration: BoxDecoration(
              border: Border.all(color: BlogReadingTheme.line),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                TextField(
                  key: const Key('blog_comment_field'),
                  controller: _controller,
                  minLines: 2,
                  maxLines: 6,
                  maxLength: max,
                  decoration: const InputDecoration(
                    hintText: '感想や質問を書く（$max文字まで）',
                    border: InputBorder.none,
                    counterText: '',
                  ),
                  style: const TextStyle(fontSize: 14, height: 1.7),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'コメントは公開されます · $length/$max',
                        style: const TextStyle(
                          fontSize: 12,
                          color: BlogReadingTheme.mute,
                        ),
                      ),
                    ),
                    FilledButton(
                      key: const Key('blog_comment_submit'),
                      onPressed: length == 0 || _posting ? null : _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: BlogReadingTheme.ink,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 44),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(_posting ? '投稿中…' : '投稿する'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _error!,
              style: const TextStyle(color: Color(0xFFB91C1C)),
            ),
          )
        else
          for (final comment in _comments)
            _CommentTile(
              comment: comment,
              canDelete: userId != null && comment.userId == userId,
              onDelete: () => _delete(comment),
            ),
      ],
    );
  }
}

class _CommentTile extends StatelessWidget {
  final BlogComment comment;
  final bool canDelete;
  final VoidCallback onDelete;

  const _CommentTile({
    required this.comment,
    required this.canDelete,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final jst = parseBlogDateJst(comment.createdAt.toIso8601String());
    final when = jst == null ? '' : DateFormat('M月d日 HH:mm').format(jst);
    final initial =
        comment.authorName.isEmpty ? '?' : comment.authorName.characters.first;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: BlogReadingTheme.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: const Color(0xFF6B7280),
            child: Text(
              initial,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      comment.authorName,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: BlogReadingTheme.ink,
                      ),
                    ),
                    Text(
                      when,
                      style: const TextStyle(
                        fontSize: 12,
                        color: BlogReadingTheme.mute,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SelectableText(
                  comment.body,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.8,
                    color: BlogReadingTheme.body,
                  ),
                ),
              ],
            ),
          ),
          if (canDelete)
            IconButton(
              tooltip: 'コメントを削除',
              icon: const Icon(Icons.delete_outline, size: 18),
              color: BlogReadingTheme.mute,
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }
}

/// 同じタグを優先した関連記事。
List<Map<String, dynamic>> pickRelatedBlogPosts(
  Map<String, dynamic> current,
  List<Map<String, dynamic>> candidates, {
  int limit = 3,
}) {
  final id = current['id']?.toString();
  final tags = {
    for (final t
        in (current['tags'] is List ? current['tags'] as List : const []))
      t.toString(),
  };
  final scored = <(int, int, Map<String, dynamic>)>[];
  for (var i = 0; i < candidates.length; i++) {
    final c = candidates[i];
    if (c['id']?.toString() == id) continue;
    final ct = c['tags'] is List ? c['tags'] as List : const [];
    final overlap = ct.where((t) => tags.contains(t.toString())).length;
    scored.add((overlap, i, c));
  }
  scored.sort((a, b) {
    final byOverlap = b.$1.compareTo(a.$1);
    return byOverlap != 0 ? byOverlap : a.$2.compareTo(b.$2);
  });
  return scored.take(limit).map((e) => e.$3).toList();
}

class BlogRelatedPosts extends StatelessWidget {
  final List<Map<String, dynamic>> posts;
  const BlogRelatedPosts({super.key, required this.posts});

  @override
  Widget build(BuildContext context) {
    if (posts.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'あわせて読みたい',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: BlogReadingTheme.ink,
          ),
        ),
        const SizedBox(height: 4),
        for (final post in posts)
          InkWell(
            onTap: () => Navigator.pushReplacementNamed(
              context,
              '/blog/post',
              arguments: {'id': post['id'].toString()},
            ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: BlogReadingTheme.line),
                ),
              ),
              child: Text(
                post['title']?.toString() ?? '無題',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: BlogReadingTheme.ink,
                  height: 1.6,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
