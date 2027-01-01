final _blogImageRe = RegExp(r'!\[([^\]]*)\]\([^)]*\)');

String stripBlogFrontmatter(String? raw) {
  final source = (raw ?? '').trimLeft();
  return source
      .replaceFirst(RegExp(r'^---(?:\r?\n)[\s\S]*?(?:\r?\n)---(?:\r?\n)?'), '')
      .trimLeft();
}

String extractBlogExcerpt(Map<String, dynamic> post, {int maxLength = 140}) {
  final explicit = stripBlogFrontmatter(post['excerpt']?.toString()).trim();
  if (explicit.isNotEmpty) return explicit;
  final content = stripBlogFrontmatter(post['content']?.toString()).trim();
  if (content.isEmpty) return '';
  final plain = content
      .replaceAll(RegExp(r'^#{1,6}\s.*$', multiLine: true), '')
      .replaceAll(RegExp(r'```[\s\S]*?```'), '')
      .replaceAllMapped(RegExp(r'`([^`]*)`'), (m) => m.group(1) ?? '')
      .replaceAll(_blogImageRe, '')
      .replaceAllMapped(
        RegExp(r'\[([^\]]*)\]\([^)]*\)'),
        (m) => m.group(1) ?? '',
      )
      .replaceAll(RegExp(r'[*_~>#-]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (plain.length <= maxLength) return plain;
  return '${plain.substring(0, maxLength)}…';
}

String formatBlogPlatformLabel(String platform) {
  final normalized = platform.trim().toLowerCase();
  return switch (normalized) {
    'app' => '公式ブログ',
    'qiita' => 'Qiita',
    'devto' => 'dev.to',
    'zenn' => 'Zenn',
    'hatena' => 'はてな',
    'note' => 'note',
    '' => '',
    _ => normalized.substring(0, 1).toUpperCase() + normalized.substring(1),
  };
}

/// ブログの日付は閲覧端末のタイムゾーンに依存させず、常に日本時間で表示する。
///
/// `posted_at` は UTC で保存されるため、そのまま整形すると JST の日付と
/// 1日ずれる（例: 2026-11-28T22:00:00Z は JST では 11/29）。
DateTime? parseBlogDateJst(Object? raw) {
  final parsed = DateTime.tryParse(raw?.toString() ?? '');
  if (parsed == null) return null;
  final utc = parsed.toUtc().add(const Duration(hours: 9));
  // 表示専用の「JST の壁時計」値。タイムゾーン変換が二重にかからないよう
  // UTC フラグを外したローカル値として返す。
  return DateTime(
    utc.year,
    utc.month,
    utc.day,
    utc.hour,
    utc.minute,
    utc.second,
  );
}

/// 日本語本文を1分あたり約500文字として読了時間（分）を見積もる。
int estimateBlogReadingMinutes(String? content) {
  final plain = stripBlogFrontmatter(content)
      .replaceAll(RegExp(r'```[\s\S]*?```'), '')
      .replaceAll(_blogImageRe, '')
      .replaceAllMapped(
        RegExp(r'\[([^\]]*)\]\([^)]*\)'),
        (m) => m.group(1) ?? '',
      )
      .replaceAll(RegExp(r'[#*_>`\-\s]'), '');
  if (plain.isEmpty) return 1;
  return (plain.length / 500).ceil().clamp(1, 999);
}

/// 本文を H2（`## `）見出し単位の区間に分ける。目次からのジャンプに使う。
///
/// コードフェンス内の `## ` は見出しとして扱わない。先頭の見出し前の本文は
/// `heading == null` の区間になる。
class BlogSection {
  final String? heading;
  final String markdown;
  const BlogSection({required this.heading, required this.markdown});
}

List<BlogSection> splitBlogSections(String markdown) {
  final sections = <BlogSection>[];
  final buffer = StringBuffer();
  String? heading;
  var inFence = false;

  void flush() {
    final text = buffer.toString();
    if (heading != null || text.trim().isNotEmpty) {
      sections.add(BlogSection(heading: heading, markdown: text.trimRight()));
    }
    buffer.clear();
  }

  for (final line in markdown.split('\n')) {
    if (line.trimLeft().startsWith('```')) inFence = !inFence;
    final match =
        inFence ? null : RegExp(r'^##\s+(.+?)\s*#*\s*$').firstMatch(line);
    if (match != null) {
      flush();
      heading = match.group(1)!.trim();
    }
    buffer.writeln(line);
  }
  flush();
  return sections;
}

/// 本文の書き出しが要約と同じかどうか（記号・空白・改行を無視して先頭20文字で比較）。
bool blogBodyStartsWith(String body, String excerpt) {
  String plain(String s) =>
      stripBlogFrontmatter(s).replaceAll(RegExp(r'[#*_>`\-\s…]'), '');
  final head = plain(excerpt);
  if (head.isEmpty) return false;
  final probe = head.length > 20 ? head.substring(0, 20) : head;
  return plain(body).startsWith(probe);
}

/// 要約が画像 Markdown の alt を漏らしたもの（`!alt`、または本文先頭画像の alt）かどうか。
///
/// 旧実装で保存された `content_preview` が見出し画像の alt になっている記事で、
/// タイトル直下に alt テキストを出さないための判定。
bool isBlogExcerptImageAltLeak(String body, String excerpt) {
  final head = stripBlogFrontmatter(excerpt).trim();
  if (head.isEmpty) return false;
  final source = stripBlogFrontmatter(body);
  for (final m in _blogImageRe.allMatches(source)) {
    final alt = (m.group(1) ?? '').trim();
    if (alt.isNotEmpty && head == '!$alt') return true;
  }
  final first = _blogImageRe.matchAsPrefix(source);
  final firstAlt = (first?.group(1) ?? '').trim();
  return firstAlt.isNotEmpty && head == firstAlt;
}
