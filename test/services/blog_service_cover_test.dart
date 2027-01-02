import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/blog_publish_service.dart';
import 'package:my_web_app/services/blog_service.dart';

void main() {
  group('BlogService.buildUpdateParams cover image', () {
    test('omits cover keys when not provided (existing saves unchanged)', () {
      final params = BlogService.buildUpdateParams(id: 'p1', title: 'T');
      expect(params, {'id': 'p1', 'title': 'T'});
      expect(params.containsKey('cover_image_url'), isFalse);
      expect(params.containsKey('cover_image_alt'), isFalse);
    });

    test('sends url and alt when set', () {
      final params = BlogService.buildUpdateParams(
        id: 'p1',
        coverImageUrl: 'https://x.test/a.png',
        coverImageAlt: '海',
      );
      expect(params['cover_image_url'], 'https://x.test/a.png');
      expect(params['cover_image_alt'], '海');
    });

    test('clearCoverImage sends explicit nulls and wins over url', () {
      final params = BlogService.buildUpdateParams(
        id: 'p1',
        coverImageUrl: 'https://x.test/a.png',
        coverImageAlt: '海',
        clearCoverImage: true,
      );
      expect(params.containsKey('cover_image_url'), isTrue);
      expect(params['cover_image_url'], isNull);
      expect(params.containsKey('cover_image_alt'), isTrue);
      expect(params['cover_image_alt'], isNull);
    });
  });

  group('update must hit exactly one row', () {
    test('BlogService accepts only updated == 1 from schedule-hub', () {
      BlogService.ensureSingleRowUpdated({'success': true, 'updated': 1});
      for (final res in <Map<String, dynamic>>[
        {'success': true}, // 旧版 EF / 件数不明
        {'success': true, 'updated': 0},
        {'success': true, 'updated': 2},
        {},
      ]) {
        expect(
          () => BlogService.ensureSingleRowUpdated(res),
          throwsA(isA<BlogServiceException>()),
          reason: '$res',
        );
      }
    });

    test('BlogPublishService accepts only a single returned row', () {
      BlogPublishService.ensureSingleRowUpdated([
        {'id': 'p1'},
      ]);
      for (final rows in <Object?>[
        <Object>[],
        null,
        [
          {'id': 'p1'},
          {'id': 'p2'},
        ],
        {'id': 'p1'},
      ]) {
        expect(
          () => BlogPublishService.ensureSingleRowUpdated(rows),
          throwsA(isA<BlogPostNotUpdatedException>()),
          reason: '$rows',
        );
      }
    });
  });

  group('heading image file type', () {
    test('maps supported extensions to content types', () {
      expect(BlogService.headingImageContentType('png'), 'image/png');
      expect(BlogService.headingImageContentType('JPG'), 'image/jpeg');
      expect(BlogService.headingImageContentType('.jpeg'), 'image/jpeg');
      expect(BlogService.headingImageContentType('webp'), 'image/webp');
      expect(BlogService.headingImageContentType('gif'), 'image/gif');
      expect(BlogService.headingImageContentType('svg'), isNull);
      expect(BlogService.headingImageContentType(''), isNull);
    });

    test('extension falls back to MIME type when the name has none', () {
      expect(BlogService.headingImageExtension('photo.PNG', null), 'png');
      expect(BlogService.headingImageExtension('blob', 'image/webp'), 'webp');
      expect(
        BlogService.headingImageExtension('scaled_image', 'image/jpeg'),
        'jpeg',
      );
      expect(BlogService.headingImageExtension('doc.pdf', null), 'pdf');
      expect(
        BlogService.headingImageContentType(
          BlogService.headingImageExtension('doc.pdf', null),
        ),
        isNull,
      );
    });
  });
}
