import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/investment_order.dart';

abstract class InvestmentOrderRepository {
  const InvestmentOrderRepository();

  Future<List<InvestmentOrder>> fetchByUser({required String userId});

  Future<InvestmentOrder> create({
    required String userId,
    required InvestmentOrderDraft draft,
  });

  Future<InvestmentOrder> update({
    required String userId,
    required String orderId,
    required InvestmentOrderDraft draft,
  });

  Future<void> delete({required String userId, required String orderId});
}

class SupabaseInvestmentOrderRepository implements InvestmentOrderRepository {
  SupabaseInvestmentOrderRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  static const String tableName = 'investment_orders';
  static const int _pageSize = 1000;
  static const String selectColumns =
      'id,user_id,ticker,display_name,side,order_kind,quantity,account_type,'
      'status,ordered_on,execution_date,executed_price_jpy,fee_jpy,note,'
      'applied_at,created_at,updated_at';

  final SupabaseClient _client;

  @override
  Future<List<InvestmentOrder>> fetchByUser({required String userId}) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final orders = <InvestmentOrder>[];
    var offset = 0;
    while (true) {
      final rows = await _client
          .from(tableName)
          .select(selectColumns)
          .eq('user_id', normalizedUserId)
          .order('ordered_on', ascending: false)
          .order('id', ascending: true)
          .range(offset, offset + _pageSize - 1);
      final page = rows as List;
      orders.addAll(
        page.whereType<Map>().map(
              (row) => InvestmentOrder.fromMap(row.cast<String, dynamic>()),
            ),
      );
      if (page.length < _pageSize) break;
      offset += page.length;
    }

    return List<InvestmentOrder>.unmodifiable(orders);
  }

  @override
  Future<InvestmentOrder> create({
    required String userId,
    required InvestmentOrderDraft draft,
  }) async {
    final row = await _client
        .from(tableName)
        .insert(draft.toInsertMap(userId: userId))
        .select(selectColumns)
        .single();
    return InvestmentOrder.fromMap(row);
  }

  @override
  Future<InvestmentOrder> update({
    required String userId,
    required String orderId,
    required InvestmentOrderDraft draft,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedOrderId = _requiredId(orderId, 'orderId');
    final row = await _client
        .from(tableName)
        .update(draft.toUpdateMap())
        .eq('id', normalizedOrderId)
        .eq('user_id', normalizedUserId)
        .select(selectColumns)
        .maybeSingle();
    if (row == null) {
      throw StateError('Investment order not found');
    }
    return InvestmentOrder.fromMap(row);
  }

  @override
  Future<void> delete({
    required String userId,
    required String orderId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedOrderId = _requiredId(orderId, 'orderId');
    await _client
        .from(tableName)
        .delete()
        .eq('id', normalizedOrderId)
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
