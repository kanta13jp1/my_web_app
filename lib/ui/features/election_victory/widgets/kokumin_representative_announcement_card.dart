import 'package:flutter/material.dart';

import '../../../../data/kokumin_representative_announcement.dart';
import '../../../../data/kokumin_source_verification.dart';

/// An announcement snapshot, with no derived seats or progress calculation.
class KokuminRepresentativeAnnouncementCard extends StatelessWidget {
  const KokuminRepresentativeAnnouncementCard({
    super.key,
    this.announcement = kokuminRepresentativeAnnouncementLatest,
    required this.onOpenSource,
  });

  final KokuminRepresentativeAnnouncement announcement;
  final ValueChanged<String> onOpenSource;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF0F766E);
    final date = announcement.publishedOn.replaceAll('-', '/');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '党代表発表（$date）',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _fact('現職 ${announcement.incumbentCount}人'),
              _fact(
                '${announcement.nominationMetricLabel} '
                '${announcement.newcomerNominationCount}人',
              ),
              if (announcement.milestoneSummary != null)
                _fact(announcement.milestoneSummary!),
              _fact('全国自治体議員 ${announcement.nationwideMemberTarget}人目標'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '公認予定候補の掲載件数や議員名簿の集計、アプリの計画値とは別の指標です。'
            '${announcement.nominationMetricLabel}は当選・議席獲得を示すものではありません。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Text(
            '発表時点の固定値です。最新の状況は出典をご確認ください。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Text(
            kokuminSourceVerificationLabel(
              sourceUrl: announcement.originalPostUrl,
              sourceDate: announcement.publishedOn,
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => onOpenSource(announcement.originalPostUrl),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('党代表の元投稿を開く'),
              ),
              if (announcement.milestonePostUrl != null)
                OutlinedButton.icon(
                  onPressed: () => onOpenSource(announcement.milestonePostUrl!),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('空白県解消の元投稿を開く'),
                ),
              OutlinedButton.icon(
                onPressed: () => onOpenSource(announcement.officialSiteUrl),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('党代表公式サイトの掲載を開く'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Fact chips emphasise each run of digits inside the label (the KPI-chip
  /// pattern): the call sites pass a pre-formatted label, so the digits are
  /// promoted in place and the concatenated plain text (and semantics
  /// label) stays exactly the same.
  Widget _fact(String label) {
    const accent = Color(0xFF0F766E);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text.rich(
        TextSpan(
          style: const TextStyle(
            color: accent,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            height: 1.3,
          ),
          children: _factSpans(label),
        ),
      ),
    );
  }

  static final RegExp _digitRun = RegExp(r'\d[\d,]*');

  static List<TextSpan> _factSpans(String label) {
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in _digitRun.allMatches(label)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: label.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < label.length) {
      spans.add(TextSpan(text: label.substring(cursor)));
    }
    return spans;
  }
}
