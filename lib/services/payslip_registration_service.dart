import 'package:supabase_flutter/supabase_flutter.dart';

/// 給与明細の登録 (public.payslips への upsert) を担うサービス。
///
/// payslips へ1行登録されると、DB トリガー `payslips_sync_salary_income` が
/// salary_incomes へ `source='payslip_auto'` の行をミラーし、給与照合
/// (AssetSalaryReconciliationService) が受取済み計画を注入するため、
/// 登録はこの upsert だけで完了する。二重管理は作らない。
///
/// 登録した行は `review_status='needs_review'` のままとし、本人確認
/// (着金確認) は既存の給与明細レビュー導線に委ねる。
class PayslipRegistrationService {
  const PayslipRegistrationService();

  /// payslips の一意制約 (user_id, pay_date, company_name)。
  static const String conflictTarget = 'user_id,pay_date,company_name';

  /// 手入力で登録する給与明細の payslips 行を組み立てる純関数。
  ///
  /// 利用者が明細を見て入力した値だけを使う。未入力の任意項目は
  /// null のままとし、推測で埋めない。総支給額だけは列が NOT NULL の
  /// ため未入力時に 0 とする (手取りが収入反映の正であり、総支給額は
  /// 参考値として扱う)。
  static Map<String, Object?> manualRow({
    required String ownerId,
    required String payDate,
    required String companyName,
    required int netAmount,
    int? grossAmount,
    int? taxableAmount,
    int? socialInsuranceTotal,
    required String sourcePdfPath,
  }) {
    return Map<String, Object?>.unmodifiable(<String, Object?>{
      'user_id': ownerId,
      'pay_date': payDate,
      'company_name': companyName,
      'gross_amount': grossAmount ?? 0,
      'net_amount': netAmount,
      'taxable_amount': taxableAmount,
      'social_insurance_total': socialInsuranceTotal,
      'deductions': const <String, Object?>{},
      'earnings': const <String, Object?>{},
      'attendance': const <String, Object?>{},
      'source_pdf_path': sourcePdfPath,
      'parsed_by': 'manual_entry',
      'confidence': 1,
      'raw_text_sha256': null,
      'review_status': 'needs_review',
    });
  }

  /// [payload] を payslips へ upsert する。
  ///
  /// 同一 (user_id, pay_date, company_name) の行があれば上書きし、
  /// 再アップロードや再入力で二重登録にならないようにする。
  Future<void> register(
    SupabaseClient client,
    Map<String, Object?> payload,
  ) async {
    await client
        .from('payslips')
        .upsert(Map<String, dynamic>.from(payload), onConflict: conflictTarget);
  }
}
