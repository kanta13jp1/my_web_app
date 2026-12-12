import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/data/kokumin_representative_announcement.dart';
import 'package:my_web_app/data/kokumin_source_verification.dart';

Map<String, dynamic> hubSnapshotJson({
  String publishedOn = '2026-12-11',
  int incumbentCount = 426,
  int newcomerNominationCount = 335,
}) {
  return <String, dynamic>{
    'publishedOn': publishedOn,
    'incumbentCount': incumbentCount,
    'newcomerNominationCount': newcomerNominationCount,
    'nominationMetricLabel': '新人・元職',
    'nationwideMemberTarget': 700,
    'originalPostUrl':
        'https://x.com/tamakiyuichiro/status/2131208698785874335',
    'officialSiteUrl': 'https://tamakinet.jp/',
    'sourceUrl': 'https://tamakinet.jp/',
  };
}

void main() {
  group('fixed constants', () {
    test('latest is the 2026-12-11 announcement (426 / 335)', () {
      expect(
        kokuminRepresentativeAnnouncementLatest,
        same(kokuminRepresentativeAnnouncement20261211),
      );
      const latest = kokuminRepresentativeAnnouncementLatest;
      expect(latest.publishedOn, '2026-12-11');
      expect(latest.incumbentCount, 426);
      expect(latest.newcomerNominationCount, 335);
      expect(latest.nominationMetricLabel, '新人・元職');
      expect(latest.nationwideMemberTarget, 700);
      expect(
        latest.originalPostUrl,
        'https://x.com/tamakiyuichiro/status/2131208698785874335',
      );
      expect(latest.officialSiteUrl, 'https://tamakinet.jp/');
      expect(latest.milestoneSummary, isNull);
      expect(latest.milestonePostUrl, isNull);
    });

    test('2026-12-11 post has a fixed source verification date', () {
      expect(
        kokuminSourceVerifiedOn(
          sourceUrl: 'https://x.com/tamakiyuichiro/status/2131208698785874335',
          sourceDate: '2026-12-11',
        ),
        '2026-12-12',
      );
      expect(
        kokuminSourceVerificationLabel(
          sourceUrl: 'https://x.com/tamakiyuichiro/status/2131208698785874335',
          sourceDate: '2026-12-11',
        ),
        '出典確認日: 2026/12/12',
      );
    });
  });

  group('fromJson', () {
    test('parses the hub snapshot shape written by the tracker', () {
      final parsed =
          KokuminRepresentativeAnnouncement.fromJson(hubSnapshotJson());
      expect(parsed.publishedOn, '2026-12-11');
      expect(parsed.incumbentCount, 426);
      expect(parsed.newcomerNominationCount, 335);
      expect(parsed.nominationMetricLabel, '新人・元職');
      expect(parsed.nationwideMemberTarget, 700);
      expect(
        parsed.originalPostUrl,
        'https://x.com/tamakiyuichiro/status/2131208698785874335',
      );
      expect(parsed.officialSiteUrl, 'https://tamakinet.jp/');
      expect(parsed.milestoneSummary, isNull);
    });

    test('accepts integral doubles and applies the default metric label', () {
      final json = hubSnapshotJson()
        ..remove('nominationMetricLabel')
        ..['incumbentCount'] = 426.0;
      final parsed = KokuminRepresentativeAnnouncement.fromJson(json);
      expect(parsed.incumbentCount, 426);
      expect(parsed.nominationMetricLabel, '新人擁立数');
    });

    test('rejects missing, negative, fractional or malformed values', () {
      final missing = hubSnapshotJson()..remove('incumbentCount');
      expect(
        () => KokuminRepresentativeAnnouncement.fromJson(missing),
        throwsFormatException,
      );

      final negative = hubSnapshotJson()..['newcomerNominationCount'] = -1;
      expect(
        () => KokuminRepresentativeAnnouncement.fromJson(negative),
        throwsFormatException,
      );

      final fractional = hubSnapshotJson()..['incumbentCount'] = 426.5;
      expect(
        () => KokuminRepresentativeAnnouncement.fromJson(fractional),
        throwsFormatException,
      );

      final badDate = hubSnapshotJson()..['publishedOn'] = '2026-13-11';
      expect(
        () => KokuminRepresentativeAnnouncement.fromJson(badDate),
        throwsFormatException,
      );

      final emptyUrl = hubSnapshotJson()..['originalPostUrl'] = '  ';
      expect(
        () => KokuminRepresentativeAnnouncement.fromJson(emptyUrl),
        throwsFormatException,
      );
    });
  });

  group('resolveKokuminRepresentativeAnnouncement', () {
    test('null hub JSON keeps the fixed latest constant', () {
      expect(
        resolveKokuminRepresentativeAnnouncement(null),
        same(kokuminRepresentativeAnnouncementLatest),
      );
    });

    test('an older hub snapshot never replaces the constant', () {
      final resolved = resolveKokuminRepresentativeAnnouncement(
        hubSnapshotJson(
          publishedOn: '2026-11-22',
          incumbentCount: 421,
          newcomerNominationCount: 292,
        ),
      );
      expect(resolved, same(kokuminRepresentativeAnnouncementLatest));
    });

    test('a newer hub snapshot wins over the constant', () {
      final resolved = resolveKokuminRepresentativeAnnouncement(
        hubSnapshotJson(
          publishedOn: '2027-01-15',
          incumbentCount: 430,
          newcomerNominationCount: 340,
        ),
      );
      expect(resolved.publishedOn, '2027-01-15');
      expect(resolved.incumbentCount, 430);
      expect(resolved.newcomerNominationCount, 340);
    });

    test('a same-date hub snapshot wins (freshest record of that day)', () {
      final resolved = resolveKokuminRepresentativeAnnouncement(
        hubSnapshotJson(incumbentCount: 427),
      );
      expect(resolved.publishedOn, '2026-12-11');
      expect(resolved.incumbentCount, 427);
    });

    test('hub row shape ({snapshot: ...}) is unwrapped', () {
      final resolved = resolveKokuminRepresentativeAnnouncement(
        <String, dynamic>{
          'dataset': 'kokumin_representative_announcement',
          'snapshot': hubSnapshotJson(
            publishedOn: '2027-02-01',
            incumbentCount: 431,
            newcomerNominationCount: 350,
          ),
        },
      );
      expect(resolved.publishedOn, '2027-02-01');
      expect(resolved.incumbentCount, 431);
    });

    test('malformed hub JSON falls back to the constant', () {
      expect(
        resolveKokuminRepresentativeAnnouncement(<String, dynamic>{
          'publishedOn': 'not-a-date',
        }),
        same(kokuminRepresentativeAnnouncementLatest),
      );
      expect(
        resolveKokuminRepresentativeAnnouncement(<String, dynamic>{
          'snapshot': 'not-a-map',
        }),
        same(kokuminRepresentativeAnnouncementLatest),
      );
    });

    test('an explicit fallback is honored', () {
      final resolved = resolveKokuminRepresentativeAnnouncement(
        null,
        fallback: kokuminRepresentativeAnnouncement20261109,
      );
      expect(resolved, same(kokuminRepresentativeAnnouncement20261109));
    });
  });
}
