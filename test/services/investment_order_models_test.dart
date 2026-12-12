import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/investment_account_summary.dart';
import 'package:my_web_app/models/investment_asset.dart';
import 'package:my_web_app/models/investment_order.dart';

void main() {
  group('InvestmentOrder', () {
    test('parses a stored row and round-trips through a draft', () {
      final order = InvestmentOrder.fromMap(<String, dynamic>{
        'id': 'order-1',
        'user_id': 'user-1',
        'ticker': '1928',
        'display_name': '積水ハウス',
        'side': 'buy',
        'order_kind': 'petit_market',
        'quantity': 1,
        'account_type': 'nisa',
        'status': 'executed',
        'ordered_on': '2026-12-12',
        'execution_date': '2026-12-14',
        'executed_price_jpy': 3000,
        'fee_jpy': 0,
        'note': null,
        'applied_at': null,
        'created_at': '2026-12-12T11:56:00.000Z',
        'updated_at': '2026-12-14T04:00:00.000Z',
      });

      expect(order.accountType, InvestmentAccountType.nisa);
      expect(order.status, InvestmentOrderStatus.executed);
      expect(order.isApplicable, isTrue);

      final map = order.toDraft().toUpdateMap();
      expect(map['ticker'], '1928');
      expect(map['account_type'], 'nisa');
      expect(map['ordered_on'], '2026-12-12');
      expect(map['execution_date'], '2026-12-14');
      expect(map['applied_at'], isNull);
    });

    test('requires an executed price for executed drafts', () {
      final draft = InvestmentOrderDraft(
        ticker: '1928',
        quantity: 1,
        status: InvestmentOrderStatus.executed,
        orderedOn: DateTime(2026, 12, 12),
      );

      expect(() => draft.toUpdateMap(), throwsArgumentError);
    });

    test('rejects applied_at on a non-executed draft', () {
      final draft = InvestmentOrderDraft(
        ticker: '1928',
        quantity: 1,
        orderedOn: DateTime(2026, 12, 12),
        appliedAt: DateTime.utc(2026, 12, 14),
      );

      expect(() => draft.toUpdateMap(), throwsArgumentError);
    });
  });

  group('InvestmentAccountSummary', () {
    test('parses a stored row', () {
      final summary = InvestmentAccountSummary.fromMap(<String, dynamic>{
        'id': 'summary-1',
        'user_id': 'user-1',
        'broker_label': '三菱UFJ eスマート証券',
        'cash_jpy': 25811,
        'buying_power_jpy': 2705,
        'funding_amount_jpy': 10000,
        'funding_day_of_month': 25,
        'next_funding_date': '2026-12-25',
        'memo': '給料日ごとに¥10,000追加',
        'recorded_at': '2026-12-12T11:23:00.000Z',
        'created_at': '2026-12-12T11:23:00.000Z',
        'updated_at': '2026-12-12T11:23:00.000Z',
      });

      expect(summary.cashJpy, 25811);
      expect(summary.buyingPowerJpy, 2705);
      expect(summary.fundingDayOfMonth, 25);
      expect(summary.nextFundingDate, DateTime(2026, 12, 25));
    });

    test('flags snapshots older than 7 days as stale', () {
      final summary = InvestmentAccountSummary(
        id: 'summary-1',
        userId: 'user-1',
        brokerLabel: '三菱UFJ eスマート証券',
        recordedAt: DateTime.utc(2026, 12, 1),
        createdAt: DateTime.utc(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
      );

      expect(summary.isStaleAt(DateTime.utc(2026, 12, 8)), isFalse);
      expect(summary.isStaleAt(DateTime.utc(2026, 12, 9)), isTrue);
    });

    test('omits recorded_at from updates when not provided', () {
      const draft = InvestmentAccountSummaryDraft(brokerLabel: 'broker');
      expect(draft.toUpdateMap().containsKey('recorded_at'), isFalse);

      final withTimestamp = InvestmentAccountSummaryDraft(
        brokerLabel: 'broker',
        recordedAt: DateTime.utc(2026, 12, 12),
      );
      expect(
        withTimestamp.toUpdateMap()['recorded_at'],
        '2026-12-12T00:00:00.000Z',
      );
    });
  });
}
