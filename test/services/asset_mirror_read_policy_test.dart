import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_mirror_read_policy.dart';

void main() {
  group('resolveMirrorRead (last-write-wins)', () {
    final t1 = DateTime.utc(2026, 6, 14, 10, 0, 0);
    final t2 = DateTime.utc(2026, 6, 14, 11, 0, 0);

    test('no mirror → keep local', () {
      expect(
        resolveMirrorRead(
          hasLocal: true,
          hasMirror: false,
          localUpdatedAt: t1,
          mirrorUpdatedAt: null,
        ),
        AssetMirrorAdoption.keepLocal,
      );
    });

    test('no local → adopt mirror', () {
      expect(
        resolveMirrorRead(
          hasLocal: false,
          hasMirror: true,
          localUpdatedAt: null,
          mirrorUpdatedAt: t1,
        ),
        AssetMirrorAdoption.adoptMirror,
      );
    });

    test('both present, mirror newer → adopt mirror', () {
      expect(
        resolveMirrorRead(
          hasLocal: true,
          hasMirror: true,
          localUpdatedAt: t1,
          mirrorUpdatedAt: t2,
        ),
        AssetMirrorAdoption.adoptMirror,
      );
    });

    test('both present, local newer → keep local (offline edit preserved)', () {
      expect(
        resolveMirrorRead(
          hasLocal: true,
          hasMirror: true,
          localUpdatedAt: t2,
          mirrorUpdatedAt: t1,
        ),
        AssetMirrorAdoption.keepLocal,
      );
    });

    test('both present, equal timestamps → keep local (stable tie)', () {
      expect(
        resolveMirrorRead(
          hasLocal: true,
          hasMirror: true,
          localUpdatedAt: t1,
          mirrorUpdatedAt: t1,
        ),
        AssetMirrorAdoption.keepLocal,
      );
    });

    test('both present, local timestamp null (legacy) → keep local', () {
      expect(
        resolveMirrorRead(
          hasLocal: true,
          hasMirror: true,
          localUpdatedAt: null,
          mirrorUpdatedAt: t1,
        ),
        AssetMirrorAdoption.keepLocal,
      );
    });

    test('both present, mirror timestamp null → keep local (safe side)', () {
      expect(
        resolveMirrorRead(
          hasLocal: true,
          hasMirror: true,
          localUpdatedAt: t1,
          mirrorUpdatedAt: null,
        ),
        AssetMirrorAdoption.keepLocal,
      );
    });

    test('flag default is ON', () {
      expect(AssetMirrorReadPolicy.authoritative, isTrue);
    });

    test('both timestamps null → keep existing local', () {
      expect(
        resolveMirrorRead(
          hasLocal: true,
          hasMirror: true,
          localUpdatedAt: null,
          mirrorUpdatedAt: null,
        ),
        AssetMirrorAdoption.keepLocal,
      );
    });
  });

  group('mergeMirrorMap (per-key LWW)', () {
    final t1 = DateTime.utc(2026, 6, 14, 10);
    final t2 = DateTime.utc(2026, 6, 14, 11);

    test('union preserves local-only keys and adopts mirror-only keys', () {
      final result = mergeMirrorMap<String, int>(
        local: const {'local': 1},
        mirror: const {'remote': 2},
        dirtyKeys: const {},
        tombstonedKeys: const {},
        adoptConflicts: (_) => fail('No collision expected'),
      );
      expect(result.merged, {'local': 1, 'remote': 2});
      expect(result.adoptedKeys, {'remote'});
    });

    test('dirty keys prevent overwrite and resurrection', () {
      final result = mergeMirrorMap<String, int>(
        local: const {'edited': 1},
        mirror: const {'edited': 2, 'removed': 3, 'clean': 4},
        dirtyKeys: const {'edited', 'removed'},
        tombstonedKeys: const {},
        adoptConflicts: (_) => fail('Dirty keys must bypass LWW'),
      );
      expect(result.merged, {'edited': 1, 'clean': 4});
      expect(result.adoptedKeys, {'clean'});
    });

    test('tombstones block mirror values without deleting local values', () {
      final result = mergeMirrorMap<String, int>(
        local: const {'existing': 1},
        mirror: const {'existing': 2, 'deleted': 3},
        dirtyKeys: const {},
        tombstonedKeys: const {'existing', 'deleted'},
        adoptConflicts: (_) => fail('Tombstones must bypass LWW'),
      );
      expect(result.merged, {'existing': 1});
      expect(result.adoptedKeys, isEmpty);
    });

    test('each collision uses its own timestamps', () {
      final localTimes = <String, DateTime?>{
        'a': t1,
        'b': t2,
        'tie': t1,
        'legacy': null,
      };
      final mirrorTimes = {
        'a': t2,
        'b': t1,
        'tie': t1,
        'legacy': t2,
      };
      final result = mergeMirrorMap<String, int>(
        local: const {'a': 1, 'b': 2, 'tie': 3, 'legacy': 4},
        mirror: const {'a': 10, 'b': 20, 'tie': 30, 'legacy': 40},
        dirtyKeys: const {},
        tombstonedKeys: const {},
        adoptConflicts: (key) =>
            resolveMirrorRead(
              hasLocal: true,
              hasMirror: true,
              localUpdatedAt: localTimes[key],
              mirrorUpdatedAt: mirrorTimes[key],
            ) ==
            AssetMirrorAdoption.adoptMirror,
      );
      expect(result.merged, {'a': 10, 'b': 2, 'tie': 3, 'legacy': 4});
      expect(result.adoptedKeys, {'a'});
    });

    test('rejected collisions preserve nullable values and inputs', () {
      final local = <int, String?>{1: null};
      final mirror = <int, String?>{1: 'remote', 2: 'new'};
      final result = mergeMirrorMap<int, String?>(
        local: local,
        mirror: mirror,
        dirtyKeys: const {},
        tombstonedKeys: const {},
        adoptConflicts: (_) => false,
      );
      expect(result.merged, {1: null, 2: 'new'});
      expect(result.adoptedKeys, {2});
      expect(local, {1: null});
      expect(mirror, {1: 'remote', 2: 'new'});
    });
  });

  group('readPrefKeys (Phase 3 legacy fallback flag)', () {
    test('legacy enabled (default) → aggregated + legacy keys', () {
      expect(
        AssetMirrorReadPolicy.readPrefKeys(
          aggregatedKey: 'asset_display_prefs_v1',
          legacyKeys: const <String>['display_mode', 'section_overrides'],
          legacyDisabled: false,
        ),
        <String>['asset_display_prefs_v1', 'display_mode', 'section_overrides'],
      );
    });

    test('legacy disabled → aggregated key only (fallback retired)', () {
      expect(
        AssetMirrorReadPolicy.readPrefKeys(
          aggregatedKey: 'asset_inflow_prefs_v1',
          legacyKeys: const <String>['inflow_deleted_ids'],
          legacyDisabled: true,
        ),
        <String>['asset_inflow_prefs_v1'],
      );
    });

    test('the Phase 3 build flag defaults to OFF (production unchanged)', () {
      expect(AssetMirrorReadPolicy.legacyReadDisabled, isFalse);
    });
  });
}
