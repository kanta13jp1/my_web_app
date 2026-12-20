import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_income_source_evidence.dart';

IncomeSourceRecord _row(
  IncomeSourceKind kind,
  String? id, {
  String owner = 'synthetic-owner',
  String currency = 'JPY',
  String date = '2026-01-25',
  IncomeDatePrecision precision = IncomeDatePrecision.day,
  int amount = 1000,
  String? payslipId,
  bool requiresLink = false,
}) =>
    IncomeSourceRecord(
      kind: kind,
      id: id,
      ownerId: owner,
      currency: currency,
      date: date,
      datePrecision: precision,
      amount: amount,
      payslipId: payslipId,
      requiresPayslipLink: requiresLink,
    );

IncomeEvidenceProjection _project(
  List<IncomeSourceRecord> records, {
  List<IncomeRelationshipDecision> decisions = const [],
}) =>
    AssetIncomeSourceEvidence.project(
      ownerId: 'synthetic-owner',
      currency: 'JPY',
      records: records,
      decisions: decisions,
    );

void main() {
  test('existing FK resolves a payslip mirror without adding it twice', () {
    final result = _project([
      _row(IncomeSourceKind.payslip, 'p'),
      _row(IncomeSourceKind.salaryIncome, 's', payslipId: 'p'),
    ]);
    expect(result.combinedRecordedTotal, 1000);
    expect(result.matchedEventSubtotal, 1000);
    expect(result.sourceRecordedTotals.values, everyElement(1000));
    expect(result.issues, isEmpty);
    expect(
      result.matchedEvents.single.evidence,
      {IncomeLinkEvidence.existingPayslipFk},
    );
  });

  test('existing FK also resolves a received plan generated from a payslip',
      () {
    final result = _project([
      _row(IncomeSourceKind.payslip, 'p'),
      _row(
        IncomeSourceKind.receivedPlan,
        'payslip_2026-01-25',
        payslipId: 'p',
      ),
    ]);
    expect(result.combinedRecordedTotal, 1000);
    expect(result.matchedEventSubtotal, 1000);
    expect(result.issues, isEmpty);
    expect(
      result.matchedEvents.single.evidence,
      {IncomeLinkEvidence.existingPayslipFk},
    );
  });

  test('received plan FK with a different amount conflicts, never merges',
      () {
    final result = _project([
      _row(IncomeSourceKind.payslip, 'p'),
      _row(
        IncomeSourceKind.receivedPlan,
        'payslip_2026-01-25',
        amount: 1200,
        payslipId: 'p',
      ),
    ]);
    expect(result.combinedRecordedTotal, isNull);
    expect(
      result.issues.map((issue) => issue.problem),
      contains(IncomeEvidenceProblem.eventAmountConflict),
    );
  });

  test('same amount across unlinked sources preserves both and has no total',
      () {
    final result = _project([
      _row(IncomeSourceKind.flow, 'f'),
      _row(IncomeSourceKind.payslip, 'p'),
    ]);
    expect(result.records, hasLength(2));
    expect(result.sourceRecordedTotals.values, everyElement(1000));
    expect(result.combinedRecordedTotal, isNull);
    expect(result.matchedEventSubtotal, isNull);
    expect(
      result.issues.single.recordKeys,
      containsAll(['flow:f', 'payslip:p']),
    );
  });

  test('owner-mismatched records are counted by kind without disclosure', () {
    final result = _project([
      _row(IncomeSourceKind.payslip, 'secret-p', owner: 'other-owner'),
      _row(IncomeSourceKind.payslip, 'secret-p2', owner: ''),
      _row(IncomeSourceKind.flow, 'secret-f', owner: 'other-owner'),
      _row(IncomeSourceKind.flow, 'mine'),
    ]);
    expect(result.records, hasLength(1));
    expect(result.combinedRecordedTotal, isNull);
    expect(result.ownerMismatchCountsByKind, {
      IncomeSourceKind.payslip: 2,
      IncomeSourceKind.flow: 1,
    });
    // 種別と件数だけで、確認できない記録の ID は issue にも残さない。
    for (final issue in result.issues) {
      expect(issue.recordKeys, isNot(contains('payslip:secret-p')));
      expect(issue.recordKeys, isNot(contains('payslip:secret-p2')));
      expect(issue.recordKeys, isNot(contains('flow:secret-f')));
    }
  });

  test('distinct source IDs in the same source are not monetary duplicates',
      () {
    final result = _project([
      _row(IncomeSourceKind.receivedPlan, 'a'),
      _row(IncomeSourceKind.receivedPlan, 'b'),
    ]);
    expect(result.combinedRecordedTotal, 2000);
    expect(result.records, hasLength(2));
  });

  test('explicit session distinction resolves only current observations', () {
    final flow = _row(IncomeSourceKind.flow, 'f');
    final payslip = _row(IncomeSourceKind.payslip, 'p');
    final decision = IncomeRelationshipDecision(
      leftFingerprint: flow.fingerprint,
      rightFingerprint: payslip.fingerprint,
      relationship: IncomeRelationship.distinctEvents,
    );
    expect(
      _project([flow, payslip], decisions: [decision]).combinedRecordedTotal,
      2000,
    );
    final changed = _row(IncomeSourceKind.flow, 'f', amount: 1100);
    final stale = _project([changed, payslip], decisions: [decision]);
    expect(stale.combinedRecordedTotal, isNull);
    expect(
      stale.issues.map((issue) => issue.problem),
      contains(IncomeEvidenceProblem.staleDecision),
    );
  });

  test('explicit session same-event decision can collapse compatible records',
      () {
    final flow = _row(IncomeSourceKind.flow, 'f');
    final payslip = _row(IncomeSourceKind.payslip, 'p');
    final result = _project(
      [flow, payslip],
      decisions: [
        IncomeRelationshipDecision(
          leftFingerprint: flow.fingerprint,
          rightFingerprint: payslip.fingerprint,
          relationship: IncomeRelationship.sameEvent,
        ),
      ],
    );
    expect(result.combinedRecordedTotal, 1000);
    expect(result.matchedEventSubtotal, 1000);
    expect(
      result.matchedEvents.single.evidence,
      {IncomeLinkEvidence.sessionConfirmation},
    );
  });

  test('same source ID conflict blocks total and source subtotal', () {
    final result = _project([
      _row(IncomeSourceKind.flow, 'f'),
      _row(IncomeSourceKind.flow, 'f', amount: 1100),
    ]);
    expect(result.combinedRecordedTotal, isNull);
    expect(result.sourceRecordedTotals[IncomeSourceKind.flow], isNull);
    expect(
      result.issues.single.problem,
      IncomeEvidenceProblem.sameIdConflict,
    );
  });

  test('missing FK target is named without guessing by amount', () {
    final result = _project([
      _row(IncomeSourceKind.salaryIncome, 's', payslipId: 'missing'),
    ]);
    expect(result.combinedRecordedTotal, isNull);
    expect(result.issues.single.recordKeys, ['salaryIncome:s']);
  });

  test('owner mismatch discards foreign values and does not reveal IDs', () {
    final result = _project([
      _row(IncomeSourceKind.payslip, 'foreign-id', owner: 'foreign-owner'),
    ]);
    expect(result.records, isEmpty);
    expect(result.sourceRecordedTotals, isEmpty);
    expect(result.combinedRecordedTotal, isNull);
    expect(result.issues.single.recordKeys, isEmpty);
  });

  test('currency mismatch cannot be added as if converted', () {
    final result = _project([
      _row(IncomeSourceKind.flow, 'f', currency: 'USD'),
    ]);
    expect(result.combinedRecordedTotal, isNull);
    expect(result.sourceRecordedTotals[IncomeSourceKind.flow], isNull);
    expect(
      result.issues.single.problem,
      IncomeEvidenceProblem.currencyMismatch,
    );
  });

  test('day-only payslip never invents an instant for an FK mirror', () {
    final result = _project([
      _row(IncomeSourceKind.payslip, 'p'),
      _row(
        IncomeSourceKind.salaryIncome,
        's',
        payslipId: 'p',
        date: '2026-01-25T00:00:00Z',
        precision: IncomeDatePrecision.instant,
      ),
    ]);
    expect(result.combinedRecordedTotal, isNull);
    expect(result.matchedEventSubtotal, isNull);
    expect(
      result.issues.map((issue) => issue.problem),
      contains(IncomeEvidenceProblem.eventDatePrecisionConflict),
    );
  });

  test('invalid dates and missing IDs are missing evidence, not zero', () {
    final result = _project([
      _row(IncomeSourceKind.flow, null),
      _row(IncomeSourceKind.payslip, 'p', date: '2026-02-30'),
    ]);
    expect(result.combinedRecordedTotal, isNull);
    expect(result.sourceRecordedTotals.values, everyElement(isNull));
  });

  test('empty evidence differs from an explicit zero-valued record', () {
    expect(_project([]).combinedRecordedTotal, isNull);
    final zero = _project([_row(IncomeSourceKind.flow, 'f', amount: 0)]);
    expect(zero.combinedRecordedTotal, 0);
    expect(zero.allowsIncomeDerivedOutput, isTrue);
  });

  test('identical source retrieval is counted once without merging other IDs',
      () {
    final row = _row(IncomeSourceKind.flow, 'f');
    expect(_project([row, row]).combinedRecordedTotal, 1000);
  });

  test('FK amount conflict is not a matched subtotal', () {
    final result = _project([
      _row(IncomeSourceKind.payslip, 'p'),
      _row(IncomeSourceKind.salaryIncome, 's', payslipId: 'p', amount: 1100),
    ]);
    expect(result.combinedRecordedTotal, isNull);
    expect(result.matchedEventSubtotal, isNull);
    expect(result.sourceRecordedTotals[IncomeSourceKind.payslip], 1000);
    expect(result.sourceRecordedTotals[IncomeSourceKind.salaryIncome], 1100);
  });

  test('a declared mirror without its FK remains pending', () {
    final result = _project([
      _row(IncomeSourceKind.salaryIncome, 's', requiresLink: true),
    ]);
    expect(result.combinedRecordedTotal, isNull);
    expect(
      result.issues.single.problem,
      IncomeEvidenceProblem.missingPayslipTarget,
    );
  });

  test('distinct decision cannot contradict an existing FK', () {
    final p = _row(IncomeSourceKind.payslip, 'p');
    final s = _row(IncomeSourceKind.salaryIncome, 's', payslipId: 'p');
    final result = _project(
      [p, s],
      decisions: [
        IncomeRelationshipDecision(
          leftFingerprint: p.fingerprint,
          rightFingerprint: s.fingerprint,
          relationship: IncomeRelationship.distinctEvents,
        ),
      ],
    );
    expect(result.combinedRecordedTotal, isNull);
    expect(result.matchedEventSubtotal, isNull);
    expect(
      result.issues.single.problem,
      IncomeEvidenceProblem.contradictoryDecision,
    );
  });

  test('web-unsafe source amounts and aggregate sums never become totals', () {
    final oversized = _project([
      _row(IncomeSourceKind.flow, 'a', amount: 9007199254740992),
    ]);
    expect(oversized.combinedRecordedTotal, isNull);
    final overflowing = _project([
      _row(IncomeSourceKind.flow, 'a', amount: 9007199254740991),
      _row(IncomeSourceKind.flow, 'b', amount: 1),
    ]);
    expect(overflowing.combinedRecordedTotal, isNull);
    expect(overflowing.sourceRecordedTotals[IncomeSourceKind.flow], isNull);
  });

  test('invalid or timezone-free instants are not normalized into valid dates',
      () {
    for (final date in [
      '2026-02-30T00:00:00Z',
      '2026-01-25T24:00:00Z',
      '2026-01-25T00:00:00',
      '2026-01-25T00:00:00+99:00',
      '2026-01-25T00:00:00+09:99',
    ]) {
      final result = _project([
        _row(
          IncomeSourceKind.flow,
          'f',
          date: date,
          precision: IncomeDatePrecision.instant,
        ),
      ]);
      expect(result.combinedRecordedTotal, isNull);
      expect(result.issues.single.problem, IncomeEvidenceProblem.invalidDate);
    }
  });

  test('explicit FK instants with equivalent offsets keep the same observation',
      () {
    final result = _project([
      _row(
        IncomeSourceKind.payslip,
        'p',
        date: '2026-01-25T00:00:00Z',
        precision: IncomeDatePrecision.instant,
      ),
      _row(
        IncomeSourceKind.salaryIncome,
        's',
        payslipId: 'p',
        date: '2026-01-25T09:00:00+09:00',
        precision: IncomeDatePrecision.instant,
      ),
    ]);
    expect(result.combinedRecordedTotal, 1000);
  });

  test('transitive same-event and distinct decisions remain contradictory', () {
    final a = _row(IncomeSourceKind.flow, 'a');
    final b = _row(IncomeSourceKind.receivedPlan, 'b');
    final c = _row(IncomeSourceKind.payslip, 'c');
    final result = _project(
      [a, b, c],
      decisions: [
        IncomeRelationshipDecision(
          leftFingerprint: a.fingerprint,
          rightFingerprint: b.fingerprint,
          relationship: IncomeRelationship.sameEvent,
        ),
        IncomeRelationshipDecision(
          leftFingerprint: b.fingerprint,
          rightFingerprint: c.fingerprint,
          relationship: IncomeRelationship.sameEvent,
        ),
        IncomeRelationshipDecision(
          leftFingerprint: a.fingerprint,
          rightFingerprint: c.fingerprint,
          relationship: IncomeRelationship.distinctEvents,
        ),
      ],
    );
    expect(result.combinedRecordedTotal, isNull);
    expect(result.matchedEventSubtotal, isNull);
    expect(
      result.issues.map((issue) => issue.problem),
      contains(IncomeEvidenceProblem.contradictoryDecision),
    );
  });

  test('comparison pagination never makes undisplayed pairs look resolved', () {
    final rows = [
      _row(IncomeSourceKind.flow, 'f1'),
      _row(IncomeSourceKind.flow, 'f2'),
      _row(IncomeSourceKind.payslip, 'p1'),
      _row(IncomeSourceKind.payslip, 'p2'),
    ];
    final page = AssetIncomeSourceEvidence.project(
      ownerId: 'synthetic-owner',
      currency: 'JPY',
      records: rows,
      relationshipPage: 1,
      relationshipPageSize: 1,
    );
    expect(page.unresolvedRelationshipCount, 4);
    expect(page.issues, hasLength(1));
    expect(page.combinedRecordedTotal, isNull);
    final outside = AssetIncomeSourceEvidence.project(
      ownerId: 'synthetic-owner',
      currency: 'JPY',
      records: rows,
      relationshipPage: 99,
    );
    expect(outside.issues, isEmpty);
    expect(outside.unresolvedRelationshipCount, 4);
    expect(outside.combinedRecordedTotal, isNull);
  });

  test('large input retains records but refuses partial numeric totals', () {
    final result = _project([
      for (var i = 0; i < 513; i++) _row(IncomeSourceKind.flow, 'f$i'),
    ]);
    expect(result.records, hasLength(513));
    expect(result.combinedRecordedTotal, isNull);
    expect(result.unresolvedRelationshipCount, isNull);
    expect(
      result.issues.single.problem,
      IncomeEvidenceProblem.inputLimitExceeded,
    );
  });
}
