import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/utils/blog_post_id.dart';

void main() {
  group('resolveBlogPostId', () {
    test('UUID はそのまま返す', () {
      const uuid = '16d3626c-2e3e-4fa7-83ab-47b4226eab64';
      expect(resolveBlogPostId(uuid), uuid);
      expect(resolveBlogPostId(' $uuid '), uuid);
      expect(resolveBlogPostId(uuid.toUpperCase()), uuid);
    });

    test('数値エイリアス id=1 はギター基礎練習記事へ解決する', () {
      expect(
        resolveBlogPostId('1'),
        '16d3626c-2e3e-4fa7-83ab-47b4226eab64',
      );
    });

    test('未知の数値・不正な ID は null（DBへ投げない）', () {
      expect(resolveBlogPostId('2'), isNull);
      expect(resolveBlogPostId('abc'), isNull);
      expect(resolveBlogPostId(''), isNull);
    });
  });
}
