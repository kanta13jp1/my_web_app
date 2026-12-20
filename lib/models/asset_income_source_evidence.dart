import 'dart:convert';

enum IncomeSourceKind { flow, receivedPlan, payslip, salaryIncome }

enum IncomeDatePrecision { day, instant }

enum IncomeRelationship { sameEvent, distinctEvents }

enum IncomeLinkEvidence { existingPayslipFk, sessionConfirmation }

enum IncomeEvidenceProblem {
  ownerMismatch,
  currencyMismatch,
  missingRecordId,
  invalidDate,
  invalidAmount,
  sameIdConflict,
  missingPayslipTarget,
  eventAmountConflict,
  eventDateConflict,
  eventDatePrecisionConflict,
  staleDecision,
  contradictoryDecision,
  missingRelationship,
  inputLimitExceeded,
  readUnconfirmed,
  readLimitReached,
}

class IncomeSourceRecord {
  const IncomeSourceRecord({
    required this.kind,
    required this.id,
    required this.ownerId,
    required this.currency,
    required this.date,
    required this.datePrecision,
    required this.amount,
    this.payslipId,
    this.requiresPayslipLink = false,
    this.evidenceOnly = false,
    this.observedAmount,
  });

  final IncomeSourceKind kind;
  final String? id;
  final String ownerId;
  final String currency;
  final String date;
  final IncomeDatePrecision datePrecision;
  final int amount;
  final String? payslipId;
  final bool requiresPayslipLink;
  final bool evidenceOnly;
  final String? observedAmount;

  String? get key =>
      id == null || id!.trim().isEmpty ? null : '${kind.name}:$id';

  // A decision applies only to the exact source observation and owner.
  String get fingerprint => jsonEncode([
        key,
        ownerId,
        currency,
        date,
        datePrecision.name,
        amount,
        payslipId,
        requiresPayslipLink,
        evidenceOnly,
        observedAmount,
      ]);
}

class IncomeRelationshipDecision {
  const IncomeRelationshipDecision({
    required this.leftFingerprint,
    required this.rightFingerprint,
    required this.relationship,
  });

  final String leftFingerprint;
  final String rightFingerprint;
  final IncomeRelationship relationship;
}

class IncomeEvidenceIssue {
  const IncomeEvidenceIssue(this.problem, this.recordKeys);

  final IncomeEvidenceProblem problem;
  final List<String> recordKeys;
}

class IncomeEvidenceProjection {
  const IncomeEvidenceProjection({
    required this.records,
    required this.sourceRecordedTotals,
    required this.matchedEventSubtotal,
    required this.combinedRecordedTotal,
    required this.issues,
    required this.matchedEvents,
    required this.unresolvedRelationshipCount,
    required this.relationshipPage,
    required this.relationshipPageSize,
    this.ownerMismatchCountsByKind = const {},
  });

  final List<IncomeSourceRecord> records;
  final Map<IncomeSourceKind, int?> sourceRecordedTotals;
  final int? matchedEventSubtotal;
  final int? combinedRecordedTotal;
  final List<IncomeEvidenceIssue> issues;
  final List<IncomeMatchedEvent> matchedEvents;
  final int? unresolvedRelationshipCount;
  final int relationshipPage;
  final int relationshipPageSize;

  /// 本人範囲を確認できず除外した記録の、出典種別ごとの件数。
  /// 種別と件数のみで、記録の ID・金額・日付は含めない。
  final Map<IncomeSourceKind, int> ownerMismatchCountsByKind;

  bool get allowsIncomeDerivedOutput => combinedRecordedTotal != null;
}

class IncomeMatchedEvent {
  const IncomeMatchedEvent({
    required this.recordKeys,
    required this.amount,
    required this.evidence,
  });

  final List<String> recordKeys;
  final int amount;
  final Set<IncomeLinkEvidence> evidence;
}

/// Read-only projection. No monetary/name matching and no persistence.
class AssetIncomeSourceEvidence {
  const AssetIncomeSourceEvidence._();
  static const int _maxSafeInteger = 9007199254740991;

  static IncomeEvidenceProjection project({
    required String ownerId,
    required String currency,
    required List<IncomeSourceRecord> records,
    List<IncomeRelationshipDecision> decisions = const [],
    int relationshipPage = 0,
    int relationshipPageSize = 20,
  }) {
    final page = relationshipPage < 0 ? 0 : relationshipPage;
    final pageSize = relationshipPageSize.clamp(1, 50).toInt();
    if (records.length > 512) {
      final owned = records
          .where((row) => ownerId.isNotEmpty && row.ownerId == ownerId)
          .toList();
      final mismatchCounts = <IncomeSourceKind, int>{};
      for (final row in records) {
        if (ownerId.isEmpty || row.ownerId != ownerId) {
          mismatchCounts[row.kind] = (mismatchCounts[row.kind] ?? 0) + 1;
        }
      }
      return IncomeEvidenceProjection(
        records: List.unmodifiable(owned),
        ownerMismatchCountsByKind: Map.unmodifiable(mismatchCounts),
        sourceRecordedTotals: Map.unmodifiable({
          for (final row in owned) row.kind: null,
        }),
        matchedEventSubtotal: null,
        combinedRecordedTotal: null,
        matchedEvents: const [],
        unresolvedRelationshipCount: null,
        relationshipPage: page,
        relationshipPageSize: pageSize,
        issues: const [
          IncomeEvidenceIssue(IncomeEvidenceProblem.inputLimitExceeded, []),
        ],
      );
    }
    final issues = <IncomeEvidenceIssue>[];
    final mismatchCounts = <IncomeSourceKind, int>{};
    final owned = <IncomeSourceRecord>[];
    final byKey = <String, IncomeSourceRecord>{};
    final totals = <IncomeSourceKind, int?>{};
    final brokenSources = <IncomeSourceKind>{};
    final conflictedKeys = <String>{};
    void issue(IncomeEvidenceProblem problem, [List<String> keys = const []]) {
      issues.add(IncomeEvidenceIssue(problem, List.unmodifiable(keys)));
      if ({
        IncomeEvidenceProblem.sameIdConflict,
        IncomeEvidenceProblem.currencyMismatch,
        IncomeEvidenceProblem.invalidDate,
        IncomeEvidenceProblem.invalidAmount,
        IncomeEvidenceProblem.eventAmountConflict,
        IncomeEvidenceProblem.eventDateConflict,
        IncomeEvidenceProblem.eventDatePrecisionConflict,
        IncomeEvidenceProblem.contradictoryDecision,
      }.contains(problem)) {
        conflictedKeys.addAll(keys);
      }
    }

    for (final row in records) {
      if (ownerId.isEmpty || row.ownerId != ownerId) {
        // Do not disclose another owner's IDs, amounts, dates or source rows.
        // Only the source kind and count are kept, so the UI can say which
        // source needs attention without exposing the record itself.
        mismatchCounts[row.kind] = (mismatchCounts[row.kind] ?? 0) + 1;
        issue(IncomeEvidenceProblem.ownerMismatch);
        continue;
      }
      owned.add(row);
      final key = row.key;
      if (key == null) {
        brokenSources.add(row.kind);
        issue(IncomeEvidenceProblem.missingRecordId);
        continue;
      }
      if (row.currency != currency || currency.isEmpty) {
        brokenSources.add(row.kind);
        issue(IncomeEvidenceProblem.currencyMismatch, [key]);
        continue;
      }
      if (!_validDate(row)) {
        brokenSources.add(row.kind);
        issue(IncomeEvidenceProblem.invalidDate, [key]);
        continue;
      }
      if (row.amount < 0 || row.amount > _maxSafeInteger) {
        brokenSources.add(row.kind);
        issue(IncomeEvidenceProblem.invalidAmount, [key]);
        continue;
      }
      final previous = byKey[key];
      if (previous != null) {
        if (previous.fingerprint != row.fingerprint) {
          brokenSources.add(row.kind);
          issue(IncomeEvidenceProblem.sameIdConflict, [key]);
        }
        continue;
      }
      byKey[key] = row;
      if (row.evidenceOnly) continue;
      totals[row.kind] = (totals[row.kind] ?? 0) + row.amount;
      if (totals[row.kind]! > _maxSafeInteger) {
        brokenSources.add(row.kind);
        issue(IncomeEvidenceProblem.invalidAmount, [key]);
      }
    }
    for (final kind in brokenSources) {
      totals[kind] = null;
    }

    final parent = {for (final key in byKey.keys) key: key};
    final linkEvidence = <String, Set<IncomeLinkEvidence>>{};
    String root(String key) {
      while (parent[key] != key) {
        key = parent[key]!;
      }
      return key;
    }

    bool merge(String left, String right, IncomeLinkEvidence evidence) {
      final a = byKey[left]!;
      final b = byKey[right]!;
      if (a.amount != b.amount) {
        issue(IncomeEvidenceProblem.eventAmountConflict, [left, right]);
        return false;
      }
      if (a.datePrecision != b.datePrecision) {
        issue(IncomeEvidenceProblem.eventDatePrecisionConflict, [left, right]);
        return false;
      }
      final sameDate = a.datePrecision == IncomeDatePrecision.day
          ? a.date == b.date
          : DateTime.parse(a.date).isAtSameMomentAs(DateTime.parse(b.date));
      if (!sameDate) {
        issue(IncomeEvidenceProblem.eventDateConflict, [left, right]);
        return false;
      }
      parent[root(right)] = root(left);
      linkEvidence.putIfAbsent(left, () => {}).add(evidence);
      linkEvidence.putIfAbsent(right, () => {}).add(evidence);
      return true;
    }

    // 既存 FK (payslipId) による自動リンクは、FK を保持する全レコードに
    // 適用する。給与明細から照合サービスが注入した受取済み計画
    // (receivedPlan) も生成元の給与明細への FK を持つため、salaryIncome と
    // 同じ経路で同一イベントとして統合する。金額・日付・精度の一致は
    // merge() が引き続き強制し、不一致は conflict として表面化する
    // (日付・金額の一致からの推測では統合しない)。
    for (final row in byKey.values) {
      final id = row.payslipId;
      if (id == null || id.isEmpty) {
        if (row.requiresPayslipLink) {
          issue(IncomeEvidenceProblem.missingPayslipTarget, [row.key!]);
        }
        continue;
      }
      final target = 'payslip:$id';
      if (target == row.key) continue;
      if (!byKey.containsKey(target)) {
        issue(IncomeEvidenceProblem.missingPayslipTarget, [row.key!]);
      } else {
        merge(target, row.key!, IncomeLinkEvidence.existingPayslipFk);
      }
    }

    final fingerprintRows = {
      for (final row in byKey.values) row.fingerprint: row,
    };
    final distinct = <List<String>>[];
    for (final decision in decisions) {
      final left = fingerprintRows[decision.leftFingerprint];
      final right = fingerprintRows[decision.rightFingerprint];
      if (left == null || right == null || left.key == right.key) {
        issue(IncomeEvidenceProblem.staleDecision);
        continue;
      }
      if (decision.relationship == IncomeRelationship.sameEvent) {
        merge(left.key!, right.key!, IncomeLinkEvidence.sessionConfirmation);
      } else {
        distinct.add([left.key!, right.key!]);
      }
    }
    for (final pair in distinct) {
      if (root(pair[0]) == root(pair[1])) {
        issue(IncomeEvidenceProblem.contradictoryDecision, pair);
      }
    }

    final groups = <String, List<IncomeSourceRecord>>{};
    for (final row in byKey.values) {
      groups.putIfAbsent(root(row.key!), () => []).add(row);
    }
    final groupList = groups.values.toList();
    var unresolvedCount = 0;
    for (var i = 0; i < groupList.length; i++) {
      for (var j = i + 1; j < groupList.length; j++) {
        final left = groupList[i];
        final right = groupList[j];
        // Different rows in the same source remain separate recorded events.
        if (left.any((a) => right.any((b) => a.kind == b.kind))) continue;
        final decidedDistinct = distinct.any(
          (pair) =>
              (root(pair[0]) == root(left.first.key!) &&
                  root(pair[1]) == root(right.first.key!)) ||
              (root(pair[1]) == root(left.first.key!) &&
                  root(pair[0]) == root(right.first.key!)),
        );
        if (!decidedDistinct) {
          final index = unresolvedCount++;
          if (index >= page * pageSize && index < (page + 1) * pageSize) {
            issue(
              IncomeEvidenceProblem.missingRelationship,
              [...left, ...right].map((row) => row.key!).toList(),
            );
          }
        }
      }
    }
    final matched = groupList
        .where(
          (group) =>
              group.any((row) => !row.evidenceOnly) &&
              group.length > 1 &&
              group.every((row) => !conflictedKeys.contains(row.key)),
        )
        .toList();
    var matchedTotal = matched.isEmpty
        ? null
        : matched.fold<int>(0, (sum, group) => sum + group.first.amount);
    var combinedTotal =
        issues.isNotEmpty || unresolvedCount > 0 || byKey.isEmpty
            ? null
            : groupList
                .where((group) => group.any((row) => !row.evidenceOnly))
                .fold<int>(0, (sum, group) => sum + group.first.amount);
    if ((matchedTotal ?? 0) > _maxSafeInteger ||
        (combinedTotal ?? 0) > _maxSafeInteger) {
      issue(IncomeEvidenceProblem.invalidAmount);
      matchedTotal = null;
      combinedTotal = null;
    }
    return IncomeEvidenceProjection(
      records: List.unmodifiable(owned),
      ownerMismatchCountsByKind: Map.unmodifiable(mismatchCounts),
      sourceRecordedTotals: Map.unmodifiable(totals),
      matchedEventSubtotal: matchedTotal,
      combinedRecordedTotal: combinedTotal,
      issues: List.unmodifiable(issues),
      matchedEvents: List.unmodifiable([
        for (final group in matched)
          IncomeMatchedEvent(
            recordKeys: List.unmodifiable(group.map((row) => row.key!)),
            amount: group.first.amount,
            evidence: Set.unmodifiable({
              for (final row in group) ...?linkEvidence[row.key!],
            }),
          ),
      ]),
      unresolvedRelationshipCount: unresolvedCount,
      relationshipPage: page,
      relationshipPageSize: pageSize,
    );
  }

  static bool _validDate(IncomeSourceRecord row) {
    final parsed = DateTime.tryParse(row.date);
    if (parsed == null) return false;
    if (row.datePrecision == IncomeDatePrecision.day) {
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(row.date)) return false;
      return '${parsed.year.toString().padLeft(4, '0')}-'
              '${parsed.month.toString().padLeft(2, '0')}-'
              '${parsed.day.toString().padLeft(2, '0')}' ==
          row.date;
    }
    final parts = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})'
      r'(?:\.\d{1,6})?(Z|[+-]\d{2}:\d{2})$',
    ).firstMatch(row.date);
    if (parts == null) return false;
    final year = int.parse(parts[1]!);
    final month = int.parse(parts[2]!);
    final day = int.parse(parts[3]!);
    final calendar = DateTime.utc(year, month, day);
    if (calendar.year != year ||
        calendar.month != month ||
        calendar.day != day) {
      return false;
    }
    final offset = parts[7]!;
    if (offset != 'Z' &&
        (int.parse(offset.substring(1, 3)) > 23 ||
            int.parse(offset.substring(4, 6)) > 59)) {
      return false;
    }
    return int.parse(parts[4]!) < 24 &&
        int.parse(parts[5]!) < 60 &&
        int.parse(parts[6]!) < 60;
  }
}

/// Screen-only decisions and read generations. No storage or financial commands.
class IncomeEvidenceSession {
  String? _scope;
  int _generation = 0;
  bool ready = false;
  final _decisions = <IncomeRelationshipDecision>[];

  List<IncomeRelationshipDecision> get decisions =>
      List.unmodifiable(_decisions);

  void synchronizeScope(String scope) {
    if (_scope == scope) return;
    _scope = scope;
    _generation++;
    ready = false;
    _decisions.clear();
  }

  int beginRead(String scope) {
    synchronizeScope(scope);
    ready = false;
    return ++_generation;
  }

  bool completeRead(String scope, int generation) {
    if (_scope != scope || generation != _generation) return false;
    ready = true;
    return true;
  }

  bool isCurrent(String scope, int generation) =>
      _scope == scope && generation == _generation;

  void invalidateRead() {
    ready = false;
    _generation++;
  }

  void retainCurrentRecords(List<IncomeSourceRecord> records) {
    final current = records.map((row) => row.fingerprint).toSet();
    _decisions.removeWhere(
      (decision) =>
          !current.contains(decision.leftFingerprint) ||
          !current.contains(decision.rightFingerprint),
    );
  }

  void decide(
    IncomeSourceRecord left,
    IncomeSourceRecord right,
    IncomeRelationship relationship,
  ) {
    if (!ready || left.ownerId != right.ownerId || left.ownerId.isEmpty) return;
    _decisions.removeWhere(
      (decision) =>
          (decision.leftFingerprint == left.fingerprint &&
              decision.rightFingerprint == right.fingerprint) ||
          (decision.leftFingerprint == right.fingerprint &&
              decision.rightFingerprint == left.fingerprint),
    );
    _decisions.add(
      IncomeRelationshipDecision(
        leftFingerprint: left.fingerprint,
        rightFingerprint: right.fingerprint,
        relationship: relationship,
      ),
    );
  }

  void clearDecisions() => _decisions.clear();
}

IncomeEvidenceProjection withholdIncomeEvidence(
  IncomeEvidenceProjection value, {
  IncomeEvidenceProblem reason = IncomeEvidenceProblem.readUnconfirmed,
}) =>
    IncomeEvidenceProjection(
      records: value.records,
      ownerMismatchCountsByKind: value.ownerMismatchCountsByKind,
      sourceRecordedTotals: {
        for (final kind in value.sourceRecordedTotals.keys) kind: null,
      },
      matchedEventSubtotal: null,
      combinedRecordedTotal: null,
      issues: [IncomeEvidenceIssue(reason, const []), ...value.issues],
      matchedEvents: value.matchedEvents,
      unresolvedRelationshipCount: value.unresolvedRelationshipCount,
      relationshipPage: value.relationshipPage,
      relationshipPageSize: value.relationshipPageSize,
    );
