/// Fixed facts from the party's official local-election page counter.
/// These figures are independent of the official-list (PDF) endorsement
/// tallies, the representative announcements and the member roster.
///
/// The page https://new-kokumin.jp/election-local aggregates the party's
/// candidate database (公認・推薦・内定を含む) and shows the total with a
/// 現職/新人/元職 breakdown. That is a different definition and a different
/// as-of date from the 公認-only PDF snapshot in
/// `dpj_official_endorsements.dart`, so the two must never be merged or
/// labelled as the same figure.
///
/// The constants below are the reviewed seed/baseline. The Edge Function
/// tracker (supabase/functions/local-election-intelligence/
/// kokumin_candidate_counter_tracker.ts) also persists counters parsed from
/// the official page into the hub dataset `kokumin_local_candidate_counter`;
/// [resolveKokuminLocalCandidateCounter] picks whichever of the constant and
/// a hub snapshot is newer, so a bad or stale hub value can never silently
/// replace the reviewed facts.
class KokuminLocalCandidateCounter {
  const KokuminLocalCandidateCounter({
    required this.sourceUrl,
    required this.sourceAsOf,
    required this.totalCount,
    required this.incumbentCount,
    required this.newcomerCount,
    required this.formerCount,
    required this.candidateRecordCount,
    this.latestDecisionOn,
  });

  /// Strictly parses a hub snapshot JSON (the shape persisted by the
  /// kokumin_candidate_counter_tracker). Throws [FormatException] on any
  /// missing or invalid required field and on internally inconsistent
  /// tallies; unknown extra fields are ignored.
  factory KokuminLocalCandidateCounter.fromJson(Map<String, dynamic> json) {
    String requireString(String key) {
      final value = json[key];
      if (value is String && value.trim().isNotEmpty) return value;
      throw FormatException(
        'KokuminLocalCandidateCounter.$key must be a non-empty string.',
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
        'KokuminLocalCandidateCounter.$key must be a non-negative integer.',
      );
    }

    String requireDate(String key) {
      final value = requireString(key);
      final parsed = DateTime.tryParse(value);
      final roundTrip = parsed == null
          ? null
          : '${parsed.year.toString().padLeft(4, '0')}-'
              '${parsed.month.toString().padLeft(2, '0')}-'
              '${parsed.day.toString().padLeft(2, '0')}';
      if (roundTrip != value) {
        throw FormatException(
          'KokuminLocalCandidateCounter.$key must be a valid ISO date '
          '(YYYY-MM-DD).',
        );
      }
      return value;
    }

    String? optionalDate(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is String && value.trim().isNotEmpty) {
        return requireDate(key);
      }
      throw FormatException(
        'KokuminLocalCandidateCounter.$key must be a valid ISO date '
        'when present.',
      );
    }

    final totalCount = requireCount('totalCount');
    final incumbentCount = requireCount('incumbentCount');
    final newcomerCount = requireCount('newcomerCount');
    final formerCount = requireCount('formerCount');
    final candidateRecordCount = requireCount('candidateRecordCount');
    if (totalCount <= 0 ||
        candidateRecordCount != totalCount ||
        incumbentCount + newcomerCount + formerCount != totalCount) {
      throw const FormatException(
        'KokuminLocalCandidateCounter tallies are inconsistent: '
        'incumbent + newcomer + former and the parsed record count must '
        'both equal totalCount.',
      );
    }

    return KokuminLocalCandidateCounter(
      sourceUrl: requireString('sourceUrl'),
      sourceAsOf: requireDate('sourceAsOf'),
      totalCount: totalCount,
      incumbentCount: incumbentCount,
      newcomerCount: newcomerCount,
      formerCount: formerCount,
      candidateRecordCount: candidateRecordCount,
      latestDecisionOn: optionalDate('latestDecisionOn'),
    );
  }

  final String sourceUrl;
  final String sourceAsOf;
  final int totalCount;
  final int incumbentCount;
  final int newcomerCount;
  final int formerCount;
  final int candidateRecordCount;
  final String? latestDecisionOn;
}

/// Resolves which counter to show: the reviewed constant ([fallback], by
/// default [kokuminLocalCandidateCounterLatest]) or a hub snapshot parsed
/// from the official page.
///
/// [hubJson] is either the snapshot object itself or a hub row whose
/// `snapshot` value holds it (the hub_data storage shape). The hub value
/// wins only when its sourceAsOf is the same as or newer than the
/// fallback's; null or malformed hub JSON always resolves to the fallback.
KokuminLocalCandidateCounter resolveKokuminLocalCandidateCounter(
  Map<String, dynamic>? hubJson, {
  KokuminLocalCandidateCounter fallback = kokuminLocalCandidateCounterLatest,
}) {
  if (hubJson == null) return fallback;
  try {
    final nested = hubJson['snapshot'];
    final candidate =
        nested is Map ? Map<String, dynamic>.from(nested) : hubJson;
    final hub = KokuminLocalCandidateCounter.fromJson(candidate);
    return hub.sourceAsOf.compareTo(fallback.sourceAsOf) >= 0 ? hub : fallback;
  } on FormatException {
    return fallback;
  } on TypeError {
    return fallback;
  }
}

/// Reviewed baseline read directly from the official page on 2026-12-12 JST.
/// The page's own as-of label was 2026.12.11; its embedded candidate dataset
/// (532 records) and its dashboard counter agreed exactly
/// (現職 198 / 新人 320 / 元職 14).
const kokuminLocalCandidateCounter20261211 = KokuminLocalCandidateCounter(
  sourceUrl: 'https://new-kokumin.jp/election-local',
  sourceAsOf: '2026-12-11',
  totalCount: 532,
  incumbentCount: 198,
  newcomerCount: 320,
  formerCount: 14,
  candidateRecordCount: 532,
  latestDecisionOn: '2026-12-09',
);

const kokuminLocalCandidateCounterLatest = kokuminLocalCandidateCounter20261211;
