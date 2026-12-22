import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

RegExp _compileRe2(String pattern) {
  return RegExp(pattern.replaceAll('(?P<', '(?<'));
}

void main() {
  test('firebase.json redirects slashless /labs/* URLs without loops', () {
    final config = jsonDecode(File('firebase.json').readAsStringSync())
        as Map<String, Object?>;
    final hosting = config['hosting']! as Map<String, Object?>;
    final redirects =
        (hosting['redirects']! as List<Object?>).cast<Map<String, Object?>>();

    expect(redirects.length, greaterThanOrEqualTo(3));

    final sharedRule = redirects[0];
    final arenaRule = redirects[1];
    final labRule = redirects[2];

    expect(sharedRule['regex'], r'^/labs/shared/?$');
    expect(sharedRule['destination'], '/labs/shared/reference.html');
    expect(sharedRule['type'], 301);

    expect(arenaRule['regex'], r'^/labs/sea-shelter/arena/?$');
    expect(arenaRule['destination'], '/labs/sea-shelter/arena/index.html');
    expect(arenaRule['type'], 301);

    expect(labRule['regex'], r'^/labs/(?P<lab>[a-z0-9-]+)/?$');
    expect(labRule['destination'], '/labs/:lab/index.html');
    expect(labRule['type'], 301);

    final sharedRe = _compileRe2(sharedRule['regex']! as String);
    final arenaRe = _compileRe2(arenaRule['regex']! as String);
    final labRe = _compileRe2(labRule['regex']! as String);

    expect(sharedRe.hasMatch('/labs/shared'), isTrue);
    expect(sharedRe.hasMatch('/labs/shared/'), isTrue);

    expect(arenaRe.hasMatch('/labs/sea-shelter/arena'), isTrue);
    expect(arenaRe.hasMatch('/labs/sea-shelter/arena/'), isTrue);

    final labsDir = Directory('web/labs');
    final labDirs = labsDir
        .listSync()
        .whereType<Directory>()
        .map((dir) => dir.uri.pathSegments.where((s) => s.isNotEmpty).last)
        .toList()
      ..sort();

    expect(labDirs, isNotEmpty);
    for (final name in labDirs) {
      if (name == 'shared') {
        expect(sharedRe.hasMatch('/labs/$name'), isTrue);
        continue;
      }
      expect(
        File('web/labs/$name/index.html').existsSync(),
        isTrue,
        reason: 'Expected index.html under web/labs/$name',
      );
      expect(labRe.hasMatch('/labs/$name'), isTrue, reason: name);
      expect(labRe.hasMatch('/labs/$name/'), isTrue, reason: '$name/');
    }

    const directFiles = <String>[
      '/labs/hiragana-garden/index.html',
      '/labs/hiragana-garden/style.css',
      '/labs/jwenv/dist/web/src/app.js',
      '/labs/shared/reference.html',
    ];
    for (final path in directFiles) {
      expect(sharedRe.hasMatch(path), isFalse, reason: path);
      expect(arenaRe.hasMatch(path), isFalse, reason: path);
      expect(labRe.hasMatch(path), isFalse, reason: path);
    }
  });

  test(
    'public web/labs and web/games files do not link to private zenn-content repo',
    () {
      const forbidden = 'github.com/kanta13jp1/zenn-content';
      final violations = <String>[];
      for (final rootPath in const <String>['web/labs', 'web/games']) {
        final rootDir = Directory(rootPath);
        if (!rootDir.existsSync()) {
          continue;
        }
        for (final entity in rootDir.listSync(recursive: true)) {
          if (entity is! File) {
            continue;
          }
          final path = entity.path.replaceAll(r'\', '/');
          if (!path.endsWith('.html') &&
              !path.endsWith('.js') &&
              !path.endsWith('.mjs')) {
            continue;
          }
          final text = entity.readAsStringSync();
          if (text.contains(forbidden)) {
            violations.add(path);
          }
        }
      }
      expect(
        violations,
        isEmpty,
        reason: 'Private zenn-content links found in: ${violations.join(', ')}',
      );
    },
  );

  test(
    'public web/games files use root-relative common score JS and hub links',
    () {
      const forbiddenPatterns = <String>[
        '../common/muse-games-score.js',
        '.href = "../"',
      ];
      final violations = <String>[];
      final gamesDir = Directory('web/games');
      expect(gamesDir.existsSync(), isTrue);
      for (final entity in gamesDir.listSync(recursive: true)) {
        if (entity is! File) {
          continue;
        }
        final path = entity.path.replaceAll(r'\', '/');
        if (!path.endsWith('.html') && !path.endsWith('.js')) {
          continue;
        }
        final text = entity.readAsStringSync();
        for (final pattern in forbiddenPatterns) {
          if (text.contains(pattern)) {
            violations.add('$path ($pattern)');
          }
        }
      }
      expect(
        violations,
        isEmpty,
        reason: 'Relative game asset/hub links found: ${violations.join(', ')}',
      );
    },
  );
}
