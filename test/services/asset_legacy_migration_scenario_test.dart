import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_legacy_migration_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Scenario tests for #6851 (split from #5334): device A/B, offline, and
/// logout / account-switch for owner-unknown legacy migration.
///
/// Devices are simulated by swapping the SharedPreferences mock (the same
/// pattern as mirror_two_client_scenario_test.dart); the "server" is an
/// in-memory `Map<String, Object?>` snapshot. A real Supabase session is
/// not faked here — see the PR's Minimal E2E Gate exception.
Future<SharedPreferences> _switchClient([
  Map<String, Object> seed = const <String, Object>{},
]) async {
  SharedPreferences.setMockInitialValues(seed);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const planner = AssetLegacyMigrationPlanner();
  const applier = AssetLegacyMigrationApplier();
  const conflictStore = AssetLegacyConflictStore();

  group('legacy migration scenarios (#6851)', () {
    test(
        'device A/B: A previews and confirms, empty B sees the migrated '
        'values as serverOnly and nothing is lost', () async {
      // Device A: owner-unknown legacy data exists only locally.
      final prefsA = await _switchClient();
      final localA = <String, Object?>{
        'account_balance_history': <String, dynamic>{
          '2026-05': <String, dynamic>{'mobit': 200},
          '2026-06': <String, dynamic>{'mobit': 190},
        },
      };
      final previewA = planner.buildPreview(
        localByKey: localA,
        serverByKey: const <String, Object?>{},
        currentOwnerId: 'user-a',
      );
      expect(previewA.requiresConfirmation, isTrue);
      expect(previewA.localOnlyItems, hasLength(1));

      // Unconfirmed apply must not upload (owner-unknown guard).
      final unconfirmed = await applier.apply(
        preview: previewA,
        confirmed: false,
        currentOwnerId: 'user-a',
        prefs: prefsA,
      );
      expect(unconfirmed.isApplied, isFalse);

      final applied = await applier.apply(
        preview: previewA,
        confirmed: true,
        currentOwnerId: 'user-a',
        prefs: prefsA,
      );
      expect(applied.isApplied, isTrue);
      final server = applied.mergedByKey;

      // Device B: no local data; the preview classifies everything as
      // serverOnly, so B restores from the server instead of migrating.
      await _switchClient();
      final previewB = planner.buildPreview(
        localByKey: const <String, Object?>{},
        serverByKey: server,
        currentOwnerId: 'user-a',
      );
      expect(
        previewB.items.single.classification,
        AssetLegacyMigrationClassification.serverOnly,
      );
      expect(previewB.items.single.mergedValue(), localA.values.single);
    });

    test(
      'device A/B conflict: B has a different local value, both values '
      'are preserved and the merged upload keeps server-only months',
      () async {
        final server = <String, Object?>{
          'account_balance_history': <String, dynamic>{
            '2026-04': <String, dynamic>{'mobit': 210},
            '2026-06': <String, dynamic>{'mobit': 190},
          },
        };
        final prefsB = await _switchClient();
        final previewB = planner.buildPreview(
          localByKey: <String, Object?>{
            'account_balance_history': <String, dynamic>{
              '2026-06': <String, dynamic>{'famipay': 30},
            },
          },
          serverByKey: server,
          currentOwnerId: 'user-a',
        );
        expect(previewB.hasConflicts, isTrue);

        final applied = await applier.apply(
          preview: previewB,
          confirmed: true,
          currentOwnerId: 'user-a',
          prefs: prefsB,
        );
        expect(applied.isApplied, isTrue);
        final merged = applied.mergedByKey['account_balance_history'] as Map;
        expect(merged.keys, containsAll(<String>['2026-04', '2026-06']));
        expect((merged['2026-06'] as Map)['mobit'], 190);
        expect((merged['2026-06'] as Map)['famipay'], 30);

        // Conflict preservation: both original values are stored verbatim.
        final preserved = await conflictStore.loadAll(prefs: prefsB);
        expect(preserved, hasLength(1));
        final localHistory =
            preserved.single.localValue as Map<String, dynamic>;
        final serverHistory =
            preserved.single.serverValue as Map<String, dynamic>;
        expect(localHistory.containsKey('2026-04'), isFalse);
        expect(serverHistory.containsKey('2026-04'), isTrue);
      },
    );

    test(
        'offline: server fetch failure blocks migration and local data '
        'stays untouched (failed fetch is not an empty server)', () async {
      final prefsA = await _switchClient();
      final preview = planner.buildPreview(
        localByKey: <String, Object?>{
          'k': <String, dynamic>{'v': 1},
        },
        serverByKey: const <String, Object?>{},
        currentOwnerId: 'user-a',
        serverFetchFailed: true,
      );
      final result = await applier.apply(
        preview: preview,
        confirmed: true,
        currentOwnerId: 'user-a',
        prefs: prefsA,
      );
      expect(
        result.status,
        AssetLegacyMigrationApplyStatus.blockedServerFetchFailed,
      );
      expect(result.mergedByKey, isEmpty);
      expect(await conflictStore.loadAll(prefs: prefsA), isEmpty);
    });

    test(
        'logout then account-switch: a preview built for user A cannot '
        'be applied while logged out or as user B', () async {
      final prefsA = await _switchClient();
      final preview = planner.buildPreview(
        localByKey: <String, Object?>{
          'k': <String, dynamic>{'v': 1},
        },
        serverByKey: const <String, Object?>{},
        currentOwnerId: 'user-a',
      );

      final loggedOut = await applier.apply(
        preview: preview,
        confirmed: true,
        currentOwnerId: null,
        prefs: prefsA,
      );
      expect(loggedOut.status, AssetLegacyMigrationApplyStatus.blockedNoOwner);

      final switched = await applier.apply(
        preview: preview,
        confirmed: true,
        currentOwnerId: 'user-b',
        prefs: prefsA,
      );
      expect(
        switched.status,
        AssetLegacyMigrationApplyStatus.blockedStaleOwner,
      );

      // The original owner can still apply the same preview afterwards.
      final asOwner = await applier.apply(
        preview: preview,
        confirmed: true,
        currentOwnerId: 'user-a',
        prefs: prefsA,
      );
      expect(asOwner.isApplied, isTrue);
    });
  });
}
