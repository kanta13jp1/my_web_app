// 公開ブログ記事 ID の解決。
//
// blog_posts.id は UUID。ただし外部投稿で数値 ID（例: `/blog/post?id=1`）が
// 共有されてしまったため、既知の数値エイリアスは対応する記事 UUID へ解決する。
// UUID でも既知エイリアスでもない ID は null を返し、呼び出し側は
// DB へ問い合わせず「記事が見つかりません」として扱う
// （Postgres の `invalid input syntax for type uuid` を利用者に見せない）。

const Map<String, String> blogPostIdAliases = {
  // 2027-01-01 X投稿（短時間ブロックで継続するギター基礎練習の設計メモ）が
  // id=1 で共有されたため、正しい記事へ解決する。
  '1': '16d3626c-2e3e-4fa7-83ab-47b4226eab64',
};

final RegExp _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

bool isBlogPostUuid(String id) => _uuidPattern.hasMatch(id.trim());

/// 記事 ID を DB 照会可能な UUID へ解決する。解決できない場合は null。
String? resolveBlogPostId(String id) {
  final trimmed = id.trim();
  if (isBlogPostUuid(trimmed)) {
    return trimmed.toLowerCase();
  }
  return blogPostIdAliases[trimmed];
}
