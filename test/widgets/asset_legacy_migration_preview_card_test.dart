import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_legacy_migration_preview.dart';
import 'package:my_web_app/widgets/asset_legacy_migration_preview_card.dart';

void main() {
  const planner = AssetLegacyMigrationPlanner();

  AssetLegacyMigrationPreview preview({bool serverFetchFailed = false}) {
    return planner.buildPreview(
      localByKey: <String, Object?>{
        'local_key': <String, dynamic>{'a': 1},
        'conflict_key': <String, dynamic>{'v': 1},
      },
      serverByKey: <String, Object?>{
        'conflict_key': <String, dynamic>{'v': 2},
      },
      currentOwnerId: 'user-a',
      serverFetchFailed: serverFetchFailed,
    );
  }

  testWidgets('preview is displayed with items, counts and conflict note', (
    tester,
  ) async {
    var confirmed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AssetLegacyMigrationPreviewCard(
            preview: preview(),
            onConfirm: () => confirmed = true,
            onCancel: () {},
          ),
        ),
      ),
    );

    expect(find.text('legacyデータ移行プレビュー'), findsOneWidget);
    expect(find.text('local_key'), findsOneWidget);
    expect(find.text('conflict_key'), findsOneWidget);
    expect(find.text('この端末のみ'), findsOneWidget);
    expect(find.text('競合（両方を保存）'), findsOneWidget);
    expect(find.textContaining('両方を保存してから移行します'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('asset_legacy_migration_confirm')),
    );
    expect(confirmed, isTrue);
  });

  testWidgets('offline preview shows the block and disables confirm', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AssetLegacyMigrationPreviewCard(
            preview: preview(serverFetchFailed: true),
            onConfirm: () {},
            onCancel: () {},
          ),
        ),
      ),
    );

    expect(find.textContaining('オフライン時はアップロードしません'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('asset_legacy_migration_confirm')),
    );
    expect(button.onPressed, isNull);
  });
}
