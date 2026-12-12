import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/data/kokumin_local_candidate_counter.dart';

void main() {
  group('kokuminLocalCandidateCounterLatest (reviewed baseline)', () {
    test('matches the official page figures read on 2026-12-12', () {
      const counter = kokuminLocalCandidateCounterLatest;
      expect(counter.sourceUrl, 'https://new-kokumin.jp/election-local');
      expect(counter.sourceAsOf, '2026-12-11');
      expect(counter.totalCount, 532);
      expect(counter.incumbentCount, 198);
      expect(counter.newcomerCount, 320);
      expect(counter.formerCount, 14);
      expect(counter.candidateRecordCount, 532);
      expect(counter.latestDecisionOn, '2026-12-09');
    });

    test('is internally consistent', () {
      const counter = kokuminLocalCandidateCounterLatest;
      expect(
        counter.incumbentCount + counter.newcomerCount + counter.formerCount,
        counter.totalCount,
      );
      expect(counter.candidateRecordCount, counter.totalCount);
    });
  });

  group('KokuminLocalCandidateCounter.fromJson', () {
    Map<String, dynamic> validJson() => <String, dynamic>{
          'sourceUrl': 'https://new-kokumin.jp/election-local',
          'sourceAsOf': '2026-12-20',
          'totalCount': 540,
          'incumbentCount': 200,
          'newcomerCount': 326,
          'formerCount': 14,
          'candidateRecordCount': 540,
          'latestDecisionOn': '2026-12-19',
          'unknownExtra': 'ignored',
        };

    test('parses a valid hub snapshot and ignores unknown fields', () {
      final counter = KokuminLocalCandidateCounter.fromJson(validJson());
      expect(counter.sourceAsOf, '2026-12-20');
      expect(counter.totalCount, 540);
      expect(counter.latestDecisionOn, '2026-12-19');
    });

    test('accepts JSON numbers decoded as doubles', () {
      final json = validJson()..['totalCount'] = 540.0;
      json['candidateRecordCount'] = 540.0;
      expect(KokuminLocalCandidateCounter.fromJson(json).totalCount, 540);
    });

    test('accepts a missing latestDecisionOn', () {
      final json = validJson()..remove('latestDecisionOn');
      expect(
        KokuminLocalCandidateCounter.fromJson(json).latestDecisionOn,
        isNull,
      );
    });

    test('throws on missing, malformed or inconsistent fields', () {
      expect(
        () => KokuminLocalCandidateCounter.fromJson(
          validJson()..remove('totalCount'),
        ),
        throwsFormatException,
      );
      expect(
        () => KokuminLocalCandidateCounter.fromJson(
          validJson()..['sourceAsOf'] = '2026-13-40',
        ),
        throwsFormatException,
      );
      expect(
        () => KokuminLocalCandidateCounter.fromJson(
          validJson()..['newcomerCount'] = 999,
        ),
        throwsFormatException,
      );
      expect(
        () => KokuminLocalCandidateCounter.fromJson(
          validJson()..['candidateRecordCount'] = 539,
        ),
        throwsFormatException,
      );
      expect(
        () => KokuminLocalCandidateCounter.fromJson(
          validJson()..['latestDecisionOn'] = 'not-a-date',
        ),
        throwsFormatException,
      );
    });
  });

  group('resolveKokuminLocalCandidateCounter', () {
    Map<String, dynamic> hubSnapshot({required String sourceAsOf}) =>
        <String, dynamic>{
          'sourceUrl': 'https://new-kokumin.jp/election-local',
          'sourceAsOf': sourceAsOf,
          'totalCount': 540,
          'incumbentCount': 200,
          'newcomerCount': 326,
          'formerCount': 14,
          'candidateRecordCount': 540,
          'latestDecisionOn': '2026-12-19',
        };

    test('returns the fallback when hub JSON is null or malformed', () {
      expect(
        resolveKokuminLocalCandidateCounter(null),
        kokuminLocalCandidateCounterLatest,
      );
      expect(
        resolveKokuminLocalCandidateCounter(<String, dynamic>{'bogus': 1}),
        kokuminLocalCandidateCounterLatest,
      );
    });

    test('adopts a hub snapshot that is newer than the constant', () {
      final resolved = resolveKokuminLocalCandidateCounter(
        hubSnapshot(sourceAsOf: '2026-12-20'),
      );
      expect(resolved.totalCount, 540);
      expect(resolved.sourceAsOf, '2026-12-20');
    });

    test('adopts a hub snapshot from a hub row wrapper', () {
      final resolved = resolveKokuminLocalCandidateCounter(<String, dynamic>{
        'dataset': 'kokumin_local_candidate_counter',
        'snapshot': hubSnapshot(sourceAsOf: '2026-12-20'),
      });
      expect(resolved.totalCount, 540);
    });

    test('keeps the constant when the hub snapshot is older', () {
      final resolved = resolveKokuminLocalCandidateCounter(
        hubSnapshot(sourceAsOf: '2026-12-01'),
      );
      expect(resolved, kokuminLocalCandidateCounterLatest);
    });
  });
}
