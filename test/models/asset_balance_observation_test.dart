import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_balance_observation.dart';

void main() {
  test('renders UTC and offset timestamps at the same Japan time', () {
    AssetBalanceObservation row(String timestamp) =>
        AssetBalanceObservation.fromRow({
          'id': 1,
          'title': '銀行',
          'amount': -170423,
          'created_at': timestamp,
        });
    expect(row('2026-10-10T17:18:00Z').timestampLabel, '2026-10-11 02:18 JST');
    expect(
      row('2026-10-11T02:18:00+09:00').timestampLabel,
      '2026-10-11 02:18 JST',
    );
    expect(row('2026-10-09T08:39:00Z').timestampLabel, '2026-10-09 17:39 JST');
    expect(row('2026-10-10T17:18:00Z').amount, -170423);
  });

  test('parses available credit and tolerates its absence', () {
    final withCredit = AssetBalanceObservation.fromRow({
      'id': 7,
      'title': 'カードローン',
      'amount': -708794,
      'created_at': '2026-12-14T00:00:00Z',
      'available_credit': 25213,
    });
    expect(withCredit.availableCredit, 25213);
    expect(withCredit.amount, -708794);

    // Rows written before the available_credit column existed (and rows
    // recorded without a credit value) must keep parsing with null.
    final withoutCredit = AssetBalanceObservation.fromRow({
      'id': 8,
      'title': '銀行',
      'amount': 1000,
      'created_at': '2026-12-14T00:00:00Z',
    });
    expect(withoutCredit.availableCredit, isNull);
  });

  test('keeps same-day and equal-value observations ordered by time then id',
      () {
    final rows = [
      for (final pair in [(1, '02:18'), (3, '17:44'), (2, '17:44')])
        AssetBalanceObservation(
          id: pair.$1,
          accountName: '銀行',
          amount: 81234,
          recordedAt: DateTime.parse('2026-10-11T${pair.$2}:00+09:00'),
        ),
    ]..sort(AssetBalanceObservation.newestFirst);
    expect(rows.map((row) => row.id), [3, 2, 1]);
    expect(rows.length, 3);
  });
}
