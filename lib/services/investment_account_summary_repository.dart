import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/investment_account_summary.dart';

abstract class InvestmentAccountSummaryRepository {
  const InvestmentAccountSummaryRepository();

  Future<List<InvestmentAccountSummary>> fetchByUser({
    required String userId,
  });

  Future<InvestmentAccountSummary> create({
    required String userId,
    required InvestmentAccountSummaryDraft draft,
  });

  Future<InvestmentAccountSummary> update({
    required String userId,
    required String summaryId,
    required InvestmentAccountSummaryDraft draft,
  });

  Future<void> delete({required String userId, required String summaryId});
}

class SupabaseInvestmentAccountSummaryRepository
    implements InvestmentAccountSummaryRepository {
  SupabaseInvestmentAccountSummaryRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  static const String tableName = 'investment_account_summaries';
  static const int _pageSize = 1000;
  static const String selectColumns =
      'id,user_id,broker_label,cash_jpy,buying_power_jpy,funding_amount_jpy,'
      'funding_day_of_month,next_funding_date,memo,recorded_at,created_at,'
      'updated_at';

  final SupabaseClient _client;

  @override
  Future<List<InvestmentAccountSummary>> fetchByUser({
    required String userId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final summaries = <InvestmentAccountSummary>[];
    var offset = 0;
    while (true) {
      final rows = await _client
          .from(tableName)
          .select(selectColumns)
          .eq('user_id', normalizedUserId)
          .order('broker_label', ascending: true)
          .order('id', ascending: true)
          .range(offset, offset + _pageSize - 1);
      final page = rows as List;
      summaries.addAll(
        page.whereType<Map>().map(
              (row) =>
                  InvestmentAccountSummary.fromMap(row.cast<String, dynamic>()),
            ),
      );
      if (page.length < _pageSize) break;
      offset += page.length;
    }

    return List<InvestmentAccountSummary>.unmodifiable(summaries);
  }

  @override
  Future<InvestmentAccountSummary> create({
    required String userId,
    required InvestmentAccountSummaryDraft draft,
  }) async {
    final row = await _client
        .from(tableName)
        .insert(draft.toInsertMap(userId: userId))
        .select(selectColumns)
        .single();
    return InvestmentAccountSummary.fromMap(row);
  }

  @override
  Future<InvestmentAccountSummary> update({
    required String userId,
    required String summaryId,
    required InvestmentAccountSummaryDraft draft,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedSummaryId = _requiredId(summaryId, 'summaryId');
    final row = await _client
        .from(tableName)
        .update(draft.toUpdateMap())
        .eq('id', normalizedSummaryId)
        .eq('user_id', normalizedUserId)
        .select(selectColumns)
        .maybeSingle();
    if (row == null) {
      throw StateError('Investment account summary not found');
    }
    return InvestmentAccountSummary.fromMap(row);
  }

  @override
  Future<void> delete({
    required String userId,
    required String summaryId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedSummaryId = _requiredId(summaryId, 'summaryId');
    await _client
        .from(tableName)
        .delete()
        .eq('id', normalizedSummaryId)
        .eq('user_id', normalizedUserId);
  }
}

String _requiredId(String value, String name) {
  final normalized = value.trim();
  if (normalized.isEmpty) {
    throw ArgumentError.value(value, name, 'must not be empty');
  }
  return normalized;
}
