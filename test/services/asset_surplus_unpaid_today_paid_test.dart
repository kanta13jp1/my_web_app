import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_liability_planning_service.dart';

void main() {
  const planning = AssetLiabilityPlanningService();

  // 2026-12-28 (月) の給料サイクル (salaryDay 25) を前提にする。
  // アコムショッピング (26日 → 12/26土 → 12/28)、じぶんローン・PayPayカード
  // (27日 → 12/27日 → 12/28) は本日支払日。モビット・横浜銀行 (15日) は
  // 翌 2027-01-15 で将来支払日。いずれも手入力無し = 既定支払額で集計される。
  const snapshot = <String, double>{
    '現金': 214484,
    'アコムショッピング': -1000000,
    'じぶんローン': -1000000,
    'PayPayカード': -1000000,
    'モビット': -1000000,
    '横浜銀行': -1000000,
  };

  group('余剰残金の未払い集計 (本日支払日の反映済み行)', () {
    test('本日支払日で paid の行は未払い合計と内訳の両方から除外される', () {
      final workbook = planning.buildWorkbook(
        latestSnapshot: snapshot,
        // 実測スクリーンショット (2026-12-28 11:42 JST) と同じく時刻付き。
        baseDate: DateTime(2026, 12, 28, 11, 42),
        salaryDay: 25,
        includeDefaultFixedPayments: false,
        paidAccountNames: const <String>{
          'アコムショッピング',
          'じぶんローン',
          'PayPayカード',
        },
      );

      // 未払いは将来支払日のモビット31,000 + 横浜銀行10,000 のみ。
      // 修正前は本日反映済みの 68,000 + 15,000 + 16,988 が加算され 140,988。
      expect(workbook.monthlyUnpaidPaymentTotal, 41000);
      expect(workbook.cashAfterScheduledPayments, 214484 - 41000);

      final breakdownNames = workbook.unpaidPaymentBreakdown
          .map((entry) => entry.accountName)
          .toSet();
      expect(breakdownNames, <String>{'モビット', '横浜銀行'});
      expect(
        workbook.unpaidPaymentBreakdown.fold<double>(
          0,
          (sum, entry) => sum + entry.amount,
        ),
        workbook.monthlyUnpaidPaymentTotal,
      );
      for (final entry in workbook.unpaidPaymentBreakdown) {
        expect(entry.paymentDate.isAfter(DateTime(2026, 12, 28)), isTrue);
      }
    });

    test('将来支払日で paid の行は従来どおり未払いに残る', () {
      final workbook = planning.buildWorkbook(
        latestSnapshot: snapshot,
        baseDate: DateTime(2026, 12, 28),
        salaryDay: 25,
        includeDefaultFixedPayments: false,
        // モビットは前サイクルから引き継がれた paid フラグ (支払日 1/15)。
        paidAccountNames: const <String>{'アコムショッピング', 'モビット'},
      );

      // じぶんローン15,000 + PayPayカード16,988 (本日・未チェック)
      // + モビット31,000 (将来・paid) + 横浜銀行10,000 (将来・未チェック)。
      expect(workbook.monthlyUnpaidPaymentTotal, 72988);

      final mobit = workbook.unpaidPaymentBreakdown.where(
        (entry) => entry.accountName == 'モビット',
      );
      expect(mobit, hasLength(1));
      expect(mobit.single.amount, 31000);
      expect(mobit.single.paymentDate, DateTime(2027, 1, 15));
      expect(
        workbook.unpaidPaymentBreakdown
            .map((entry) => entry.accountName)
            .toSet(),
        <String>{'じぶんローン', 'PayPayカード', 'モビット', '横浜銀行'},
      );
    });
  });
}
