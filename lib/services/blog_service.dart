// lib/services/blog_service.dart
// schedule-hub の blog.* actions への薄い Flutter wrapper
// 利用元は blog_draft_editor_page / news_rss_aggregator_page のみ。
// 管理ページ (blog_management_page) は schedule-hub を直接 invoke する
// 独自実装を持つため、ここに wrapper を足しても配線されない (PR #3958 参照)。

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class BlogServiceException implements Exception {
  final String message;
  final int? statusCode;
  BlogServiceException(this.message, {this.statusCode});

  @override
  String toString() => 'BlogServiceException($statusCode): $message';
}

class BlogService {
  final _client = Supabase.instance.client;

  /// 見出し画像の保存先 (公開バケット / migration 20270102120000)。
  static const headingImageBucket = 'blog-heading-images';

  /// 見出し画像の上限 (バケットの file_size_limit と同じ 10MB)。
  static const headingImageMaxBytes = 10 * 1024 * 1024;

  static const _headingImageContentTypes = {
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'webp': 'image/webp',
    'gif': 'image/gif',
  };

  Future<Map<String, dynamic>> _invokeBlogAction(
    String action,
    Map<String, dynamic> params,
  ) async {
    final res = await _client.functions.invoke(
      'schedule-hub',
      body: {'action': action, ...params},
    );
    if (res.status != 200) {
      final msg = (res.data as Map?)?.containsKey('error') == true
          ? (res.data as Map)['error'].toString()
          : 'HTTP ${res.status}';
      throw BlogServiceException(msg, statusCode: res.status);
    }
    return (res.data as Map<String, dynamic>?) ?? {};
  }

  // ── Draft CRUD (blog_posts テーブル) ────────────────────────────

  Future<Map<String, dynamic>> insertPost({
    required String title,
    required String content,
    List<String> targetPlatforms = const ['qiita', 'devto'],
    List<String> tags = const [],
    String notes = '',
    String? coverImageUrl,
    String? coverImageAlt,
  }) async {
    return _invokeBlogAction('blog.insert_post', {
      'title': title,
      'content': content,
      'target_platforms': targetPlatforms,
      'tags': tags,
      'notes': notes,
      if (coverImageUrl != null) 'cover_image_url': coverImageUrl,
      if (coverImageUrl != null && coverImageAlt != null)
        'cover_image_alt': coverImageAlt,
    });
  }

  Future<void> updatePost({
    required String id,
    String? title,
    String? content,
    List<String>? targetPlatforms,
    List<String>? tags,
    String? status,
    String? notes,
    String? coverImageUrl,
    String? coverImageAlt,
    bool clearCoverImage = false,
  }) async {
    final Map<String, dynamic> res;
    try {
      res = await _invokeBlogAction(
        'blog.update_post',
        buildUpdateParams(
          id: id,
          title: title,
          content: content,
          targetPlatforms: targetPlatforms,
          tags: tags,
          status: status,
          notes: notes,
          coverImageUrl: coverImageUrl,
          coverImageAlt: coverImageAlt,
          clearCoverImage: clearCoverImage,
        ),
      );
    } on FunctionException catch (e) {
      // schedule-hub は対象 0 行のとき 404 + error_code: post_not_updated を返す。
      final details = e.details;
      if (details is Map && details['error_code'] == 'post_not_updated') {
        throw BlogServiceException(postNotUpdatedMessage, statusCode: e.status);
      }
      rethrow;
    }
    ensureSingleRowUpdated(res);
  }

  static const postNotUpdatedMessage =
      '記事を保存できませんでした。記事が削除された可能性があります。変更はまだ保存されていません';

  /// blog.update_post の応答が「1 行更新した」でなければ例外。
  /// 旧版の EF (updated を返さない) や 0 行更新を成功扱いにしない。
  @visibleForTesting
  static void ensureSingleRowUpdated(Map<String, dynamic> res) {
    if (res['updated'] != 1) throw BlogServiceException(postNotUpdatedMessage);
  }

  /// blog.update_post の送信内容。null の引数は「変更しない」で送らない。
  /// 見出し画像を消すときは [clearCoverImage] で URL と代替テキストに
  /// 明示的な null を送る ([coverImageUrl] より優先)。
  @visibleForTesting
  static Map<String, dynamic> buildUpdateParams({
    required String id,
    String? title,
    String? content,
    List<String>? targetPlatforms,
    List<String>? tags,
    String? status,
    String? notes,
    String? coverImageUrl,
    String? coverImageAlt,
    bool clearCoverImage = false,
  }) {
    final params = <String, dynamic>{'id': id};
    if (title != null) params['title'] = title;
    if (content != null) params['content'] = content;
    if (targetPlatforms != null) params['target_platforms'] = targetPlatforms;
    if (tags != null) params['tags'] = tags;
    if (status != null) params['status'] = status;
    if (notes != null) params['notes'] = notes;
    if (clearCoverImage) {
      params['cover_image_url'] = null;
      params['cover_image_alt'] = null;
    } else {
      if (coverImageUrl != null) params['cover_image_url'] = coverImageUrl;
      if (coverImageAlt != null) params['cover_image_alt'] = coverImageAlt;
    }
    return params;
  }

  // ── 見出し画像 ──────────────────────────────────────────────────

  /// 拡張子 (png / jpg / jpeg / webp / gif) から Content-Type を返す。
  /// 対応外は null。
  static String? headingImageContentType(String extension) =>
      _headingImageContentTypes[extension.toLowerCase().replaceAll('.', '')];

  /// 選んだファイルの拡張子。名前に対応する拡張子が無ければ MIME から補う
  /// (Web の画像選択はファイル名に拡張子が無い場合がある)。
  static String headingImageExtension(String fileName, String? mimeType) {
    final dot = fileName.lastIndexOf('.');
    final ext = dot >= 0 ? fileName.substring(dot + 1).toLowerCase() : '';
    if (headingImageContentType(ext) != null) return ext;
    final mime = (mimeType ?? '').toLowerCase();
    return mime.startsWith('image/') ? mime.substring('image/'.length) : ext;
  }

  /// 見出し画像を blog-heading-images/<uid>/<timestamp>.<ext> に上げ、
  /// 公開 URL を返す。未ログイン・対応外の形式・サイズ超過は例外。
  Future<String> uploadHeadingImage(
    Uint8List bytes, {
    required String extension,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) {
      throw BlogServiceException('見出し画像のアップロードにはログインが必要です');
    }
    final ext = extension.toLowerCase().replaceAll('.', '');
    final contentType = headingImageContentType(ext);
    if (contentType == null) {
      throw BlogServiceException('PNG / JPEG / WebP / GIF の画像を選んでください');
    }
    if (bytes.length > headingImageMaxBytes) {
      throw BlogServiceException('画像は10MB以下にしてください');
    }
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}.$ext';
    final bucket = _client.storage.from(headingImageBucket);
    await bucket.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: contentType),
    );
    return bucket.getPublicUrl(path);
  }

  // ── 公開 ────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> publishPost(String id) async {
    return _invokeBlogAction('blog.publish_post', {'id': id});
  }

  // ── blog_posts 単件取得 (エディタ用) ─────────────────────────────

  Future<Map<String, dynamic>?> fetchPost(String id) async {
    final res = await _client
        .from('blog_posts')
        .select(
          'id, title, content, status, target_platforms, tags, notes, cover_image_url, cover_image_alt, created_at, updated_at',
        )
        .eq('id', id)
        .maybeSingle();
    return res;
  }
}
