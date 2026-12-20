import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'asset_legacy_migration_preview.dart';

/// One page-wiring target for the legacy migration preview (#6851):
/// a device-local prefs key and the `asset_pref_mirror` pref_key that
/// holds the same value on the server.
///
/// Only keys whose local storage form is `jsonEncode(encodeMirrorValue(x))`
/// (verified per store) are listed, so a decoded local value and the
/// server snapshot value share exactly the same JSON shape and the
/// planner's classification (localOnly / serverOnly / identical /
/// conflict) is meaningful. Owner-scoped keys (category budgets) and
/// keys whose mirror payload shape differs from the local shape
/// (subscription audit v2 payload) are intentionally excluded.
class AssetLegacyMigrationTarget {
  const AssetLegacyMigrationTarget({
    required this.localKey,
    required this.mirrorKey,
  });

  /// SharedPreferences key on this device.
  final String localKey;

  /// `asset_pref_mirror.pref_key` for the same value on the server.
  final String mirrorKey;
}

/// The enumerated target keys for the asset page preview wiring.
class AssetLegacyMigrationTargets {
  const AssetLegacyMigrationTargets._();

  static const List<AssetLegacyMigrationTarget> all =
      <AssetLegacyMigrationTarget>[
    AssetLegacyMigrationTarget(
      localKey: 'asset_account_balance_history_v1',
      mirrorKey: 'account_balance_history',
    ),
    AssetLegacyMigrationTarget(
      localKey: 'asset_card_usage_policies_v1',
      mirrorKey: 'card_usage_policies',
    ),
    AssetLegacyMigrationTarget(
      localKey: 'asset_debt_discipline_reconciled_v1',
      mirrorKey: 'debt_discipline_reconciled',
    ),
    AssetLegacyMigrationTarget(
      localKey: 'asset_recurring_fixed_costs_v1',
      mirrorKey: 'recurring_fixed_costs',
    ),
    AssetLegacyMigrationTarget(
      localKey: 'asset_recurring_ignored_v1',
      mirrorKey: 'recurring_suggestion_ignored',
    ),
    AssetLegacyMigrationTarget(
      localKey: 'asset_recurring_income_ignored_v1',
      mirrorKey: 'recurring_income_suggestion_ignored',
    ),
    AssetLegacyMigrationTarget(
      localKey: 'asset_subscription_duplicate_ignored_v1',
      mirrorKey: 'subscription_duplicate_ignored',
    ),
    AssetLegacyMigrationTarget(
      localKey: 'asset_revolving_credit_configs_v1',
      mirrorKey: 'revolving_credit_configs',
    ),
  ];

  static String? mirrorKeyFor(String localKey) {
    for (final target in all) {
      if (target.localKey == localKey) return target.mirrorKey;
    }
    return null;
  }

  /// Re-keys a boot-prefetch server snapshot (`rowsByKey` from
  /// `AssetPrefMirrorPrefetchResult`, keyed by mirror pref_key, each row
  /// carrying the jsonb `value`) into a snapshot keyed by local prefs
  /// key, ready for [AssetLegacyMigrationPlanner.buildPreview].
  /// Mirror rows for non-target keys are ignored.
  static Map<String, Object?> serverByLocalKey(
    Map<String, Map<String, dynamic>> rowsByKey,
  ) {
    final serverByKey = <String, Object?>{};
    for (final target in all) {
      final row = rowsByKey[target.mirrorKey];
      if (row != null && row.containsKey('value')) {
        serverByKey[target.localKey] = row['value'];
      }
    }
    return serverByKey;
  }
}

/// Builds the legacy migration preview for the asset management page
/// (#6851 page wiring): enumerates the target keys, reads their local
/// values from SharedPreferences and classifies them against the server
/// snapshot handed over by the page (boot `asset_pref_mirror` prefetch).
class AssetLegacyMigrationPageLoader {
  const AssetLegacyMigrationPageLoader({
    this.planner = const AssetLegacyMigrationPlanner(),
  });

  final AssetLegacyMigrationPlanner planner;

  /// Decodes one local prefs value. Local target values are JSON
  /// strings; a non-JSON string is kept verbatim (defensive) and
  /// non-string prefs values are passed through unchanged.
  static Object? decodeLocalValue(Object? raw) {
    if (raw is! String) return raw;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return raw;
    }
  }

  AssetLegacyMigrationPreview buildPreview({
    required SharedPreferences prefs,
    required Map<String, Object?> serverByKey,
    required String? currentOwnerId,
    bool serverFetchFailed = false,
    DateTime? now,
  }) {
    final localByKey = <String, Object?>{};
    for (final target in AssetLegacyMigrationTargets.all) {
      final raw = prefs.get(target.localKey);
      if (raw == null) continue;
      localByKey[target.localKey] = decodeLocalValue(raw);
    }
    final filteredServerByKey = <String, Object?>{
      for (final target in AssetLegacyMigrationTargets.all)
        if (serverByKey.containsKey(target.localKey))
          target.localKey: serverByKey[target.localKey],
    };
    return planner.buildPreview(
      localByKey: localByKey,
      serverByKey: filteredServerByKey,
      currentOwnerId: currentOwnerId,
      // Any local value under a target key predates per-owner server
      // persistence, so its owner is unknown while it exists at all.
      ownerUnknown: localByKey.isNotEmpty,
      serverFetchFailed: serverFetchFailed,
      now: now,
    );
  }

  /// True when the page should surface the preview card: there is
  /// something only on this device or in conflict. Identical /
  /// server-only snapshots need no user action.
  static bool shouldDisplay(AssetLegacyMigrationPreview preview) =>
      preview.localOnlyItems.isNotEmpty || preview.hasConflicts;
}
