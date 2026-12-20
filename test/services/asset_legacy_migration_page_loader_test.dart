import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_legacy_migration_page_loader.dart';
import 'package:my_web_app/services/asset_legacy_migration_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const loader = AssetLegacyMigrationPageLoader();

  Future<SharedPreferences> prefsWith(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  group('AssetLegacyMigrationTargets', () {
    test('enumerates unique local and mirror keys', () {
      final localKeys =
          AssetLegacyMigrationTargets.all.map((t) => t.localKey).toSet();
      final mirrorKeys =
          AssetLegacyMigrationTargets.all.map((t) => t.mirrorKey).toSet();
      expect(localKeys.length, AssetLegacyMigrationTargets.all.length);
      expect(mirrorKeys.length, AssetLegacyMigrationTargets.all.length);
      expect(
        AssetLegacyMigrationTargets.mirrorKeyFor(
          'asset_account_balance_history_v1',
        ),
        'account_balance_history',
      );
      expect(AssetLegacyMigrationTargets.mirrorKeyFor('unknown_key'), isNull);
    });

    test('serverByLocalKey re-keys prefetch rows and ignores other keys', () {
      final server = AssetLegacyMigrationTargets.serverByLocalKey(
        <String, Map<String, dynamic>>{
          'account_balance_history': <String, dynamic>{
            'pref_key': 'account_balance_history',
            'value': <String, dynamic>{'2026-01': <String, dynamic>{}},
          },
          'watchlist_entries': <String, dynamic>{
            'pref_key': 'watchlist_entries',
            'value': <dynamic>[],
          },
        },
      );
      expect(server.keys, <String>['asset_account_balance_history_v1']);
      expect(
        server['asset_account_balance_history_v1'],
        <String, dynamic>{'2026-01': <String, dynamic>{}},
      );
    });
  });

  group('AssetLegacyMigrationPageLoader.buildPreview', () {
    test('classifies a local-only legacy key from device prefs', () async {
      final prefs = await prefsWith(<String, Object>{
        'asset_card_usage_policies_v1': jsonEncode(<String, dynamic>{
          'policies': <dynamic>[],
        }),
      });
      final preview = loader.buildPreview(
        prefs: prefs,
        serverByKey: const <String, Object?>{},
        currentOwnerId: 'user-a',
      );
      expect(preview.items, hasLength(1));
      expect(
        preview.items.single.classification,
        AssetLegacyMigrationClassification.localOnly,
      );
      expect(preview.ownerUnknown, isTrue);
      expect(AssetLegacyMigrationPageLoader.shouldDisplay(preview), isTrue);
    });

    test('identical when the server snapshot matches the local JSON', () async {
      final value = <String, dynamic>{
        '2026-01': <String, dynamic>{'acct': 1200},
      };
      final prefs = await prefsWith(<String, Object>{
        'asset_account_balance_history_v1': jsonEncode(value),
      });
      final preview = loader.buildPreview(
        prefs: prefs,
        serverByKey: <String, Object?>{
          'asset_account_balance_history_v1': value,
        },
        currentOwnerId: 'user-a',
      );
      expect(
        preview.items.single.classification,
        AssetLegacyMigrationClassification.identical,
      );
      expect(AssetLegacyMigrationPageLoader.shouldDisplay(preview), isFalse);
    });

    test('conflict when local and server values differ', () async {
      final prefs = await prefsWith(<String, Object>{
        'asset_revolving_credit_configs_v1': jsonEncode(<String, dynamic>{
          'a': 1,
        }),
      });
      final preview = loader.buildPreview(
        prefs: prefs,
        serverByKey: const <String, Object?>{
          'asset_revolving_credit_configs_v1': <String, dynamic>{'a': 2},
        },
        currentOwnerId: 'user-a',
      );
      expect(preview.hasConflicts, isTrue);
      expect(AssetLegacyMigrationPageLoader.shouldDisplay(preview), isTrue);
    });

    test('server-only keys need no display and non-target keys are ignored',
        () async {
      final prefs = await prefsWith(<String, Object>{});
      final preview = loader.buildPreview(
        prefs: prefs,
        serverByKey: const <String, Object?>{
          'asset_card_usage_policies_v1': <String, dynamic>{'x': 1},
          'not_a_target_key': <String, dynamic>{'y': 2},
        },
        currentOwnerId: 'user-a',
      );
      expect(preview.items, hasLength(1));
      expect(
        preview.items.single.classification,
        AssetLegacyMigrationClassification.serverOnly,
      );
      expect(preview.ownerUnknown, isFalse);
      expect(AssetLegacyMigrationPageLoader.shouldDisplay(preview), isFalse);
    });

    test('a failed server fetch stays fail-closed (cannot apply)', () async {
      final prefs = await prefsWith(<String, Object>{
        'asset_recurring_fixed_costs_v1': jsonEncode(<dynamic>[]),
      });
      final preview = loader.buildPreview(
        prefs: prefs,
        serverByKey: const <String, Object?>{},
        currentOwnerId: 'user-a',
        serverFetchFailed: true,
      );
      expect(preview.serverFetchFailed, isTrue);
      expect(preview.canApply, isFalse);
      expect(preview.blockedReason, isNotNull);
    });
  });
}
