import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_legacy_migration_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const planner = AssetLegacyMigrationPlanner();
  const applier = AssetLegacyMigrationApplier();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('preview classification (#6851)', () {
    test('classifies localOnly / serverOnly / identical / conflict', () {
      final preview = planner.buildPreview(
        localByKey: <String, Object?>{
          'local_key': <String, dynamic>{'a': 1},
          'same_key': <String, dynamic>{'x': 1, 'y': 2},
          'conflict_key': <String, dynamic>{'v': 1},
        },
        serverByKey: <String, Object?>{
          'server_key': <String, dynamic>{'b': 2},
          // Same content, different key order: still identical.
          'same_key': <String, dynamic>{'y': 2, 'x': 1},
          'conflict_key': <String, dynamic>{'v': 9},
        },
        currentOwnerId: 'user-a',
      );

      AssetLegacyMigrationItem byKey(String key) =>
          preview.items.singleWhere((item) => item.prefKey == key);
      expect(
        byKey('local_key').classification,
        AssetLegacyMigrationClassification.localOnly,
      );
      expect(
        byKey('server_key').classification,
        AssetLegacyMigrationClassification.serverOnly,
      );
      expect(
        byKey('same_key').classification,
        AssetLegacyMigrationClassification.identical,
      );
      expect(
        byKey('conflict_key').classification,
        AssetLegacyMigrationClassification.conflict,
      );
      // Owner-unknown legacy data always requires confirmation.
      expect(preview.requiresConfirmation, isTrue);
      expect(preview.conflictItems.map((item) => item.prefKey), <String>[
        'conflict_key',
      ]);
    });

    test(
      'merged value is a union: server-only entries survive, local wins',
      () {
        final preview = planner.buildPreview(
          localByKey: <String, Object?>{
            'history': <String, dynamic>{
              '2026-06': <String, dynamic>{'famipay': 100},
            },
          },
          serverByKey: <String, Object?>{
            'history': <String, dynamic>{
              '2026-04': <String, dynamic>{'mobit': 210},
              '2026-06': <String, dynamic>{'famipay': 999},
            },
          },
          currentOwnerId: 'user-a',
        );
        final merged = preview.items.single.mergedValue() as Map;
        expect(merged.keys, containsAll(<String>['2026-04', '2026-06']));
        // Recursive union (the #6850 mergeRemote rule): the server-only
        // month survives and the local value wins the shared account.
        expect((merged['2026-04'] as Map)['mobit'], 210);
        expect((merged['2026-06'] as Map)['famipay'], 100);
      },
    );
  });

  group('apply guards (#6851)', () {
    AssetLegacyMigrationPreview previewFor({
      String? owner = 'user-a',
      bool serverFetchFailed = false,
    }) {
      return planner.buildPreview(
        localByKey: <String, Object?>{
          'k': <String, dynamic>{'v': 1},
        },
        serverByKey: <String, Object?>{
          'k': <String, dynamic>{'v': 2},
        },
        currentOwnerId: owner,
        serverFetchFailed: serverFetchFailed,
      );
    }

    test(
      'without explicit confirmation nothing is uploaded or preserved',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final result = await applier.apply(
          preview: previewFor(),
          confirmed: false,
          currentOwnerId: 'user-a',
          prefs: prefs,
        );
        expect(
          result.status,
          AssetLegacyMigrationApplyStatus.blockedNotConfirmed,
        );
        expect(result.mergedByKey, isEmpty);
        expect(
          await const AssetLegacyConflictStore().loadAll(prefs: prefs),
          isEmpty,
        );
      },
    );

    test('logout (no current owner) blocks applying', () async {
      final result = await applier.apply(
        preview: previewFor(owner: null),
        confirmed: true,
        currentOwnerId: null,
      );
      expect(result.status, AssetLegacyMigrationApplyStatus.blockedNoOwner);
    });

    test('account-switch (preview owner differs) blocks applying', () async {
      final result = await applier.apply(
        preview: previewFor(owner: 'user-a'),
        confirmed: true,
        currentOwnerId: 'user-b',
      );
      expect(result.status, AssetLegacyMigrationApplyStatus.blockedStaleOwner);
      expect(result.mergedByKey, isEmpty);
    });

    test(
      'offline / server fetch failure blocks applying (fail-closed)',
      () async {
        final preview = previewFor(serverFetchFailed: true);
        expect(preview.canApply, isFalse);
        final result = await applier.apply(
          preview: preview,
          confirmed: true,
          currentOwnerId: 'user-a',
        );
        expect(
          result.status,
          AssetLegacyMigrationApplyStatus.blockedServerFetchFailed,
        );
      },
    );

    test(
      'confirmed apply preserves both conflict values before merging',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final result = await applier.apply(
          preview: previewFor(),
          confirmed: true,
          currentOwnerId: 'user-a',
          prefs: prefs,
        );
        expect(result.isApplied, isTrue);
        expect(result.preservedConflicts, hasLength(1));
        final stored = await const AssetLegacyConflictStore().loadAll(
          prefs: prefs,
        );
        expect(stored, hasLength(1));
        expect(stored.single.prefKey, 'k');
        expect((stored.single.localValue as Map)['v'], 1);
        expect((stored.single.serverValue as Map)['v'], 2);
        expect(stored.single.ownerId, 'user-a');
      },
    );
  });
}
