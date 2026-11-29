import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 記事ごとの公開集計（いいね・コメント・閲覧）。
class BlogPostStats {
  final int likes;
  final int comments;
  final int views;

  const BlogPostStats({this.likes = 0, this.comments = 0, this.views = 0});

  static const empty = BlogPostStats();

  int get popularity => likes * 3 + comments * 5 + views;
}

class BlogComment {
  final String id;
  final String postId;
  final String authorName;
  final String body;
  final DateTime createdAt;
  final String? userId;

  const BlogComment({
    required this.id,
    required this.postId,
    required this.authorName,
    required this.body,
    required this.createdAt,
    this.userId,
  });

  factory BlogComment.fromRow(Map<String, dynamic> row) {
    return BlogComment(
      id: row['id'].toString(),
      postId: row['post_id'].toString(),
      authorName: (row['author_name'] ?? 'ユーザー').toString(),
      body: (row['body'] ?? '').toString(),
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? '') ??
          DateTime.now().toUtc(),
      userId: row['user_id']?.toString(),
    );
  }
}

class BlogLikeState {
  final bool liked;
  final int likes;
  const BlogLikeState({required this.liked, required this.likes});
}

/// 管理者向け解析の記事別行。
class BlogAnalyticsPostRow {
  final String postId;
  final String title;
  final DateTime? postedAt;
  final int views;
  final int likes;
  final int comments;
  final int bookmarks;
  final int shares;
  final int ctaClicks;
  final String topReferrer;

  const BlogAnalyticsPostRow({
    required this.postId,
    required this.title,
    required this.postedAt,
    required this.views,
    required this.likes,
    required this.comments,
    required this.bookmarks,
    required this.shares,
    required this.ctaClicks,
    required this.topReferrer,
  });

  double get ctaRate => views == 0 ? 0 : ctaClicks / views;

  factory BlogAnalyticsPostRow.fromRow(Map<String, dynamic> row) {
    return BlogAnalyticsPostRow(
      postId: row['post_id'].toString(),
      title: (row['title'] ?? '無題').toString(),
      postedAt: DateTime.tryParse(row['posted_at']?.toString() ?? ''),
      views: _asInt(row['views']),
      likes: _asInt(row['likes']),
      comments: _asInt(row['comments']),
      bookmarks: _asInt(row['bookmarks']),
      shares: _asInt(row['shares']),
      ctaClicks: _asInt(row['cta_clicks']),
      topReferrer: (row['top_referrer'] ?? '').toString(),
    );
  }
}

/// 管理者向け解析の日別行（JST）。
class BlogAnalyticsDay {
  final DateTime day;
  final int views;
  final int likes;
  final int comments;
  final int bookmarks;
  final int shares;
  final int ctaClicks;

  const BlogAnalyticsDay({
    required this.day,
    required this.views,
    required this.likes,
    required this.comments,
    required this.bookmarks,
    required this.shares,
    required this.ctaClicks,
  });

  factory BlogAnalyticsDay.fromRow(Map<String, dynamic> row) {
    return BlogAnalyticsDay(
      day: DateTime.parse(row['day'].toString()),
      views: _asInt(row['views']),
      likes: _asInt(row['likes']),
      comments: _asInt(row['comments']),
      bookmarks: _asInt(row['bookmarks']),
      shares: _asInt(row['shares']),
      ctaClicks: _asInt(row['cta_clicks']),
    );
  }
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

/// 公開ブログの読者エンゲージメント操作。
///
/// - いいね・閲覧/シェア/CTA の計測: core-hub（匿名・IP は HMAC で匿名化）
/// - 保存・コメント: RLS 付きテーブル（ログイン必須）
/// - 集計: SECURITY DEFINER の RPC（解析は管理者のみ）
abstract class BlogEngagementApi {
  String? get currentUserId;
  Future<Map<String, BlogPostStats>> fetchPublicStats(List<String> postIds);
  Future<BlogLikeState> fetchLikeState(String postId);
  Future<BlogLikeState> toggleLike(String postId);
  Future<void> track(
    String postId,
    String event, {
    String? channel,
    String? referrer,
  });
  Future<Set<String>> fetchBookmarkedIds();
  Future<bool> setBookmarked(String postId, bool bookmarked);
  Future<List<BlogComment>> fetchComments(String postId);
  Future<BlogComment> addComment(String postId, String body);
  Future<void> deleteComment(String commentId);
}

class BlogEngagementService implements BlogEngagementApi {
  BlogEngagementService({SupabaseClient? client}) : _clientOverride = client;

  final SupabaseClient? _clientOverride;
  SupabaseClient get _client => _clientOverride ?? Supabase.instance.client;

  static const int maxCommentLength = 500;

  @override
  String? get currentUserId {
    try {
      return _client.auth.currentUser?.id;
    } catch (_) {
      // Supabase 未初期化（テスト等）は未ログイン扱い。
      return null;
    }
  }

  @override
  Future<Map<String, BlogPostStats>> fetchPublicStats(
    List<String> postIds,
  ) async {
    if (postIds.isEmpty) return const {};
    final rows = await _client.rpc(
      'blog_post_public_stats',
      params: {'p_post_ids': postIds.take(200).toList()},
    );
    final result = <String, BlogPostStats>{};
    for (final raw in (rows as List? ?? const [])) {
      final row = Map<String, dynamic>.from(raw as Map);
      result[row['post_id'].toString()] = BlogPostStats(
        likes: _asInt(row['likes']),
        comments: _asInt(row['comments']),
        views: _asInt(row['views']),
      );
    }
    return result;
  }

  Future<Map<String, dynamic>> _coreHub(Map<String, dynamic> body) async {
    final response = await _client.functions.invoke('core-hub', body: body);
    final data = response.data;
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  BlogLikeState _likeState(Map<String, dynamic> data) =>
      BlogLikeState(liked: data['liked'] == true, likes: _asInt(data['likes']));

  @override
  Future<BlogLikeState> fetchLikeState(String postId) async {
    return _likeState(
      await _coreHub({'action': 'blog.engage.state', 'post_id': postId}),
    );
  }

  @override
  Future<BlogLikeState> toggleLike(String postId) async {
    return _likeState(
      await _coreHub({'action': 'blog.engage.like', 'post_id': postId}),
    );
  }

  @override
  Future<void> track(
    String postId,
    String event, {
    String? channel,
    String? referrer,
  }) async {
    await _coreHub({
      'action': 'blog.engage.track',
      'post_id': postId,
      'event': event,
      if (channel != null) 'channel': channel,
      if (referrer != null && referrer.isNotEmpty) 'referrer': referrer,
    });
  }

  @override
  Future<Set<String>> fetchBookmarkedIds() async {
    final userId = currentUserId;
    if (userId == null) return <String>{};
    final rows = await _client
        .from('blog_post_bookmarks')
        .select('post_id')
        .eq('user_id', userId);
    return {for (final row in rows as List) (row as Map)['post_id'].toString()};
  }

  @override
  Future<bool> setBookmarked(String postId, bool bookmarked) async {
    final userId = currentUserId;
    if (userId == null) throw StateError('ログインが必要です');
    if (bookmarked) {
      await _client.from('blog_post_bookmarks').upsert(
        {'user_id': userId, 'post_id': postId},
        onConflict: 'user_id,post_id',
        ignoreDuplicates: true,
      );
    } else {
      await _client
          .from('blog_post_bookmarks')
          .delete()
          .eq('user_id', userId)
          .eq('post_id', postId);
    }
    return bookmarked;
  }

  @override
  Future<List<BlogComment>> fetchComments(String postId) async {
    // 匿名閲覧者には user_id 列の権限がないため、ログイン時のみ取得する。
    final columns = currentUserId == null
        ? 'id, post_id, author_name, body, created_at'
        : 'id, post_id, author_name, body, created_at, user_id';
    final rows = await _client
        .from('blog_post_comments')
        .select(columns)
        .eq('post_id', postId)
        .eq('status', 'visible')
        .order('created_at', ascending: false)
        .limit(100);
    return [
      for (final row in rows as List)
        BlogComment.fromRow(Map<String, dynamic>.from(row as Map)),
    ];
  }

  @override
  Future<BlogComment> addComment(String postId, String body) async {
    if (currentUserId == null) throw StateError('ログインが必要です');
    final text = body.trim();
    if (text.isEmpty || text.length > maxCommentLength) {
      throw ArgumentError('コメントは1〜$maxCommentLength文字で入力してください');
    }
    final row = await _client
        .from('blog_post_comments')
        .insert({'post_id': postId, 'body': text})
        .select('id, post_id, author_name, body, created_at, user_id')
        .single();
    return BlogComment.fromRow(Map<String, dynamic>.from(row));
  }

  @override
  Future<void> deleteComment(String commentId) async {
    await _client.from('blog_post_comments').delete().eq('id', commentId);
  }

  Future<List<BlogAnalyticsPostRow>> fetchAnalyticsPosts(int days) async {
    final rows = await _client.rpc(
      'blog_analytics_posts',
      params: {'p_days': days},
    );
    return [
      for (final row in (rows as List? ?? const []))
        BlogAnalyticsPostRow.fromRow(Map<String, dynamic>.from(row as Map)),
    ];
  }

  Future<List<BlogAnalyticsDay>> fetchAnalyticsDaily(int days) async {
    final rows = await _client.rpc(
      'blog_analytics_daily',
      params: {'p_days': days},
    );
    return [
      for (final row in (rows as List? ?? const []))
        BlogAnalyticsDay.fromRow(Map<String, dynamic>.from(row as Map)),
    ];
  }

  /// 一覧に表示した記事を、インプレッションとして記録する（1人1日1回）。
  Future<void> trackImpressions(List<String> postIds) async {
    final ids = postIds.where((id) => id.isNotEmpty).toSet().take(60).toList();
    if (ids.isEmpty) return;
    await _coreHub({'action': 'blog.engage.impressions', 'post_ids': ids});
  }

  /// ログイン後、ブログの CTA から来た新規登録を記事に紐付ける。
  ///
  /// 紐付けの条件（CTA を押した後の新規登録・30日以内）は DB 側で判定する。
  /// 判定が終わったら、成功・不成立にかかわらず端末の記録を消す。
  Future<void> claimPendingAttribution({SharedPreferences? preferences}) async {
    if (currentUserId == null) return;
    final prefs = preferences ?? await SharedPreferences.getInstance();
    final pending = BlogAttributionStore.read(prefs);
    if (pending == null) return;
    await _client.rpc(
      'blog_claim_attribution',
      params: {
        'p_post_id': pending.postId,
        'p_clicked_at': pending.clickedAt.toUtc().toIso8601String(),
      },
    );
    await BlogAttributionStore.clear(prefs);
  }

  Future<bool> fetchIsAdmin() async {
    final userId = currentUserId;
    if (userId == null) return false;
    final row = await _client
        .from('user_profiles')
        .select('is_admin')
        .eq('user_id', userId)
        .maybeSingle();
    return row?['is_admin'] == true;
  }
}

/// ブログの CTA を押した記事を端末に一時保存する（ログイン後の紐付け用）。
class BlogAttributionStore {
  BlogAttributionStore._();

  static const String key = 'blog_attribution_pending_v1';

  static Future<void> save(
    String postId, {
    DateTime? now,
    SharedPreferences? preferences,
  }) async {
    if (postId.isEmpty) return;
    final prefs = preferences ?? await SharedPreferences.getInstance();
    final at = (now ?? DateTime.now()).toUtc().toIso8601String();
    await prefs.setString(key, '$postId|$at');
  }

  static ({String postId, DateTime clickedAt})? read(SharedPreferences prefs) {
    final raw = prefs.getString(key);
    if (raw == null) return null;
    final parts = raw.split('|');
    if (parts.length != 2 || parts[0].isEmpty) return null;
    final at = DateTime.tryParse(parts[1]);
    if (at == null) return null;
    return (postId: parts[0], clickedAt: at);
  }

  static Future<void> clear(SharedPreferences prefs) => prefs.remove(key);
}
