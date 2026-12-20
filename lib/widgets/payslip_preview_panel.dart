import 'package:flutter/material.dart';

enum PayslipPreviewField {
  payDate('支給日'),
  company('会社名'),
  gross('総支給額（円）'),
  net('手取り額（円）'),
  taxable('課税対象額（円）'),
  insurance('社会保険料合計（円）');

  const PayslipPreviewField(this.label);

  final String label;
}

class PayslipPreview {
  const PayslipPreview._(this.values, this.hasWarnings, {this.registrationRow});

  final Map<PayslipPreviewField, String?> values;
  final bool hasWarnings;

  /// 登録に使う検証済みの payslips 行 (サーバー応答の `payslip`)。
  ///
  /// 解析プレビューが成立した応答にだけ付く。登録ペイロードはこの行を
  /// 土台にし、表示用に検証した6項目と利用者の訂正候補だけを上書きする。
  /// 応答に無い値を推測で補うことはしない。
  final Map<String, Object?>? registrationRow;

  bool get canRegister => registrationRow != null;

  /// payslips へ登録するペイロードを返す。
  ///
  /// 土台は [registrationRow]。支給日・手取りなど表示用に検証した6項目を
  /// 解析値で上書きし、さらに空でない [corrections] (訂正候補) を優先する。
  /// 登録不可 (行が無い) の場合は空マップを返す。
  Map<String, Object?> registrationPayload({
    Map<PayslipPreviewField, String> corrections = const {},
  }) {
    final row = registrationRow;
    if (row == null) {
      return const <String, Object?>{};
    }
    final payload = Map<String, Object?>.of(row);
    int? amountOf(PayslipPreviewField field) {
      final text = values[field];
      return text == null ? null : int.tryParse(text);
    }

    payload['pay_date'] = values[PayslipPreviewField.payDate];
    payload['net_amount'] = amountOf(PayslipPreviewField.net);
    payload['gross_amount'] =
        amountOf(PayslipPreviewField.gross) ?? payload['gross_amount'] ?? 0;
    payload['company_name'] = values[PayslipPreviewField.company] ??
        payload['company_name'] ??
        'unknown';
    payload['taxable_amount'] = amountOf(PayslipPreviewField.taxable);
    payload['social_insurance_total'] =
        amountOf(PayslipPreviewField.insurance);
    void applyText(PayslipPreviewField field, String key) {
      final value = corrections[field]?.trim();
      if (value != null && value.isNotEmpty) {
        payload[key] = value;
      }
    }

    void applyAmount(PayslipPreviewField field, String key) {
      final value = corrections[field]?.trim();
      if (value == null || value.isEmpty) {
        return;
      }
      final parsed = int.tryParse(value);
      if (parsed != null) {
        payload[key] = parsed;
      }
    }

    applyText(PayslipPreviewField.payDate, 'pay_date');
    applyText(PayslipPreviewField.company, 'company_name');
    applyAmount(PayslipPreviewField.gross, 'gross_amount');
    applyAmount(PayslipPreviewField.net, 'net_amount');
    applyAmount(PayslipPreviewField.taxable, 'taxable_amount');
    applyAmount(PayslipPreviewField.insurance, 'social_insurance_total');
    return Map<String, Object?>.unmodifiable(payload);
  }

  static bool validDate(String text) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
      return false;
    }
    final date = DateTime.tryParse('${text}T00:00:00Z');
    return date != null && date.toIso8601String().split('T').first == text;
  }

  static String? _yen(Object? value) {
    if (value is! num ||
        !value.isFinite ||
        value < 0 ||
        value > 9007199254740991 ||
        value != value.truncate()) {
      return null;
    }
    return value.toInt().toString();
  }

  static PayslipPreview? fromResponse(
    Object? response, {
    required String owner,
    required String storagePath,
  }) {
    if (response is! Map<Object?, Object?> ||
        response['success'] != true ||
        response['status'] != 'preview_only' ||
        response['persisted'] != false ||
        owner.isEmpty ||
        !storagePath.startsWith('$owner/')) {
      return null;
    }
    final row = response['payslip'];
    final parsed = response['parsed'];
    if (row is! Map<Object?, Object?> ||
        parsed is! Map<Object?, Object?> ||
        row['user_id'] != owner ||
        row['source_pdf_path'] != storagePath ||
        row['review_status'] != 'needs_review') {
      return null;
    }
    final date = parsed['pay_date'];
    final net = _yen(parsed['net_amount']);
    if (date is! String || !validDate(date) || net == null || net == '0') {
      return null;
    }
    final gross = _yen(parsed['gross_amount']);
    final company = parsed['company_name'];
    final warnings = response['warnings'];
    return PayslipPreview._(
      Map.unmodifiable({
        PayslipPreviewField.payDate: date,
        PayslipPreviewField.company: company is String &&
                company.trim().isNotEmpty &&
                company.trim() != 'unknown'
            ? company.trim()
            : null,
        PayslipPreviewField.net: net,
        PayslipPreviewField.gross: gross == '0' ? null : gross,
        PayslipPreviewField.taxable: _yen(parsed['taxable_amount']),
        PayslipPreviewField.insurance: _yen(parsed['social_insurance_total']),
      }),
      warnings is List && warnings.isNotEmpty,
      registrationRow: Map<String, Object?>.unmodifiable({
        for (final entry in row.entries)
          if (entry.key is String) entry.key as String: entry.value,
      }),
    );
  }
}

class PayslipPreviewPanel extends StatefulWidget {
  const PayslipPreviewPanel({
    super.key,
    required this.preview,
    required this.onDismiss,
    this.onRegister,
  });

  final PayslipPreview preview;
  final VoidCallback onDismiss;

  /// 「この内容で登録する」が押されたときに、登録ペイロードで呼ばれる。
  ///
  /// null の場合は登録操作を提供しない (従来表示)。完了まで待機し、
  /// 失敗時は例外を投げるとパネル側に再試行可能なエラー表示を出す。
  final Future<void> Function(Map<String, Object?> payload)? onRegister;

  @override
  State<PayslipPreviewPanel> createState() => _PayslipPreviewPanelState();
}

class _PayslipPreviewPanelState extends State<PayslipPreviewPanel> {
  final _form = GlobalKey<FormState>();
  final _drafts = <PayslipPreviewField, String>{};
  bool _editing = false;
  bool _registering = false;
  bool _registered = false;
  bool _registerFailed = false;

  String? _validate(PayslipPreviewField field, String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty || field == PayslipPreviewField.company) {
      return null;
    }
    if (field == PayslipPreviewField.payDate) {
      return PayslipPreview.validDate(value) ? null : '日付をYYYY-MM-DDで入力してください。';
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

  Future<void> _register() async {
    if (_registering || _registered) {
      return;
    }
    if (_editing) {
      if (_form.currentState?.validate() != true) {
        return;
      }
      setState(() => _editing = false);
    }
    final corrections = <PayslipPreviewField, String>{
      for (final entry in _drafts.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value,
    };
    setState(() {
      _registering = true;
      _registerFailed = false;
    });
    try {
      await widget.onRegister!(
        widget.preview.registrationPayload(corrections: corrections),
      );
      if (mounted) {
        setState(() => _registered = true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _registerFailed = true);
      }
    } finally {
      if (mounted) {
        setState(() => _registering = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canRegister =
        widget.onRegister != null && widget.preview.canRegister;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '給与明細の解析プレビュー',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                _registered
                    ? 'この解析結果は登録済みです。'
                    : 'PDFは保管済みです。今回の解析結果・訂正候補は未登録です。',
              ),
              if (canRegister)
                const Text(
                  '「この内容で登録する」を押すと、解析値（訂正候補を入力した項目は訂正値）で給与明細を登録し、給与サイクルの収入に反映します。閉じると画面内の訂正候補は消え、保管済みのPDFは残ります。',
                )
              else
                const Text(
                  'このプレビューから給与明細を登録し、給与収入へ反映する操作は未提供です。閉じると画面内の訂正候補は消え、保管済みのPDFは残ります。',
                ),
              const Text('主要6項目をPDFと照合してください。支給日はファイル名から補完される場合があります。'),
              if (widget.preview.hasWarnings)
                const Text('解析時に注意事項があります。各項目を原本で確認してください。'),
              for (final field in PayslipPreviewField.values) ...[
                const SizedBox(height: 8),
                Text(
                  '${field.label}　解析値　${widget.preview.values[field] ?? '未読取・要確認'}',
                ),
                if (_editing)
                  TextFormField(
                    key: ValueKey(field),
                    initialValue: _drafts[field],
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    enableInteractiveSelection: false,
                    decoration:
                        InputDecoration(labelText: '${field.label}の訂正候補'),
                    validator: (value) => _validate(field, value),
                    onChanged: (value) => _drafts[field] = value.trim(),
                  )
                else if ((_drafts[field] ?? '').isNotEmpty)
                  Text('訂正候補　${_drafts[field]}'),
              ],
              const SizedBox(height: 12),
              if (_registerFailed)
                const Text('登録できませんでした。通信状態を確認して、もう一度お試しください。'),
              Wrap(
                spacing: 8,
                children: [
                  if (canRegister && !_registered)
                    FilledButton(
                      key: const ValueKey('payslip-preview-register'),
                      onPressed: _registering ? null : _register,
                      child: Text(_registering ? '登録しています...' : 'この内容で登録する'),
                    ),
                  if (!_registered)
                    TextButton(
                      onPressed: () {
                        if (_editing &&
                            _form.currentState?.validate() != true) {
                          return;
                        }
                        setState(() => _editing = !_editing);
                      },
                      child: Text(_editing ? '訂正候補を見直す' : '訂正候補を入力'),
                    ),
                  TextButton(
                    onPressed: widget.onDismiss,
                    child: const Text('入力を破棄して閉じる'),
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
