import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/services/asset_liability_planning_service.dart';

/// ラウンド3監査 P5: au機器代金（分割）は au 請求に含まれる機器代金の分割で、
/// 独立した引き落としは存在しない。汎用フォールバック (年率12% / 最低支払率3%)
/// の独立した支払予定として扱われると、実在しない ¥4,009 の推定予定と
/// 「支払原資口座が未設定」アラートが生じる (実画面で確認済み)。
void main() {
  group('AssetLiabilityPlanningService P5 au device installment', () {
    const service = AssetLiabilityPlanningService();

    // 実データ相当: au 請求 (機器代金込み) / auPayカード / au機器代金（分割）。
    final snapshot = <String, double>{
      '三井住友銀行神田支店': 10045,
      '財布': 5000,
      'au': -30757,
      'auPayカード': -450399,
      'au機器代金（分割）': -133626,
    };

    AssetLiabilityDebtRow deviceRow(AssetLiabilityWorkbook workbook) {
      return workbook.debtMasterRows
          .firstWhere((row) => row.name == 'au機器代金（分割）');
    }

    test('device installment is included in the auPay card billing', () {
      final workbook = service.buildWorkbook(
        latestSnapshot: snapshot,
        baseDate: DateTime(2026, 12, 9),
      );

      final row = deviceRow(workbook);
      expect(row.includedInBillingAccount, isTrue);
      expect(row.paymentMethod, AssetLiabilityPaymentMethod.includedInCard);
      expect(
        row.billingAccountId,
        AssetLiabilityPlanningService.auPayCardAccountId,
      );
      expect(row.isDirectCashflowTarget, isFalse);
      expect(row.paymentDay, 25);
    });

    test('device installment is not a payment-source-missing row', () {
      final workbook = service.buildWorkbook(
        latestSnapshot: snapshot,
        baseDate: DateTime(2026, 12, 9),
      );

      expect(
        workbook.paymentSourceMissingRows
            .any((row) => row.name == 'au機器代金（分割）'),
        isFalse,
      );
      expect(
        workbook.paymentSourceInvalidRows
            .any((row) => row.name == 'au機器代金（分割）'),
        isFalse,
      );
    });

    test('device installment has no independent estimated payment', () {
      final workbook = service.buildWorkbook(
        latestSnapshot: snapshot,
        baseDate: DateTime(2026, 12, 9),
      );

      final row = deviceRow(workbook);
      // 残高の 3% フォールバック (¥133,626 x 3% ≒ ¥4,009) にならない。
      expect(row.scheduledPaymentAmount, 0);
      expect(row.minimumPaymentEstimate, 0);
      // 年率 12% フォールバックの架空利息も付かない。
      expect(row.annualRate, 0);
      expect(row.monthlyInterestEstimate, 0);
      expect(row.requiresAction, isFalse);
    });

    test('manual payment override still wins for the device installment', () {
      final workbook = service.buildWorkbook(
        latestSnapshot: snapshot,
        baseDate: DateTime(2026, 12, 9),
        monthlyPaymentOverrides: const <String, double>{
          'au機器代金（分割）': 4786,
        },
      );

      final row = deviceRow(workbook);
      expect(row.scheduledPaymentAmount, 4786);
      expect(row.includedInBillingAccount, isTrue);
      expect(
        workbook.paymentSourceMissingRows.any((r) => r.name == 'au機器代金（分割）'),
        isFalse,
      );
    });

    test('au bill classification is unchanged', () {
      final workbook = service.buildWorkbook(
        latestSnapshot: snapshot,
        baseDate: DateTime(2026, 12, 9),
      );

      final au = workbook.debtMasterRows.firstWhere((row) => row.name == 'au');
      expect(au.includedInBillingAccount, isTrue);
      expect(
        au.billingAccountId,
        AssetLiabilityPlanningService.auPayCardAccountId,
      );
      expect(au.scheduledPaymentAmount, 30757);
    });

    test('generic fallback liability keeps its estimate and alert', () {
      final workbook = service.buildWorkbook(
        latestSnapshot: const <String, double>{
          '財布': 5000,
          '不明な借金': -100000,
        },
        baseDate: DateTime(2026, 12, 9),
      );

      final row = workbook.debtMasterRows.firstWhere((r) => r.name == '不明な借金');
      expect(row.includedInBillingAccount, isFalse);
      expect(row.isDirectCashflowTarget, isTrue);
      expect(row.annualRate, 0.12);
      expect(row.scheduledPaymentAmount, 3000);
      expect(
        workbook.paymentSourceMissingRows.any((r) => r.name == '不明な借金'),
        isTrue,
      );
    });
  });
}
