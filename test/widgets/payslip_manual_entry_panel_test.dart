import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/widgets/payslip_manual_entry_panel.dart';
import 'package:my_web_app/widgets/payslip_preview_panel.dart';

void main() {
  testWidgets('入力した実額が登録ペイロードになる', (tester) async {
    Map<String, Object?>? captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PayslipManualEntryPanel(
              ownerId: 'fixture-owner',
              sourcePdfPath: 'fixture-owner/manual-entry.pdf',
              onSubmit: (payload) async => captured = payload,
            ),
          ),
        ),
      ),
    );

    Future<void> enter(PayslipPreviewField field, String text) async {
      final input = find.byKey(ValueKey(field));
      await tester.ensureVisible(input);
      await tester.enterText(input, text);
    }

    await enter(PayslipPreviewField.payDate, '2032-04-01');
    await enter(PayslipPreviewField.company, 'Fixture Corp');
    await enter(PayslipPreviewField.gross, '500000');
    await enter(PayslipPreviewField.net, '410000');
    await enter(PayslipPreviewField.taxable, '450000');
    await enter(PayslipPreviewField.insurance, '80000');
    final submit = find.byKey(const ValueKey('payslip-manual-entry-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(captured, isNotNull);
    expect(captured!['user_id'], 'fixture-owner');
    expect(captured!['pay_date'], '2032-04-01');
    expect(captured!['company_name'], 'Fixture Corp');
    expect(captured!['gross_amount'], 500000);
    expect(captured!['net_amount'], 410000);
    expect(captured!['taxable_amount'], 450000);
    expect(captured!['social_insurance_total'], 80000);
    expect(captured!['source_pdf_path'], 'fixture-owner/manual-entry.pdf');
    expect(captured!['parsed_by'], 'manual_entry');
    expect(captured!['review_status'], 'needs_review');
    expect(find.text('登録しました。給与サイクルの収入に反映されます。'), findsOneWidget);
  });

  testWidgets('支給日と手取りが未入力なら登録しない', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PayslipManualEntryPanel(
              ownerId: 'fixture-owner',
              sourcePdfPath: 'fixture-owner/manual-entry.pdf',
              onSubmit: (payload) async => calls++,
            ),
          ),
        ),
      ),
    );
    final submit = find.byKey(const ValueKey('payslip-manual-entry-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('支給日をYYYY-MM-DDで入力してください。'), findsOneWidget);
    expect(find.text('手取り額は1円以上の整数で入力してください。'), findsOneWidget);
  });

  testWidgets('登録が失敗したら再試行できるエラー表示を出す', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PayslipManualEntryPanel(
              ownerId: 'fixture-owner',
              sourcePdfPath: 'fixture-owner/manual-entry.pdf',
              onSubmit: (payload) async {
                attempts++;
                throw StateError('fixture failure');
              },
            ),
          ),
        ),
      ),
    );

    Future<void> enter(PayslipPreviewField field, String text) async {
      final input = find.byKey(ValueKey(field));
      await tester.ensureVisible(input);
      await tester.enterText(input, text);
    }

    await enter(PayslipPreviewField.payDate, '2032-04-01');
    await enter(PayslipPreviewField.net, '410000');
    final submit = find.byKey(const ValueKey('payslip-manual-entry-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.text('登録できませんでした。通信状態を確認して、もう一度お試しください。'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('payslip-manual-entry-submit')),
      findsOneWidget,
    );
  });
}
