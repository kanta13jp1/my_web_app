import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/payslip_registration_service.dart';

void main() {
  test('手入力行は入力値だけを使い、未入力の任意項目を推測で埋めない', () {
    final row = PayslipRegistrationService.manualRow(
      ownerId: 'owner-1',
      payDate: '2032-04-01',
      companyName: '',
      netAmount: 410000,
      sourcePdfPath: 'owner-1/manual-entry.pdf',
    );
    expect(row['user_id'], 'owner-1');
    expect(row['pay_date'], '2032-04-01');
    expect(row['company_name'], '');
    expect(row['net_amount'], 410000);
    // 総支給額は列が NOT NULL のため未入力時は 0。収入反映の正は手取り。
    expect(row['gross_amount'], 0);
    expect(row['taxable_amount'], isNull);
    expect(row['social_insurance_total'], isNull);
    expect(row['deductions'], isEmpty);
    expect(row['earnings'], isEmpty);
    expect(row['attendance'], isEmpty);
    expect(row['parsed_by'], 'manual_entry');
    expect(row['confidence'], 1);
    expect(row['raw_text_sha256'], isNull);
    expect(row['review_status'], 'needs_review');
    expect(
      PayslipRegistrationService.conflictTarget,
      'user_id,pay_date,company_name',
    );
  });

  test('手入力行は入力した任意項目をそのまま保持する', () {
    final row = PayslipRegistrationService.manualRow(
      ownerId: 'owner-1',
      payDate: '2032-04-01',
      companyName: 'Fixture Corp',
      netAmount: 410000,
      grossAmount: 500000,
      taxableAmount: 450000,
      socialInsuranceTotal: 80000,
      sourcePdfPath: 'owner-1/20320401_000000-fixture.pdf',
    );
    expect(row['company_name'], 'Fixture Corp');
    expect(row['gross_amount'], 500000);
    expect(row['taxable_amount'], 450000);
    expect(row['social_insurance_total'], 80000);
    expect(row['source_pdf_path'], 'owner-1/20320401_000000-fixture.pdf');
  });
}
