// lib/widgets/blog_cover_image.dart
// ブログ記事の見出し画像 (blog_posts.cover_image_url / cover_image_alt)。
// 記事ページ・一覧カード・編集画面で共有する。画像が無い記事は何も描画しない。

import 'package:flutter/material.dart';

/// 記事データから見出し画像 URL を取り出す。空・https 以外は「画像なし」。
String? blogCoverImageUrl(Map<String, dynamic> post) {
  final url = post['cover_image_url']?.toString().trim() ?? '';
  return url.startsWith('https://') ? url : null;
}

/// 見出し画像の代替テキスト。未設定ならタイトルで代替する。
String blogCoverImageAlt(Map<String, dynamic> post) {
  final alt = post['cover_image_alt']?.toString().trim() ?? '';
  return alt.isNotEmpty ? alt : (post['title']?.toString() ?? '');
}

/// 代替テキストの上限。DB の char_length() と EF と同じくコードポイントで数える。
const blogCoverAltMaxLength = 300;

/// 代替テキストの文字数 (前後の空白を除いたコードポイント数)。
int blogCoverAltLength(String alt) => alt.trim().runes.length;

/// 保存する見出し画像の内容。[url] が null なら画像を消す。
@immutable
class BlogCoverChange {
  final String? url;
  final String alt;
  const BlogCoverChange(this.url, this.alt);
}

/// 編集画面の見出し画像の状態。読み込み時 (または最後の保存時) の値を基準にし、
/// 画像欄を変更したときだけ保存内容に含める。別タブで削除した画像を、
/// 画像欄を触っていない保存で復活させないため。
class BlogCoverDraft {
  String? _savedUrl;
  String _savedAlt = '';

  /// 現在の画像 URL。null = 画像なし。
  String? url;

  /// 記事を読み込んだときの値を基準にする。
  void load(String? url, String alt) {
    _savedUrl = url;
    _savedAlt = url == null ? '' : alt.trim();
    this.url = url;
  }

  /// 保存すべき変更。画像欄が基準から変わっていなければ null。
  BlogCoverChange? pendingChange(String alt) {
    final trimmed = url == null ? '' : alt.trim();
    if (url == _savedUrl && trimmed == _savedAlt) return null;
    return BlogCoverChange(url, trimmed);
  }

  /// 保存に成功した [change] を新しい基準にする。保存中に画像欄が
  /// さらに変わっていても、その変更は未保存のまま残る。
  /// 記事から外れた以前の画像は Storage から消さない (本文や他の記事が同じ
  /// 画像を参照していても検出できないため。孤立ファイルの掃除は別途)。
  void markSaved(BlogCoverChange change) {
    _savedUrl = change.url;
    _savedAlt = change.url == null ? '' : change.alt;
  }
}

/// 見出し画像を 16:9・cover で表示する。読み込みに失敗したら余白ごと消え、
/// 画像が無い記事と同じレイアウトに戻る。
class BlogCoverImage extends StatefulWidget {
  final String url;
  final String semanticLabel;
  final double borderRadius;

  /// 固定幅（一覧のサムネイル用）。null なら親の幅いっぱい。
  final double? width;

  /// 画像の外側の余白。失敗時は余白ごと消すため、呼び出し側でなくここで持つ。
  final EdgeInsetsGeometry padding;

  /// 画像の取得元。テストでネットワークを使わずに差し替える。
  @visibleForTesting
  static ImageProvider Function(String url) imageProviderFor = NetworkImage.new;

  const BlogCoverImage({
    super.key,
    required this.url,
    required this.semanticLabel,
    this.borderRadius = 12,
    this.width,
    this.padding = EdgeInsets.zero,
  });

  @override
  State<BlogCoverImage> createState() => _BlogCoverImageState();
}

class _BlogCoverImageState extends State<BlogCoverImage> {
  bool _failed = false;

  @override
  void didUpdateWidget(covariant BlogCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _failed = false;
  }

  void _markFailed() {
    if (_failed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_failed) setState(() => _failed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const SizedBox.shrink();
    final image = Semantics(
      image: true,
      label: widget.semanticLabel,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: ColoredBox(
            color: const Color(0xFFF3F4F6),
            child: Image(
              image: BlogCoverImage.imageProviderFor(widget.url),
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (context, error, stackTrace) {
                _markFailed();
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: widget.padding,
      child: widget.width == null
          ? image
          : SizedBox(width: widget.width, child: image),
    );
  }
}

/// 編集画面の「見出し画像」欄。追加・変更・削除ボタンと代替テキスト入力。
/// アップロード処理は呼び出し側 ([onPick]) が持つ。
class BlogHeadingImageField extends StatelessWidget {
  final String? url;
  final TextEditingController altController;
  final bool uploading;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  /// false なら追加・変更・削除・代替テキストの編集を受け付けない
  /// (保存・公開中、既存記事の読み込み中・読み込み失敗時)。
  final bool enabled;

  /// 管理画面のダークテーマ用の配色にする。
  final bool dark;

  const BlogHeadingImageField({
    super.key,
    required this.url,
    required this.altController,
    required this.uploading,
    required this.onPick,
    required this.onRemove,
    this.enabled = true,
    this.dark = false,
  });

  @override
  Widget build(BuildContext context) {
    final labelColor = dark ? Colors.white70 : const Color(0xFF374151);
    final subColor = dark ? Colors.white38 : const Color(0xFF6B7280);
    final boxColor = dark ? Colors.white10 : const Color(0xFFF3F4F6);
    final accent = dark ? const Color(0xFFFF6B35) : const Color(0xFFC2410C);
    final hasImage = url != null;
    final canEdit = enabled && !uploading;

    return Column(
      key: const Key('blog_heading_image_field'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '見出し画像',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: labelColor,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 6),
        // 広い画面でプレビューが縦に伸びすぎないよう幅を抑える。
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: ColoredBox(
                color: boxColor,
                child: uploading
                    ? Center(child: CircularProgressIndicator(color: accent))
                    : hasImage
                        ? Image.network(
                            url!,
                            key: const Key('blog_heading_image_preview'),
                            fit: BoxFit.cover,
                            semanticLabel: altController.text.trim().isEmpty
                                ? '見出し画像'
                                : altController.text.trim(),
                            errorBuilder: (context, error, stackTrace) =>
                                Center(
                              child: Icon(
                                Icons.broken_image_outlined,
                                color: subColor,
                                size: 36,
                              ),
                            ),
                          )
                        : Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.image_outlined,
                                  color: subColor,
                                  size: 36,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '画像なし (PNG / JPEG / WebP / GIF・10MBまで)',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: subColor,
                                    fontSize: 12,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('blog_heading_image_pick'),
              onPressed: canEdit ? onPick : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: accent,
                minimumSize: const Size(48, 44),
              ),
              icon: Icon(
                hasImage ? Icons.swap_horiz : Icons.add_photo_alternate,
                size: 18,
              ),
              label: Text(hasImage ? '変更' : '画像を追加'),
            ),
            if (hasImage)
              OutlinedButton.icon(
                key: const Key('blog_heading_image_remove'),
                onPressed: canEdit ? onRemove : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor:
                      dark ? const Color(0xFFE57373) : const Color(0xFFB91C1C),
                  minimumSize: const Size(48, 44),
                ),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('削除'),
              ),
          ],
        ),
        if (hasImage) ...[
          const SizedBox(height: 8),
          TextField(
            key: const Key('blog_heading_image_alt'),
            // 保存・公開中に書き換えると送信済みの古い alt で保存されるため止める。
            enabled: canEdit,
            controller: altController,
            maxLength: blogCoverAltMaxLength,
            // maxLength は見た目の文字 (書記素) で数えるため、絵文字を含むと
            // DB・EF の上限 (コードポイント) を超えうる。表示は保存時と同じ数え方。
            buildCounter: (
              context, {
              required currentLength,
              required isFocused,
              maxLength,
            }) {
              final length = blogCoverAltLength(altController.text);
              final over = length > blogCoverAltMaxLength;
              return Text(
                over
                    ? '$length/$blogCoverAltMaxLength (絵文字などは複数文字として数えます)'
                    : '$length/$blogCoverAltMaxLength',
                key: const Key('blog_heading_image_alt_counter'),
                style: TextStyle(
                  color: over ? const Color(0xFFDC2626) : subColor,
                  fontSize: 12,
                ),
              );
            },
            style: TextStyle(color: dark ? Colors.white : null, height: 1.5),
            decoration: InputDecoration(
              labelText: '代替テキスト',
              labelStyle: TextStyle(color: subColor),
              hintText: '画像の内容を短く説明 (未入力ならタイトルを使用)',
              hintStyle: TextStyle(color: subColor, height: 1.5),
              counterStyle: TextStyle(color: subColor),
              border: const OutlineInputBorder(),
              enabledBorder: dark
                  ? const OutlineInputBorder(
                      borderSide: BorderSide(color: Colors.white24),
                    )
                  : null,
              filled: true,
              fillColor: dark ? Colors.white10 : Colors.white,
            ),
          ),
        ],
      ],
    );
  }
}
