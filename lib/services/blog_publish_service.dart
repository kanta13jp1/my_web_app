import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/blog_post_id.dart';

/// 更新対象の記事行が 1 件も更新されなかった (削除済み・公開済みで編集不可など)。
class BlogPostNotUpdatedException implements Exception {
  const BlogPostNotUpdatedException();

  @override
  String toString() => '記事を保存できませんでした。記事が削除されたか、編集できない状態 (公開済みなど) に'
      'なっています。変更はまだ保存されていません';
}

class BlogPublishService {
  static final _supabase = Supabase.instance.client;

  static Future<Map<String, dynamic>> publishPost({
    required String id,
    List<String> tags = const [],
  }) async {
    final res = await _supabase.functions.invoke(
      'schedule-hub',
      body: {'action': 'blog.publish_post', 'id': id, 'tags': tags},
    );
    if (res.status != 200) {
      final msg =
          (res.data as Map?)?['error'] ?? 'publish failed (HTTP ${res.status})';
      throw Exception(msg);
    }
    return Map<String, dynamic>.from(res.data as Map);
  }

  static Future<void> updatePost(
    String id, {
    String? title,
    String? content,
    String? notes,
    List<String>? targetPlatforms,
    List<String>? tags,
    String? coverImageUrl,
    String? coverImageAlt,
    bool clearCoverImage = false,
  }) async {
    final updates = <String, dynamic>{};
    if (title != null) updates['title'] = title;
    if (content != null) updates['content'] = content;
    if (notes != null) updates['notes'] = notes;
    if (targetPlatforms != null) updates['target_platforms'] = targetPlatforms;
    if (tags != null) updates['tags'] = tags;
    // 見出し画像: clearCoverImage で URL・代替テキストを明示的に消す。
    if (clearCoverImage) {
      updates['cover_image_url'] = null;
      updates['cover_image_alt'] = null;
    } else if (coverImageUrl != null) {
      updates['cover_image_url'] = coverImageUrl;
      final alt = coverImageAlt?.trim() ?? '';
      updates['cover_image_alt'] = alt.isEmpty ? null : alt;
    }
    if (updates.isEmpty) return;
    // RLS (本人の下書きのみ更新可) で対象外になった場合も PostgREST は
    // エラーを返さず 0 行更新になるため、更新した行を返させて件数で確かめる。
    final rows = await _supabase
        .from('blog_posts')
        .update(updates)
        .eq('id', id)
        .select('id');
    ensureSingleRowUpdated(rows);
  }

  /// update(...).select('id') の結果がちょうど 1 行でなければ例外。
  @visibleForTesting
  static void ensureSingleRowUpdated(Object? rows) {
    if (rows is! List || rows.length != 1) {
      throw const BlogPostNotUpdatedException();
    }
  }

  static Future<void> deletePost(String id) async {
    await _supabase.from('blog_posts').delete().eq('id', id);
  }

  static Future<Map<String, dynamic>> insertPost({
    required String title,
    String content = '',
    String notes = '',
    List<String> targetPlatforms = const ['qiita', 'devto'],
    List<String> tags = const [],
    String? coverImageUrl,
    String? coverImageAlt,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    final coverAlt = coverImageAlt?.trim() ?? '';
    final result = await _supabase
        .from('blog_posts')
        .insert({
          'title': title,
          if (content.isNotEmpty) 'content': content,
          if (notes.isNotEmpty) 'notes': notes,
          'status': 'draft',
          'target_platforms': targetPlatforms,
          'tags': tags,
          if (coverImageUrl != null) 'cover_image_url': coverImageUrl,
          if (coverImageUrl != null && coverAlt.isNotEmpty)
            'cover_image_alt': coverAlt,
          if (userId != null) 'created_by': userId,
        })
        .select()
        .single();
    return Map<String, dynamic>.from(result as Map);
  }

  /// 公開済み記事一覧 (anon 可)
  static Future<List<Map<String, dynamic>>> listPublicPosts({
    int limit = 20,
    int offset = 0,
  }) async {
    final data = await _supabase
        .from('blog_posts')
        .select(
          'id, title, content, excerpt:content_preview, status, posted_at, published_at:posted_at, url, created_by, created_at, target_platforms, tags',
        )
        .eq('status', 'posted')
        .order('posted_at', ascending: false)
        .range(offset, offset + limit - 1);
    return List<Map<String, dynamic>>.from(data as List);
  }

  /// 単記事取得 (anon: posted のみ / authenticated: 全 status)
  static Future<Map<String, dynamic>?> getPostById(String id) async {
    // 数値エイリアス（id=1 等）を UUID へ解決し、不正な ID は
    // Postgres の uuid 型エラーにせず「見つからない」として返す。
    final resolvedId = resolveBlogPostId(id);
    if (resolvedId == null) {
      return null;
    }
    final data = await _supabase
        .from('blog_posts')
        .select(
          'id, title, content, excerpt:content_preview, status, posted_at, published_at:posted_at, url, notes, created_by, created_at, target_platforms, tags, cover_image_url, cover_image_alt',
        )
        .eq('id', resolvedId)
        .maybeSingle();
    if (data == null) return null;
    return Map<String, dynamic>.from(data as Map);
  }
}
