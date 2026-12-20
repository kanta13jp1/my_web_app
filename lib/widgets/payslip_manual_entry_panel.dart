import 'package:flutter/material.dart';

import '../services/payslip_registration_service.dart';
import 'payslip_preview_panel.dart';

/// 給与明細の手入力登録パネル。
///
/// 明細PDFの帳票レイアウトによっては、テキスト層に合計ラベルが無く
/// 自動解析で支給日・手取りを取得できない場合がある。その場合でも
/// 利用者が明細の値をそのまま入力して登録できるようにし、登録後は
/// 給与サイクルの収入へ反映される (payslips → salary_incomes の
/// 既存トリガーと給与照合が下流を担う)。
///
/// 入力値は利用者が明細を見て入れた実額だけを使い、推測で補わない。
/// PDFや記載内容を外部AIへ送ることはない。
class PayslipManualEntryPanel extends StatefulWidget {
  const PayslipManualEntryPanel({
    super.key,
    required this.ownerId,
    required this.sourcePdfPath,
    required this.onSubmit,
    this.onCancel,
  });

  final String ownerId;

  /// 紐付けるPDFの保管パス。アップロード済みPDFがある場合はそのパス、
  /// 無い場合は所有者プレフィックス付きの手入力用パスを使う。
  final String sourcePdfPath;

  /// 登録ペイロードで呼ばれる。完了まで待機し、失敗時は例外を投げると
  /// パネル側に再試行可能なエラー表示を出す。
  final Future<void> Function(Map<String, Object?> payload) onSubmit;

  final VoidCallback? onCancel;

  @override
  State<PayslipManualEntryPanel> createState() =>
      _PayslipManualEntryPanelState();
}

class _PayslipManualEntryPanelState extends State<PayslipManualEntryPanel> {
  final _form = GlobalKey<FormState>();
  final _controllers = <PayslipPreviewField, TextEditingController>{
    for (final field in PayslipPreviewField.values)
      field: TextEditingController(),
  };
  bool _submitting = false;
  bool _submitted = false;
  bool _submitFailed = false;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _validate(PayslipPreviewField field, String? raw) {
    final value = (raw ?? '').trim();
    if (field == PayslipPreviewField.company) {
      return null;
    }
    if (field == PayslipPreviewField.payDate) {
      if (value.isEmpty) {
        return '支給日をYYYY-MM-DDで入力してください。';
      }
      return PayslipPreview.validDate(value) ? null : '日付をYYYY-MM-DDで入力してください。';
    }
    if (value.isEmpty) {
      return field == PayslipPreviewField.net
          ? '手取り額は1円以上の整数で入力してください。'
          : null;
    }
    final amount = int.tryParse(value);
    if (!RegExp(r'^\d+$').hasMatch(value) ||
        amount == null ||
        amount > 9007199254740991 ||
        (field == PayslipPreviewField.net && amount == 0)) {
      return field == PayslipPreviewField.net
          ? '手取り額は1円以上の整数で入力してください。'
          : '金額は0円以上の整数で入力してください。';
    }
    return null;
  }

  int? _amount(PayslipPreviewField field) {
    final value = _controllers[field]!.text.trim();
    return value.isEmpty ? null : int.tryParse(value);
  }

  Future<void> _submit() async {
    if (_submitting || _submitted) {
      return;
    }
    if (_form.currentState?.validate() != true) {
      return;
    }
    final payload = PayslipRegistrationService.manualRow(
      ownerId: widget.ownerId,
      payDate: _controllers[PayslipPreviewField.payDate]!.text.trim(),
      companyName: _controllers[PayslipPreviewField.company]!.text.trim(),
      netAmount: _amount(PayslipPreviewField.net)!,
      grossAmount: _amount(PayslipPreviewField.gross),
      taxableAmount: _amount(PayslipPreviewField.taxable),
      socialInsuranceTotal: _amount(PayslipPreviewField.insurance),
      sourcePdfPath: widget.sourcePdfPath,
    );
    setState(() {
      _submitting = true;
      _submitFailed = false;
    });
    try {
      await widget.onSubmit(payload);
      if (mounted) {
        setState(() => _submitted = true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _submitFailed = true);
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '給与明細の手入力登録',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Text(
                'PDFから自動で読み取れなかった明細は、明細の値をそのまま入力して登録できます。登録すると給与サイクルの収入に反映されます。PDFや記載内容を外部AIへ送ることはありません。',
              ),
              if (_submitted)
                const Text('登録しました。給与サイクルの収入に反映されます。'),
              for (final field in PayslipPreviewField.values) ...[
                const SizedBox(height: 8),
                TextFormField(
                  key: ValueKey(field),
                  controller: _controllers[field],
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  enableInteractiveSelection: false,
                  decoration: InputDecoration(
                    labelText: field == PayslipPreviewField.payDate ||
                            field == PayslipPreviewField.net
                        ? '${field.label}（必須）'
                        : field.label,
                  ),
                  validator: (value) => _validate(field, value),
                ),
              ],
              const SizedBox(height: 12),
              if (_submitFailed)
                const Text('登録できませんでした。通信状態を確認して、もう一度お試しください。'),
              Wrap(
                spacing: 8,
                children: [
                  if (!_submitted)
                    FilledButton(
                      key: const ValueKey('payslip-manual-entry-submit'),
                      onPressed: _submitting ? null : _submit,
                      child: Text(_submitting ? '登録しています...' : '給与明細を登録する'),
                    ),
                  if (widget.onCancel != null)
                    TextButton(
                      onPressed: widget.onCancel,
                      child: const Text('閉じる'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
