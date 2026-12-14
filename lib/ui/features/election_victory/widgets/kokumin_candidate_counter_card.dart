import 'package:flutter/material.dart';

import '../../../../data/kokumin_local_candidate_counter.dart';
import '../../../../data/kokumin_source_verification.dart';

/// The party page's candidate-database counter (公認・推薦・内定込み).
///
/// This is a separate indicator from the 公認-only official-list snapshot in
/// the endorsement summary card: the scope (endorsed + recommended +
/// provisional) and the as-of date differ, and the labels keep the two
/// from being read as the same figure.
class KokuminCandidateCounterCard extends StatelessWidget {
  const KokuminCandidateCounterCard({
    super.key,
    this.counter = kokuminLocalCandidateCounterLatest,
    required this.onOpenSource,
  });

  final KokuminLocalCandidateCounter counter;
  final ValueChanged<String> onOpenSource;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF7C3AED);
    final asOf = counter.sourceAsOf.replaceAll('-', '/');
    final latestDecision = counter.latestDecisionOn?.replaceAll('-', '/');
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
            '候補者・予定候補者（党公式ページ集計）',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
          ),
          const SizedBox(height: 10),
          _totalFigure(counter.totalCount),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _fact('現職 ${counter.incumbentCount}人'),
              _fact('新人 ${counter.newcomerCount}人'),
              _fact('元職 ${counter.formerCount}人'),
              if (latestDecision != null) _fact('最新決定 $latestDecision'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '党公式ページの候補者データベースの集計で、公認・推薦・内定を含みます。'
            '公認のみを集計した公式一覧の「公認掲載」とは、集計範囲と時点が異なる別の指標です。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Text(
            '基準日（$asOf）時点の固定値です。最新の状況は出典をご確認ください。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Text(
            kokuminSourceVerificationLabel(
              sourceUrl: counter.sourceUrl,
              sourceDate: counter.sourceAsOf,
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => onOpenSource(counter.sourceUrl),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('党公式の地方自治体選挙情報を開く'),
          ),
        ],
      ),
    );
  }

  /// The headline total, promoted out of the chip row so the card's primary
  /// figure reads first (the data-portal headline-KPI pattern). The label,
  /// value, and unit stay in a single [Text] so the visible text and the
  /// semantics label remain exactly '候補者・予定候補者 N人'; only the type
  /// scale changes.
  Widget _totalFigure(int totalCount) {
    const accent = Color(0xFF7C3AED);
    return Text.rich(
      TextSpan(
        children: [
          const TextSpan(
            text: '候補者・予定候補者 ',
            style: TextStyle(
              color: accent,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          TextSpan(
            text: '$totalCount',
            style: const TextStyle(
              color: accent,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const TextSpan(
            text: '人',
            style: TextStyle(
              color: accent,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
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
    const accent = Color(0xFF7C3AED);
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
