import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/meal_record.dart';

void main() {
  group('MealType', () {
    test('DB 値と相互変換できる', () {
      expect(MealType.breakfast.dbValue, 'breakfast');
      expect(MealType.lunch.dbValue, 'lunch');
      expect(MealType.dinner.dbValue, 'dinner');
      expect(MealType.snack.dbValue, 'snack');
      expect(MealType.fromDbValue('breakfast'), MealType.breakfast);
      expect(MealType.fromDbValue('lunch'), MealType.lunch);
      expect(MealType.fromDbValue('dinner'), MealType.dinner);
      expect(MealType.fromDbValue('snack'), MealType.snack);
      // 不明な値は行を落とさず間食として扱う。
      expect(MealType.fromDbValue(null), MealType.snack);
      expect(MealType.fromDbValue('unknown'), MealType.snack);
    });

    test('表示名が日本語になる', () {
      expect(MealType.breakfast.label, '朝食');
      expect(MealType.lunch.label, '昼食');
      expect(MealType.dinner.label, '夕食');
      expect(MealType.snack.label, '間食');
    });
  });

  group('MealRecord.fromRow', () {
    test('行を変換し、写真パスとメモを保持する', () {
      final record = MealRecord.fromRow(<String, dynamic>{
        'id': '11111111-1111-1111-1111-111111111111',
        'eaten_at': '2026-12-20T02:11:00.000Z',
        'meal_type': 'breakfast',
        'title': 'トースト',
        'memo': '雪印北海道バター',
        'photo_path': 'user-1/11111111-1111-1111-1111-111111111111.jpg',
        'created_at': '2026-12-20T02:12:00.000Z',
        'updated_at': '2026-12-20T02:12:00.000Z',
      });
      expect(record.mealType, MealType.breakfast);
      expect(record.title, 'トースト');
      expect(record.memo, '雪印北海道バター');
      expect(record.hasPhoto, isTrue);
      expect(record.displayTitle, 'トースト');
    });

    test('写真なし・タイトルなしでも見出しが空にならない', () {
      final record = MealRecord.fromRow(<String, dynamic>{
        'id': '22222222-2222-2222-2222-222222222222',
        'eaten_at': '2026-12-20T03:00:00.000Z',
        'meal_type': 'lunch',
        'title': '',
        'memo': null,
        'photo_path': null,
      });
      expect(record.hasPhoto, isFalse);
      expect(record.displayTitle, '昼食');
    });

    test('タイトルが無ければメモを見出しにする', () {
      final record = MealRecord.fromRow(<String, dynamic>{
        'id': '33333333-3333-3333-3333-333333333333',
        'eaten_at': '2026-12-20T03:00:00.000Z',
        'meal_type': 'snack',
        'title': '',
        'memo': 'コーヒーだけ',
        'photo_path': null,
      });
      expect(record.displayTitle, 'コーヒーだけ');
    });
  });

  group('写真パスと拡張子', () {
    test('パスは user_id/記録ID.拡張子 になる', () {
      expect(
        buildMealPhotoPath(
          userId: 'user-1',
          recordId: 'abc',
          fileName: 'IMG_7662.JPG',
        ),
        'user-1/abc.jpg',
      );
      expect(
        buildMealPhotoPath(
          userId: 'user-1',
          recordId: 'abc',
          fileName: 'photo.png',
        ),
        'user-1/abc.png',
      );
    });

    test('対応外の拡張子は jpg に寄せる', () {
      expect(mealPhotoExtension('movie.mov'), 'jpg');
      expect(mealPhotoExtension('no-extension'), 'jpg');
      expect(mealPhotoExtension('photo.HEIC'), 'heic');
      expect(mealPhotoContentType('png'), 'image/png');
      expect(mealPhotoContentType('jpg'), 'image/jpeg');
    });
  });

  group('mealRecordDateKey', () {
    test('ローカル日付を yyyy-MM-dd にする', () {
      final key = mealRecordDateKey(DateTime(2026, 12, 20, 11, 11));
      expect(key, '2026-12-20');
    });
  });
}
