import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Owner-unknown legacy local data migration preview + conflict preservation
/// for asset management (#6851, split from #5334).
///
/// Legacy local values predate per-user server persistence (#6850 unified
/// the 10 mirrored asset types). Their owner is unknown, so they must never
/// be uploaded silently: this module first builds a *preview* of what would
/// be migrated, classifies every key against the server snapshot, and only
/// applies after an explicit confirmation for the *same* authenticated
/// owner that the preview was built for.
///
/// Safety rules (following the #6850 non-destructive pattern):
/// - A failed server fetch is NOT an empty server. When
///   [AssetLegacyMigrationPreview.serverFetchFailed] is true, applying is
///   blocked (fail-closed), so offline edits are never mistaken for
///   "server has nothing" and backfilled destructively.
/// - Conflicts (same key, different local and server values) are preserved:
///   both values are recorded in [AssetLegacyConflictStore] before any
///   merged value is produced, and the merged value is a union
///   (local wins on a scalar conflict, server-only entries are kept),
///   never a destructive overwrite of either side.
/// - Logout (no current owner) and account-switch (preview owner differs
///   from the current owner) both block applying: a preview is bound to
///   the owner it was built for.
enum AssetLegacyMigrationClassification {
  /// Present only on this device.
  localOnly,

  /// Present only on the server.
  serverOnly,

  /// Present on both sides with an identical value.
  identical,

  /// Present on both sides with different values. Both must be preserved.
  conflict,

  /// Present on neither side (defensive; normally not emitted).
  empty,
}

/// One row of a migration preview.
class AssetLegacyMigrationItem {
  const AssetLegacyMigrationItem({
    required this.prefKey,
    required this.classification,
    required this.localValue,
    required this.serverValue,
  });

  final String prefKey;
  final AssetLegacyMigrationClassification classification;
  final Object? localValue;
  final Object? serverValue;

  bool get hasConflict =>
      classification == AssetLegacyMigrationClassification.conflict;

  /// Short human-readable size summary for the preview UI.
  String get summary {
    String describe(Object? value) {
      if (value == null) return 'なし';
      if (value is Map) return '${value.length}件';
      if (value is List) return '${value.length}件';
      if (value is String) return '${value.length}文字';
      return value.runtimeType.toString();
    }

    return 'ローカル: ${describe(localValue)} / サーバ: ${describe(serverValue)}';
  }

  /// Union merge used when this item is applied.
  ///
  /// Maps: server-only keys are kept, local wins on a shared key
  /// (same rule as `AssetAccountBalanceHistoryStore.mergeRemote` in #6850).
  /// Lists: union de-duplicated by canonical JSON, local order first.
  /// Anything else: the local value (the server value is preserved
  /// separately as a conflict record, so nothing is lost).
  Object? mergedValue() {
    final local = localValue;
    final server = serverValue;
    if (local is Map && server is Map) {
      // Recursive union: nested maps (e.g. month -> account balances)
      // are merged key-by-key like #6850's mergeRemote, so a local month
      // never erases server-only accounts inside the same month.
      final merged = <dynamic, dynamic>{};
      server.forEach((key, value) => merged[key] = value);
      local.forEach((key, value) {
        final existing = merged[key];
        if (existing is Map && value is Map) {
          merged[key] = AssetLegacyMigrationItem(
            prefKey: prefKey,
            classification: classification,
            localValue: value,
            serverValue: existing,
          ).mergedValue();
        } else {
          merged[key] = value;
        }
      });
      return merged;
    }
    if (local is List && server is List) {
      final seen = <String>{};
      final merged = <Object?>[];
      for (final entry in <Object?>[...local, ...server]) {
        if (seen.add(assetLegacyCanonicalJson(entry))) {
          merged.add(entry);
        }
      }
      return merged;
    }
    return local ?? server;
  }
}

/// A preserved conflict: both sides of a conflicting key, kept verbatim.
class AssetLegacyConflictRecord {
  const AssetLegacyConflictRecord({
    required this.prefKey,
    required this.localValue,
    required this.serverValue,
    required this.ownerId,
    required this.preservedAt,
  });

  final String prefKey;
  final Object? localValue;
  final Object? serverValue;
  final String? ownerId;
  final DateTime preservedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'prefKey': prefKey,
        'localValue': localValue,
        'serverValue': serverValue,
        'ownerId': ownerId,
        'preservedAt': preservedAt.toUtc().toIso8601String(),
      };

  static AssetLegacyConflictRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final prefKey = raw['prefKey'];
    if (prefKey is! String || prefKey.isEmpty) return null;
    final parsed = DateTime.tryParse(raw['preservedAt']?.toString() ?? '');
    return AssetLegacyConflictRecord(
      prefKey: prefKey,
      localValue: raw['localValue'],
      serverValue: raw['serverValue'],
      ownerId: raw['ownerId']?.toString(),
      preservedAt: parsed ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Local, device-side store for preserved conflicts.
///
/// Conflicts are kept on the device (not uploaded) until the user resolves
/// them; storing both values verbatim means a later resolution never has
/// to reconstruct a value that was overwritten.
class AssetLegacyConflictStore {
  static const String prefsKey = 'asset_legacy_migration_conflicts_v1';

  const AssetLegacyConflictStore();

  Future<List<AssetLegacyConflictRecord>> loadAll({
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final raw = store.getString(prefsKey);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return <AssetLegacyConflictRecord>[
        for (final entry in decoded)
          if (AssetLegacyConflictRecord.fromJson(entry) != null)
            AssetLegacyConflictRecord.fromJson(entry)!,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Appends [records], replacing any earlier record for the same
  /// prefKey + owner pair (the newest preservation wins for display,
  /// and it still carries both values verbatim).
  Future<void> saveAll(
    List<AssetLegacyConflictRecord> records, {
    SharedPreferences? prefs,
  }) async {
    if (records.isEmpty) return;
    final store = prefs ?? await SharedPreferences.getInstance();
    final existing = await loadAll(prefs: store);
    final merged = <AssetLegacyConflictRecord>[
      for (final record in existing)
        if (!records.any(
          (next) =>
              next.prefKey == record.prefKey && next.ownerId == record.ownerId,
        ))
          record,
      ...records,
    ];
    await store.setString(
      prefsKey,
      jsonEncode(<Map<String, dynamic>>[
        for (final record in merged) record.toJson(),
      ]),
    );
  }
}

/// An immutable preview of a legacy migration, bound to one owner.
class AssetLegacyMigrationPreview {
  const AssetLegacyMigrationPreview({
    required this.ownerId,
    required this.ownerUnknown,
    required this.serverFetchFailed,
    required this.createdAt,
    required this.items,
  });

  /// Authenticated user the preview was built for (null when logged out).
  final String? ownerId;

  /// True when the legacy local data has no recorded owner. Such data
  /// always requires explicit confirmation before any upload.
  final bool ownerUnknown;

  /// True when the server snapshot could not be fetched (e.g. offline).
  /// A failed fetch must never be treated as an empty server.
  final bool serverFetchFailed;

  final DateTime createdAt;
  final List<AssetLegacyMigrationItem> items;

  List<AssetLegacyMigrationItem> get conflictItems =>
      <AssetLegacyMigrationItem>[
        for (final item in items)
          if (item.hasConflict) item,
      ];

  List<AssetLegacyMigrationItem> get localOnlyItems =>
      <AssetLegacyMigrationItem>[
        for (final item in items)
          if (item.classification ==
              AssetLegacyMigrationClassification.localOnly)
            item,
      ];

  bool get hasConflicts => conflictItems.isNotEmpty;

  /// Owner-unknown legacy data, local-only data and conflicts all
  /// require the user to see this preview and confirm explicitly.
  bool get requiresConfirmation =>
      ownerUnknown || localOnlyItems.isNotEmpty || hasConflicts;

  /// Applying is allowed only for a signed-in owner with a verified
  /// server snapshot. Offline / fetch-failure is fail-closed.
  bool get canApply => ownerId != null && !serverFetchFailed;

  String? get blockedReason {
    if (serverFetchFailed) {
      return 'サーバの状態を確認できなかったため、移行を停止しました（オフライン時はアップロードしません）';
    }
    if (ownerId == null) {
      return 'ログインしていないため、移行できません';
    }
    return null;
  }

  /// A preview must not be applied after logout / account-switch:
  /// it is stale as soon as the current owner differs from its owner.
  bool isStaleFor(String? currentOwnerId) => ownerId != currentOwnerId;

  /// Both sides of every conflict in this preview, as records to preserve
  /// before any merged value is uploaded.
  List<AssetLegacyConflictRecord> conflictRecords() =>
      <AssetLegacyConflictRecord>[
        for (final item in conflictItems)
          AssetLegacyConflictRecord(
            prefKey: item.prefKey,
            localValue: item.localValue,
            serverValue: item.serverValue,
            ownerId: ownerId,
            preservedAt: createdAt,
          ),
      ];
}

/// Builds previews and merged values. Pure: no I/O, safe to call offline.
class AssetLegacyMigrationPlanner {
  const AssetLegacyMigrationPlanner();

  AssetLegacyMigrationPreview buildPreview({
    required Map<String, Object?> localByKey,
    required Map<String, Object?> serverByKey,
    required String? currentOwnerId,
    bool ownerUnknown = true,
    bool serverFetchFailed = false,
    DateTime? now,
  }) {
    final keys = <String>{...localByKey.keys, ...serverByKey.keys}.toList()
      ..sort();
    final items = <AssetLegacyMigrationItem>[];
    for (final key in keys) {
      final hasLocal = localByKey.containsKey(key) && localByKey[key] != null;
      final hasServer =
          serverByKey.containsKey(key) && serverByKey[key] != null;
      final AssetLegacyMigrationClassification classification;
      if (!hasLocal && !hasServer) {
        classification = AssetLegacyMigrationClassification.empty;
      } else if (hasLocal && !hasServer) {
        classification = AssetLegacyMigrationClassification.localOnly;
      } else if (!hasLocal && hasServer) {
        classification = AssetLegacyMigrationClassification.serverOnly;
      } else if (assetLegacyCanonicalJson(localByKey[key]) ==
          assetLegacyCanonicalJson(serverByKey[key])) {
        classification = AssetLegacyMigrationClassification.identical;
      } else {
        classification = AssetLegacyMigrationClassification.conflict;
      }
      items.add(
        AssetLegacyMigrationItem(
          prefKey: key,
          classification: classification,
          localValue: localByKey[key],
          serverValue: serverByKey[key],
        ),
      );
    }
    return AssetLegacyMigrationPreview(
      ownerId: currentOwnerId,
      ownerUnknown: ownerUnknown,
      serverFetchFailed: serverFetchFailed,
      createdAt: now ?? DateTime.now(),
      items: items,
    );
  }
}

enum AssetLegacyMigrationApplyStatus {
  applied,
  blockedNotConfirmed,
  blockedNoOwner,
  blockedStaleOwner,
  blockedServerFetchFailed,
}

class AssetLegacyMigrationApplyResult {
  const AssetLegacyMigrationApplyResult({
    required this.status,
    required this.mergedByKey,
    required this.preservedConflicts,
  });

  final AssetLegacyMigrationApplyStatus status;

  /// Values that may be uploaded after a successful apply. Empty when blocked.
  final Map<String, Object?> mergedByKey;

  /// Conflicts preserved before merging. Empty when blocked or none.
  final List<AssetLegacyConflictRecord> preservedConflicts;

  bool get isApplied => status == AssetLegacyMigrationApplyStatus.applied;
}

/// Applies a preview after explicit confirmation, preserving conflicts first.
class AssetLegacyMigrationApplier {
  const AssetLegacyMigrationApplier({
    this.conflictStore = const AssetLegacyConflictStore(),
  });

  final AssetLegacyConflictStore conflictStore;

  Future<AssetLegacyMigrationApplyResult> apply({
    required AssetLegacyMigrationPreview preview,
    required bool confirmed,
    required String? currentOwnerId,
    SharedPreferences? prefs,
  }) async {
    AssetLegacyMigrationApplyResult blocked(
      AssetLegacyMigrationApplyStatus status,
    ) =>
        AssetLegacyMigrationApplyResult(
          status: status,
          mergedByKey: const <String, Object?>{},
          preservedConflicts: const <AssetLegacyConflictRecord>[],
        );

    // Owner-unknown legacy data is never uploaded without confirmation.
    if (!confirmed) {
      return blocked(AssetLegacyMigrationApplyStatus.blockedNotConfirmed);
    }
    // Logout: nobody is signed in, so there is no owner to migrate to.
    if (currentOwnerId == null) {
      return blocked(AssetLegacyMigrationApplyStatus.blockedNoOwner);
    }
    // Account-switch: the preview belongs to a different owner.
    if (preview.isStaleFor(currentOwnerId)) {
      return blocked(AssetLegacyMigrationApplyStatus.blockedStaleOwner);
    }
    // Offline / fetch failure: never treat an unknown server as empty.
    if (preview.serverFetchFailed || !preview.canApply) {
      return blocked(AssetLegacyMigrationApplyStatus.blockedServerFetchFailed);
    }

    final preserved = preview.conflictRecords();
    await conflictStore.saveAll(preserved, prefs: prefs);
    return AssetLegacyMigrationApplyResult(
      status: AssetLegacyMigrationApplyStatus.applied,
      mergedByKey: <String, Object?>{
        for (final item in preview.items)
          if (item.classification != AssetLegacyMigrationClassification.empty)
            item.prefKey: item.mergedValue(),
      },
      preservedConflicts: preserved,
    );
  }
}

/// Canonical JSON with sorted map keys, for stable deep equality.
String assetLegacyCanonicalJson(Object? value) {
  Object? normalize(Object? input) {
    if (input is Map) {
      final keys = input.keys.map((key) => key.toString()).toList()..sort();
      return <String, Object?>{
        for (final key in keys) key: normalize(input[key]),
      };
    }
    if (input is List) {
      return <Object?>[for (final entry in input) normalize(entry)];
    }
    return input;
  }

  return jsonEncode(normalize(value));
}
