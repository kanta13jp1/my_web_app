import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_liability_planning_service.dart';

void main() {
  test('既定支払額とau期日経過分で余剰残金が実額見込みと一致する', () {
    final workbook = const AssetLiabilityPlanningService().buildWorkbook(
      latestSnapshot: const <String, double>{
        '現金': 386524,
        'au': -30757,
        'アコムショッピング': -1000000,
        'じぶんローン': -1000000,
        'PayPayカード': -1000000,
        'ファミペイ': -1000000,
        'アコムローン': -1000000,
        'auPayカード': -1000000,
        'ガス代': -4500,
        'モビット': -1000000,
        '三井住友CL': -1000000,
        '横浜銀行': -1000000,
      },
      baseDate: DateTime(2026, 12, 26),
      salaryDay: 25,
      includeDefaultFixedPayments: false,
    );

    // au再引落30,757 + 12/28分110,988 + 01/08分22,000
    // + 01/12分54,500 + 01/15分51,000 = 269,245
    expect(workbook.monthlyUnpaidPaymentTotal, 269245);
    expect(workbook.cashAfterScheduledPayments, 117279);
  });

  test('手入力の支払予定額は既定支払額より優先される', () {
    final workbook = const AssetLiabilityPlanningService().buildWorkbook(
      latestSnapshot: const <String, double>{
        '現金': 100000,
        'auPayカード': -1000000,
      },
      baseDate: DateTime(2026, 12, 26),
      salaryDay: 25,
      includeDefaultFixedPayments: false,
      monthlyPaymentOverrides: const <String, double>{'auPayカード': 12345},
    );

    expect(workbook.monthlyUnpaidPaymentTotal, 12345);
  });
}
