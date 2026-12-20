import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/development_achievements_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://dummy.supabase.co',
      publishableKey: 'dummy',
    );
  });

  testWidgets(
    'loads public achievements while signed out and handles short dates',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DevelopmentAchievementsPage(
            publicLoader: () async => [
              {
                'id': 1,
                'title': '公開開発実績A',
                'description': 'ゲスト閲覧可能な実績データ',
                'completed_at': '2026-12-20T12:00:00Z',
              },
              {
                'id': 2,
                'title': '公開開発実績B',
                'description': '短い日付文字列の安全確認',
                'completed_at': '2026',
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('公開開発実績A'), findsOneWidget);
      expect(find.text('2026-12-20'), findsOneWidget);
      expect(find.text('公開開発実績B'), findsOneWidget);
      expect(find.text('2026'), findsOneWidget);
      expect(find.text('実績なし'), findsNothing);
    },
  );
}
