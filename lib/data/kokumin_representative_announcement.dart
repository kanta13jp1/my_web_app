/// Fixed facts from the representative's announcements.
/// These snapshots are independent of candidate-list, roster and planning totals.
///
/// The constants below are the reviewed seed/baseline. The Edge Function
/// tracker (supabase/functions/local-election-intelligence/
/// kokumin_announcement_tracker.ts) also persists announcements parsed from
/// the official-site feed into the hub dataset
/// `kokumin_representative_announcement`; [resolveKokuminRepresentativeAnnouncement]
/// picks whichever of the constant and a hub snapshot is newer, so a bad or
/// stale hub value can never silently replace the reviewed facts.
class KokuminRepresentativeAnnouncement {
  const KokuminRepresentativeAnnouncement({
    required this.publishedOn,
    required this.incumbentCount,
    required this.newcomerNominationCount,
    this.nominationMetricLabel = '新人擁立数',
    required this.nationwideMemberTarget,
    required this.originalPostUrl,
    required this.officialSiteUrl,
    this.milestoneSummary,
    this.milestonePostUrl,
  });

  /// Strictly parses a hub snapshot JSON (the shape persisted by the
  /// kokumin_announcement_tracker). Throws [FormatException] on any missing
  /// or invalid required field; unknown extra fields are ignored.
  factory KokuminRepresentativeAnnouncement.fromJson(
    Map<String, dynamic> json,
  ) {
    String requireString(String key) {
      final value = json[key];
      if (value is String && value.trim().isNotEmpty) return value;
      throw FormatException(
        'KokuminRepresentativeAnnouncement.$key must be a non-empty string.',
      );
    }

    int requireCount(String key) {
      final value = json[key];
      if (value is int && value >= 0) return value;
      if (value is double &&
          value >= 0 &&
          value == value.roundToDouble() &&
          value <= 9007199254740991) {
        return value.toInt();
      }
      throw FormatException(
        'KokuminRepresentativeAnnouncement.$key must be a non-negative '
        'integer.',
      );
    }

    String? optionalString(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is String && value.trim().isNotEmpty) return value;
      throw FormatException(
        'KokuminRepresentativeAnnouncement.$key must be a non-empty string '
        'when present.',
      );
    }

    final publishedOn = requireString('publishedOn');
    final parsedDate = DateTime.tryParse(publishedOn);
    final roundTrip = parsedDate == null
        ? null
        : '${parsedDate.year.toString().padLeft(4, '0')}-'
            '${parsedDate.month.toString().padLeft(2, '0')}-'
            '${parsedDate.day.toString().padLeft(2, '0')}';
    if (roundTrip != publishedOn) {
      throw const FormatException(
        'KokuminRepresentativeAnnouncement.publishedOn must be a valid '
        'ISO date (YYYY-MM-DD).',
      );
    }

    return KokuminRepresentativeAnnouncement(
      publishedOn: publishedOn,
      incumbentCount: requireCount('incumbentCount'),
      newcomerNominationCount: requireCount('newcomerNominationCount'),
      nominationMetricLabel: json['nominationMetricLabel'] == null
          ? '新人擁立数'
          : requireString('nominationMetricLabel'),
      nationwideMemberTarget: requireCount('nationwideMemberTarget'),
      originalPostUrl: requireString('originalPostUrl'),
      officialSiteUrl: requireString('officialSiteUrl'),
      milestoneSummary: optionalString('milestoneSummary'),
      milestonePostUrl: optionalString('milestonePostUrl'),
    );
  }

  final String publishedOn;
  final int incumbentCount;
  final int newcomerNominationCount;
  final String nominationMetricLabel;
  final int nationwideMemberTarget;
  final String originalPostUrl;
  final String officialSiteUrl;
  final String? milestoneSummary;
  final String? milestonePostUrl;
}

/// Resolves which announcement to show: the reviewed constant
/// ([fallback], by default [kokuminRepresentativeAnnouncementLatest]) or a
/// hub snapshot parsed from the official-site feed.
///
/// [hubJson] is either the snapshot object itself or a hub row whose
/// `snapshot` value holds it (the hub_data storage shape). The hub value
/// wins only when its publishedOn is the same as or newer than the
/// fallback's; null or malformed hub JSON always resolves to the fallback.
KokuminRepresentativeAnnouncement resolveKokuminRepresentativeAnnouncement(
  Map<String, dynamic>? hubJson, {
  KokuminRepresentativeAnnouncement fallback =
      kokuminRepresentativeAnnouncementLatest,
}) {
  if (hubJson == null) return fallback;
  try {
    final nested = hubJson['snapshot'];
    final candidate =
        nested is Map ? Map<String, dynamic>.from(nested) : hubJson;
    final hub = KokuminRepresentativeAnnouncement.fromJson(candidate);
    return hub.publishedOn.compareTo(fallback.publishedOn) >= 0
        ? hub
        : fallback;
  } on FormatException {
    return fallback;
  } on TypeError {
    return fallback;
  }
}

const kokuminRepresentativeAnnouncement20261109 =
    KokuminRepresentativeAnnouncement(
  publishedOn: '2026-11-09',
  incumbentCount: 420,
  newcomerNominationCount: 243,
  nationwideMemberTarget: 700,
  originalPostUrl: 'https://x.com/tamakiyuichiro/status/2119639251365294529',
  officialSiteUrl: 'https://tamakinet.jp/',
);

const kokuminRepresentativeAnnouncement20261122 =
    KokuminRepresentativeAnnouncement(
  publishedOn: '2026-11-22',
  incumbentCount: 421,
  newcomerNominationCount: 292,
  nominationMetricLabel: '新人・元職',
  nationwideMemberTarget: 700,
  originalPostUrl: 'https://x.com/tamakiyuichiro/status/2124507662427856990',
  officialSiteUrl: 'https://tamakinet.jp/',
  milestoneSummary: '空白県解消・47都道府県達成（鳥取市議選 村尾まさひこ候補 当確）',
  milestonePostUrl: 'https://x.com/tamakiyuichiro/status/2124504534995341736',
);

const kokuminRepresentativeAnnouncement20261211 =
    KokuminRepresentativeAnnouncement(
  publishedOn: '2026-12-11',
  incumbentCount: 426,
  newcomerNominationCount: 335,
  nominationMetricLabel: '新人・元職',
  nationwideMemberTarget: 700,
  originalPostUrl: 'https://x.com/tamakiyuichiro/status/2131208698785874335',
  officialSiteUrl: 'https://tamakinet.jp/',
);

const kokuminRepresentativeAnnouncementLatest =
    kokuminRepresentativeAnnouncement20261211;
