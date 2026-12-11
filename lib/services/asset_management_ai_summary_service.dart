import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/asset_management_ai_analysis_history.dart';
import '../models/asset_liability_workbook.dart';
import '../models/user_profile.dart';
import 'ai_hub_chat_service.dart';
import 'asset_debt_discipline_monitor.dart';
import 'asset_management_ai_provider_router.dart';
import 'asset_management_insight_service.dart';
import 'asset_payment_calendar_service.dart';
import 'asset_payment_discrepancy_service.dart';
import 'asset_payment_status_summary.dart';

class AssetManagementAiSummaryFeatureFlag {
  static const String dartDefineName = 'ASSET_MANAGEMENT_AI_SUMMARY_ENABLED';

  static const bool enabled = bool.fromEnvironment(
    dartDefineName,
    defaultValue: false,
  );

  const AssetManagementAiSummaryFeatureFlag._();
}

enum AssetManagementAiSummaryStatus { disabled, aiGenerated, fallback }

class AssetManagementAiSummaryResult {
  final AssetManagementAiSummaryStatus status;
  final String text;
  final String source;
  final String? errorMessage;
  final DateTime generatedAt;
  final Map<String, dynamic> payload;
  final Map<String, dynamic>? providerRoute;
  final String? providerChoiceReason;

  /// AIが応答末尾の機械可読ブロックで返した、既知テンプレートと重複しない
  /// 新規改善提案。Issue登録フローへ合流させる。
  final List<AssetManagementDeveloperRequest> aiDeveloperRequests;

  const AssetManagementAiSummaryResult({
    required this.status,
    required this.text,
    required this.source,
    required this.errorMessage,
    required this.generatedAt,
    required this.payload,
    this.providerRoute,
    this.providerChoiceReason,
    this.aiDeveloperRequests = const <AssetManagementDeveloperRequest>[],
  });

  bool get usedExternalAi =>
      status == AssetManagementAiSummaryStatus.aiGenerated;
}

class AssetManagementAiProposalExtraction {
  final String displayText;
  final List<AssetManagementDeveloperRequest> requests;

  const AssetManagementAiProposalExtraction({
    required this.displayText,
    required this.requests,
  });
}

class _AssetManagementAiGroundingException implements Exception {
  final String message;

  const _AssetManagementAiGroundingException(this.message);

  @override
  String toString() => message;
}

class AssetManagementAiSummaryService {
  // GPT-5 の reasoning トークンや Gemini の thinking トークンも
  // この上限 (maxOutputTokens) を消費するため、本文 (約3,000-4,000トークン) に
  // 思考分の余裕を足す。
  //
  // ⚠️ 実際の上限はサーバ側で決まる: ai-hub の `normalizeMaxTokens` が
  // `min(8192, ...)` にクランプするため、ここに 8192 超を書いても本番では
  // 8192 として扱われる (旧実装の 24000 は「思考に20,000確保」と書かれていたが
  // 本番でそうなったことは一度も無い)。誤解を避けるため実効値の 8192 を明示する。
  // 実測の本文は ~3,000-3,500 トークンなので 8192 でも十分な余裕がある。
  // 上限を実際に引き上げたい場合は ai-hub 側の clamp から変更すること。
  static const int _summaryMaxTokens = 8192;

  final bool _aiEnabled;
  final AiHubChatService _chatService;
  final AssetManagementInsightPromptBuilder _promptBuilder;
  final AssetManagementAiProviderRouter _providerRouter;
  final AssetManagementAiProviderUseCase _useCase;
  final DateTime Function() _now;
  final String? _provider;

  AssetManagementAiSummaryService({
    bool aiEnabled = AssetManagementAiSummaryFeatureFlag.enabled,
    AiHubChatService chatService = const AiHubChatService(),
    AssetManagementInsightPromptBuilder promptBuilder =
        const AssetManagementInsightPromptBuilder(),
    AssetManagementAiProviderRouter providerRouter =
        const AssetManagementAiProviderRouter(),
    AssetManagementAiProviderUseCase useCase =
        AssetManagementAiProviderUseCase.summary,
    DateTime Function()? now,
    String? provider,
  })  : _aiEnabled = aiEnabled,
        _chatService = chatService,
        _promptBuilder = promptBuilder,
        _providerRouter = providerRouter,
        _useCase = useCase,
        _now = now ?? DateTime.now,
        _provider = provider;

  bool get aiEnabled => _aiEnabled;

  Future<AssetManagementAiSummaryResult> generateSummary({
    required AssetManagementInsightReport report,
    List<AssetManagementAiAnalysisHistoryEntry> previousAnalyses =
        const <AssetManagementAiAnalysisHistoryEntry>[],
    Map<String, Map<String, dynamic>> existingDeveloperIssuesByTitle =
        const <String, Map<String, dynamic>>{},
  }) async {
    final payload = buildPayload(report);
    final route = _providerRouter.routeFor(
      useCase: _useCase,
      explicitProvider: _provider,
    );
    final fallback = buildDeterministicSummary(report);
    if (!_aiEnabled) {
      return AssetManagementAiSummaryResult(
        status: AssetManagementAiSummaryStatus.disabled,
        text: fallback,
        source: 'deterministic fallback / feature flag off',
        errorMessage: null,
        generatedAt: _now(),
        payload: payload,
        providerRoute: route.toLogPayload(),
        providerChoiceReason: route.providerChoiceReason,
      );
    }

    try {
      final detailedPayload = buildAiDetailedPayload(
        report,
        previousAnalyses: previousAnalyses,
        existingDeveloperIssuesByTitle: existingDeveloperIssuesByTitle,
      );
      final prompt = _buildPrompt(
        report: report,
        payload: detailedPayload,
        previousAnalyses: previousAnalyses,
        existingDeveloperIssuesByTitle: existingDeveloperIssuesByTitle,
      );
      final response = route.routingEnabled
          ? await _sendRoutedSummary(prompt: prompt, route: route)
          : _provider == null || _provider == 'auto'
              ? await _chatService.sendAutoChat(
                  message: prompt,
                  tier: 'performance',
                  maxTokens: _summaryMaxTokens,
                  traceId: 'asset-management-ai-summary',
                  providerChoiceReason: route.providerChoiceReason,
                  routingUseCase: route.useCase.id,
                )
              : await _chatService.sendProviderChat(
                  message: prompt,
                  provider: _provider,
                  maxTokens: _summaryMaxTokens,
                  traceId: 'asset-management-ai-summary',
                  providerChoiceReason: route.providerChoiceReason,
                  routingUseCase: route.useCase.id,
                );
      if (!_containsJapaneseText(response.text)) {
        throw const AiHubChatException('AI要約が日本語ではありませんでした');
      }
      final groundingErrors = _validateGroundedResponse(
        response.text,
        report.workbook,
      );
      if (groundingErrors.isNotEmpty) {
        throw _AssetManagementAiGroundingException(
          'AI要約の確定データ検証に失敗しました: ${groundingErrors.join(' / ')}',
        );
      }
      final proposals = extractAiDeveloperProposals(response.text);
      // LLMの再掲禁止は確率的にしか守られないため、既知テンプレート・
      // 起票済みIssueと同名の提案は決定論的に除外する。
      final knownTitles = <String>{
        for (final request in report.developerRequests) request.title.trim(),
        for (final title in existingDeveloperIssuesByTitle.keys) title.trim(),
      };
      final novelRequests = proposals.requests
          .where((request) => !knownTitles.contains(request.title.trim()))
          .toList(growable: false);
      return AssetManagementAiSummaryResult(
        status: AssetManagementAiSummaryStatus.aiGenerated,
        text: proposals.displayText.trim(),
        source: response.source,
        errorMessage: null,
        generatedAt: _now(),
        payload: payload,
        providerRoute: route.toLogPayload(),
        providerChoiceReason: route.providerChoiceReason,
        aiDeveloperRequests: novelRequests,
      );
    } catch (error) {
      final groundingFailure = error is _AssetManagementAiGroundingException;
      return AssetManagementAiSummaryResult(
        status: AssetManagementAiSummaryStatus.fallback,
        text: fallback,
        source: groundingFailure
            ? 'deterministic fallback / grounding validation failed'
            : 'deterministic fallback / ai-hub failed',
        errorMessage: error.toString(),
        generatedAt: _now(),
        payload: payload,
        providerRoute: route.toLogPayload(),
        providerChoiceReason: route.providerChoiceReason,
      );
    }
  }

  AssetManagementAiSummaryResult buildDisabledResult(
    AssetManagementInsightReport report,
  ) {
    final payload = buildPayload(report);
    return AssetManagementAiSummaryResult(
      status: AssetManagementAiSummaryStatus.disabled,
      text: buildDeterministicSummary(report),
      source: 'deterministic fallback / feature flag off',
      errorMessage: null,
      generatedAt: _now(),
      payload: payload,
    );
  }

  AssetManagementAiSummaryResult buildWaitingForAiResult(
    AssetManagementInsightReport report,
  ) {
    final payload = buildPayload(report);
    return AssetManagementAiSummaryResult(
      status: AssetManagementAiSummaryStatus.fallback,
      text: buildDeterministicSummary(report),
      source: 'deterministic fallback / waiting for ai-hub',
      errorMessage: null,
      generatedAt: _now(),
      payload: payload,
    );
  }

  Map<String, dynamic> buildAiSafePayload(AssetManagementInsightReport report) {
    return buildAiDetailedPayload(report);
  }

  Map<String, dynamic> buildAiDetailedPayload(
    AssetManagementInsightReport report, {
    List<AssetManagementAiAnalysisHistoryEntry> previousAnalyses =
        const <AssetManagementAiAnalysisHistoryEntry>[],
    Map<String, Map<String, dynamic>> existingDeveloperIssuesByTitle =
        const <String, Map<String, dynamic>>{},
  }) {
    final workbook = report.workbook;
    return <String, dynamic>{
      'mode': 'exact_financial_detail_for_concrete_advice',
      'user_profile': _profileToDetailedJson(report.userProfile),
      'workbook': _workbookToDetailedJson(workbook),
      'previous_ai_analyses': _previousAnalysesToJson(previousAnalyses),
      'available_money': <String, dynamic>{
        'today': _availableToJson(report.todayAvailable),
        'week': _availableToJson(report.weekAvailable),
        'month': _availableToJson(report.monthAvailable),
      },
      'action_inventory': <String, dynamic>{
        'total': report.actionItems.length,
        'by_type': _countBy(report.actionItems.map((item) => item.type.name)),
        'by_severity': _countBy(
          report.actionItems.map((item) => item.severity.name),
        ),
        'has_due_dates': report.actionItems.any((item) => item.dueDate != null),
        'has_payment_day_metadata': report.actionItems.any(
          (item) => item.paymentDay != null,
        ),
      },
      'personal_context_signals': _buildPersonalContextSignals(report),
      if (report.dailyTodoDigest != null && !report.dailyTodoDigest!.isEmpty)
        'daily_todo': report.dailyTodoDigest!.toAiJson(),
      'priority_situation_cards': report.actionItems
          .map(
            (item) => _actionToDetailedSituationCard(
              item,
              report.todayAvailable.startDate,
            ),
          )
          .toList(growable: false),
      'emergency_situation_cards': report.emergencyAdvices
          .map(_emergencyAdviceToDetailedSituationCard)
          .toList(growable: false),
      'movement_suggestions': <String, dynamic>{
        'count': report.movementSuggestions.length,
        'items': report.movementSuggestions
            .map(
              (suggestion) => <String, dynamic>{
                'from_account_id': suggestion.fromAccountId,
                'from_account_name': suggestion.fromAccountName,
                'to_account_id': suggestion.toAccountId,
                'to_account_name': suggestion.toAccountName,
                'amount': suggestion.amount,
                'needed_by': suggestion.neededBy?.toIso8601String(),
                'reason': suggestion.reason,
              },
            )
            .toList(growable: false),
      },
      'emergency_advices': <String, dynamic>{
        'count': report.emergencyAdvices.length,
        'by_severity': _countBy(
          report.emergencyAdvices.map((advice) => advice.severity.name),
        ),
        'amount_pressure_bands': _countBy(
          report.emergencyAdvices.map(
            (advice) => _amountPressureBand(advice.amount),
          ),
        ),
      },
      'developer_requests': <String, dynamic>{
        'count': report.developerRequests.length,
        'by_severity': _countBy(
          report.developerRequests.map((request) => request.severity.name),
        ),
        'note': '定型生成の既知提案。already_issued=true は既にGitHub Issue起票済みで、'
            'AIはこれらを繰り返さず未起票の新規提案だけを返す。',
        'items': report.developerRequests.map((request) {
          final existingIssue = _existingIssueSummary(
            existingDeveloperIssuesByTitle[request.title],
          );
          if (existingIssue != null) {
            // 起票済み提案は echo の材料にならないよう本文を渡さない。
            return <String, dynamic>{
              'title': request.title,
              'already_issued': true,
              'existing_github_issue': existingIssue,
              'note': '起票済み。本文・JSONブロックとも再掲禁止。',
            };
          }
          return _developerRequestToJson(request)
            ..['already_issued'] = false
            ..['existing_github_issue'] = null;
        }).toList(growable: false),
        'required_output_contract': const <String>[
          '現状の痛み',
          '根拠データ',
          '変更ファイル',
          '実装手順',
          '受け入れ条件',
          'テスト/確認コマンド',
          'リスク',
        ],
      },
      'implementation_context': <String, dynamic>{
        'count': report.implementationContexts.length,
        'items': report.implementationContexts
            .map(_implementationContextToJson)
            .toList(growable: false),
        'purpose': '開発者向け改善提案を、現実装のソースコード/ドキュメントに基づく具体的な実装タスクへ落とすための入力。',
      },
      'payment_discrepancies': _paymentDiscrepanciesToJson(workbook),
      'discipline_report': _disciplineReportToJson(report.disciplineReport),
      'guardrails': const <String, dynamic>{
        'calculation_owner': 'dart_service',
        'response_language': 'ja-JP',
        'must_respond_in_japanese': true,
        'must_not_use_english_headings': true,
        'external_ai_receives_exact_account_data': true,
        'external_ai_receives_exact_profile_data': true,
        'external_ai_receives_implementation_context': true,
        'external_ai_receives_previous_analysis_history': true,
        'external_ai_may_reference_exact_money_values': true,
        'external_ai_may_reference_account_names': true,
        'external_ai_may_derive_additional_ratios': true,
        'must_use_supplied_financial_details_as_source_of_truth': true,
        'must_not_invent_unknown_profile_fields': true,
        'must_not_recommend_starvation_or_water_only': true,
        'must_prioritize_food_shelter_health_and_contacting_creditors': true,
        'must_not_flag_paid_items_as_overdue_or_unpaid': true,
      },
    };
  }

  Map<String, dynamic> buildPayload(AssetManagementInsightReport report) {
    return <String, dynamic>{
      // Invalidate saved summaries when the response policy changes.
      'response_policy_version': 4,
      'user_profile': _profileToDetailedJson(report.userProfile),
      'workbook': _workbookToDetailedJson(report.workbook),
      // Contract lifecycle is not a debt balance or a confirmed invoice.
      'recurring_contracts': <Map<String, dynamic>>[
        for (final cost in report.workbook.recurringFixedCosts)
          <String, dynamic>{
            'id': cost.id,
            ...cost.toJson(),
            'billing_date': report.workbook.recurringBillingDates[cost.id]
                ?.toIso8601String(),
            'planned_for_cycle':
                report.workbook.recurringBillingDates[cost.id] != null &&
                    cost.appliesToPaymentDate(
                      report.workbook.recurringBillingDates[cost.id]!,
                    ),
            'is_current_debt': false,
          },
      ],
      'available_money': <String, dynamic>{
        'today': _availableToJson(report.todayAvailable),
        'week': _availableToJson(report.weekAvailable),
        'month': _availableToJson(report.monthAvailable),
      },
      'action_items': report.actionItems
          .map(
            (item) => <String, dynamic>{
              'type': item.type.name,
              'severity': item.severity.name,
              'title': item.title,
              'description': item.description,
              'related_account_id': item.relatedAccountId,
              'due_date': item.dueDate?.toIso8601String(),
              'payment_day': item.paymentDay,
              'suggested_action': item.suggestedAction,
            },
          )
          .toList(growable: false),
      'movement_suggestions': report.movementSuggestions
          .map(
            (suggestion) => <String, dynamic>{
              'from_account_id': suggestion.fromAccountId,
              'from_account_name': suggestion.fromAccountName,
              'to_account_id': suggestion.toAccountId,
              'to_account_name': suggestion.toAccountName,
              'amount': suggestion.amount,
              'needed_by': suggestion.neededBy?.toIso8601String(),
              'reason': suggestion.reason,
            },
          )
          .toList(growable: false),
      'emergency_advices': report.emergencyAdvices
          .map(
            (advice) => <String, dynamic>{
              'severity': advice.severity.name,
              'title': advice.title,
              'description': advice.description,
              'suggested_action': advice.suggestedAction,
              'amount': advice.amount,
            },
          )
          .toList(growable: false),
      'developer_requests': report.developerRequests
          .map(_developerRequestToJson)
          .toList(growable: false),
      'implementation_context': report.implementationContexts
          .map(_implementationContextToJson)
          .toList(growable: false),
      'payment_discrepancies': _paymentDiscrepanciesToJson(report.workbook),
      'discipline_report': _disciplineReportToJson(report.disciplineReport),
      'guardrails': const <String, dynamic>{
        'calculation_owner': 'dart_service',
        'external_ai_receives_exact_account_data': true,
        'external_ai_receives_exact_profile_data': true,
        'external_ai_receives_implementation_context': true,
        'external_ai_may_reference_exact_money_values': true,
        'external_ai_may_reference_account_names': true,
        'external_ai_may_derive_additional_ratios': true,
        'must_use_supplied_financial_details_as_source_of_truth': true,
        'must_not_invent_unknown_profile_fields': true,
        'must_not_recommend_starvation_or_water_only': true,
        'must_prioritize_food_shelter_health_and_contacting_creditors': true,
        'must_not_flag_paid_items_as_overdue_or_unpaid': true,
      },
    };
  }

  /// Only current-input results may be displayed, copied, or used for actions.
  /// A late response for an older report remains historical, not current data.
  AssetManagementAiSummaryResult? currentResultFor({
    required AssetManagementInsightReport report,
    required AssetManagementAiSummaryResult? result,
    required String? resultKey,
  }) {
    if (result == null || resultKey != buildRequestFingerprint(report)) {
      return null;
    }
    return result;
  }

  String buildRequestFingerprint(AssetManagementInsightReport report) {
    final canonical = jsonEncode(_fingerprintValue(buildPayload(report)));
    return 'sha256:${sha256.convert(utf8.encode(canonical))}';
  }

  String buildDeterministicSummary(AssetManagementInsightReport report) {
    final critical = report.criticalActions.length;
    final today = _formatYen(report.todayAvailable.availableAmount);
    final week = _formatYen(report.weekAvailable.availableAmount);
    final month = _formatYen(report.monthAvailable.availableAmount);
    // Use the same precomputed priority order and direct-payment predicate as
    // the detailed payload. Never label paid or card-included rows as unpaid.
    final debts = report.workbook.repaymentPriorityRows.take(5).toList();
    final sourceKinds = {
      for (final account in report.workbook.accounts) account.id: account.kind,
    };
    final cardFundedFixedCostIds = {
      for (final row in report.workbook.debtMasterRows)
        if (AssetCalendarDebtInput.fromDebtRow(
          row,
          sourceAccountKindsById: sourceKinds,
        ).isCardFundedFixedCost)
          row.id,
    };
    final unpaid = report.workbook.cashflowRows
        .where(
          (row) =>
              row.isPayment &&
              row.isDirectCashflowTarget &&
              !cardFundedFixedCostIds.contains(row.accountId) &&
              !row.paid &&
              row.paymentAmount > 0,
        )
        .toList();
    final discrepancies = AssetPaymentDiscrepancyService.detectAllForInsight(
      report.workbook,
    );
    final escapeViolations = report.disciplineReport?.revolvingCardViolations
            .where((violation) => violation.hasEscapePlan)
            .toList(growable: false) ??
        const <AssetDebtDisciplineViolation>[];
    String safeName(String name) => name.replaceAll(RegExp(r'[\r\n]+'), ' ');
    final status = critical > 0 ? '緊急の資金繰り項目があります。' : '緊急度の高い資金繰り項目は検出されていません。';
    final emergency = report.emergencyAdvices.isEmpty
        ? '生活費防衛の追加提案は生成されていません。要確認項目の解消を意味するものではありません。'
        : report.emergencyAdvices
            .take(3)
            .map(
              (advice) =>
                  '${advice.title}: ${advice.description} ${advice.suggestedAction}',
            )
            .join(' ');
    return [
      '## 1. 現状',
      '- **$status** 要対応: ${report.actionItems.length}件、緊急: $critical件。',
      '## 2. 使用可能額',
      '- 使用可能額: 本日 $today、今週 $week、今月 $month。',
      '## 3. 負債の確認（優先順上位5件）',
      if (debts.isEmpty) '- 対象となる負債はありません。',
      for (final row in debts)
        '- ${safeName(row.name)}: 残高 ${_formatYen(row.balance.abs())}（支払状況は別途確認）。',
      '## 4. 未払い項目',
      if (unpaid.isEmpty) '- 直接支払う未払い項目はありません。',
      for (final row in unpaid)
        '- ${safeName(row.accountName)}: ${_formatYen(row.paymentAmount)}（${row.paymentDate.month}月${row.paymentDate.day}日予定${row.paymentAmountEstimated ? "・推定" : ""}）。',
      if (report.workbook.billingConfirmationPendingRows.isNotEmpty)
        '- **請求額の確認待ち**: ${report.workbook.billingConfirmationPendingRows.length}件。',
      '## 5. 優先確認',
      if (critical > 0)
        '- 優先確認: ${report.criticalActions.take(3).map((item) => safeName(item.title)).join('、')}。'
      else
        '- 緊急の要対応項目は検出されていません。',
      if (critical > 3) '- ほか${critical - 3}件は下の要対応項目を確認してください。',
      for (final item in discrepancies)
        '- 支払差額確認: ${safeName(item.accountName)} 差額${_formatYen(item.effectiveDifferenceForInsight.abs())}発生、原因確認・補填の必要あり（${AssetPaymentDiscrepancyService.inferReasonHint(item)}）。',
      for (final violation in escapeViolations)
        '- リボ解消目標: ${safeName(violation.accountName)} ${violation.escapeMonths}ヶ月以内に毎月${_formatYen(violation.escapeMonthlyPayment!)}返済（残高${_formatYen(violation.currentBalance)}）。',
      '## 6. 生活費の確保',
      '- $emergency',
      '## 7. 資金移動',
      report.movementSuggestions.isEmpty
          ? '- 現時点で口座移動・出金提案はありません。'
          : '- 口座移動・出金提案を${report.movementSuggestions.length}件確認してください。',
      '## 8. まとめ',
      assetPaymentStatusPrompt(report.workbook).replaceFirst(
        '## 支払い状態別の確定内訳',
        '**支払い状態別の確定内訳**',
      ),
      '- 金額はDartルールで計算済みです。AIは要約のみを行います。',
    ].join('\n');
  }

  String _buildPrompt({
    required AssetManagementInsightReport report,
    required Map<String, dynamic> payload,
    List<AssetManagementAiAnalysisHistoryEntry> previousAnalyses =
        const <AssetManagementAiAnalysisHistoryEntry>[],
    Map<String, Map<String, dynamic>> existingDeveloperIssuesByTitle =
        const <String, Map<String, dynamic>>{},
  }) {
    return [
      _promptBuilder.buildDetailedAdvicePrompt(
        report,
        existingDeveloperIssuesByTitle: existingDeveloperIssuesByTitle,
        includeRowLevelTables: false,
        includeImplementationContext: false,
      ),
      '',
      '## AIに渡す詳細ペイロード',
      jsonEncode(payload),
      '',
      if (previousAnalyses.isNotEmpty) ...[
        '## これまでのAI分析履歴（過去スナップショットの数値のみ・現在の事実ではない）',
        '履歴データは上記の詳細ペイロード内 previous_ai_analyses を参照してください。',
        '',
      ],
      '出力ルール: FlutterのMarkdownプレビューで表示します。必ずGitHub Flavored Markdownで、## 見出し、- 箇条書き、**強調**を使ってください。見出し、箇条書き、ラベル、本文はすべて自然な日本語にし、英語の見出しや英語ラベルは使わないでください。プロフィールの生年月日、性別、職業、年収、住所、学歴、職歴、趣味、飲酒、喫煙、好きな食べ物を生活背景として引用し、口座名、残高、支払日、推定最低支払額、今月支払予定額、年利、月利息、元金返済見込み、負債割合と結びつけて具体的に助言してください。今月未払い合計（monthly_unpaid_payment_total）に言及する際は、AIに渡す詳細ペイロードの unpaid_direct_payments を参照し、各項目の名称・支払日・金額の内訳を箇条書きで具体的に示してください（合計金額だけで終わらせず、何が未払いなのかを明示すること）。金額はDart計算値を正として扱い、追加計算は概算と明記してください。敬意のある具体的な説明にしてください。確認済みの事実・予定・推定・未確認を区別し、未確認事項は確認方法を示してください。生年月日・性格・運勢による財務判断や、趣味・人格への侮辱を禁止します。飢える、水だけで耐える、食事を抜くといった健康を害する提案はしないでください。食費、住居、医療、支払先への連絡、公的・地域の緊急支援を優先してください。',
      '現在データ優先ルール: 唯一の「現在の事実」は「AIに渡す詳細ペイロード」とアクションアイテムだけです。previous_ai_analyses（metrics_snapshot）は過去時点のスナップショットで、現在の事実ではありません。履歴に出てくる金額・使用可能額・未払い・期限超過を、現在のものとして断定・督促してはいけません。現在の使用可能額がプラスなら「不足」「マイナス」と言わず、現在のアクションアイテムや支払日別リスクに無い負債、または paid が true の負債を「期限超過」「未払い」と呼ばないでください。クレジットカードやショッピング枠等の請求に含まれる負債（included_in_billing_account: true、例: auなどauPayカード払いになっているもの）は、親カード（auPAYカード等）でまとめて支払われるため、個別の未払い負債として計上・督促・未払い一覧に記載しないでください。親カードが支払済み（paid: true）であれば、その含まれる負債も支払い処理済みとして扱い、「期限超過」「未払い」として扱ってはいけません。個別の未払い負債・未払い支出として言及するのは直接支払う対象（is_direct_cashflow_target: true かつ paid: false、unpaid_direct_payments に含まれるもの）のみとしてください。支払済み（paid: true）の負債（auPayカードなど）はすでに今月分の引き落とし・支払いが完了しています。支払済みの負債を「未払い」「期限超過」として扱ったり、支払うよう督促してはいけません。「auPayカードは今月分引落済みです」のように支払完了した事実としてのみ言及してください。受取済み（received: true）の給与・収入を「未受取」「期限超過」「未着金」として扱ったり、今日着金しているか確認するよう督促してはいけません。また、予定日が今日より未来の収入について、今日入金・着金を確認するよう指示してはいけません。今月支払うべき額には推定最低支払額ではなく「今月支払予定額（scheduled_payment_amount）」を用い、解約済みサブスク（金額0円または非アクティブ）を「サブスク地獄」「未払支出」と言及してはいけません。Claude（Claude AI SUBSCRIPTION）は一度解約され、現在は月額3,000円の「Claude Pro」に変更済みです。過去の明細履歴にある旧金額（36,418円など）での言及や過大なサブスク負担としての批判は行わず、月額3,000円のProプランとして扱ってください。負債の年利（annual_rate）や負債総額は、過去の記憶ではなく必ずペイロード内の確定値（annual_rate, balance）を採用してください。現在値と履歴が矛盾する場合は必ず現在値を採用してください。「専門窓口（一人で抱えない）」の案内文に出てくる「借入合計」は、通信費など毎月払いの固定費を除いた借入のみの合計であり、負債総額（負債合計・借入総額）とは異なる別の数字です。この「借入合計」の金額を要約中で言い換える際は「借入合計」という言葉のまま使い、「負債総額」「負債合計」「借入総額」と呼び変えないでください。',
      '証拠区分ルール: 残高差分からの新規借入は推定であり、取引明細未照合なら新規借入・誓約違反を断定しないでください。未受取の入金予定は未入金の証拠ではありません。予定日を過ぎても自動的に受取済みとはみなしません。received: false は受取状況の記録が未確認であることとして説明してください。予定と実績の対象期間・金額を照合するよう案内し、受取済みへの変更を断定的に要求しないでください。履歴は前回の記録として日付を示し、月が異なると確認できない限り先月と呼ばないでください。完済目標の月額は返済総額か追加額かを区別し、最低返済額への上乗せを勝手に解釈しないでください。',
      '履歴利用ルール: previous_ai_analyses がある場合は、各 metrics_snapshot（純資産・未払い合計・使用可能額）の数値と今回の現在値を比較し、「前回比 純資産○円」「未払い合計が△円減/増」のように差分（改善点・悪化点・据え置き点）を述べてください。過去の本文や言い回しを引用・再掲するのではなく、必ず今回の現在値を主語にして書いてください。',
      '支払差額ルール: payment_discrepancies に項目がある場合は、各負債について「差額〇〇円発生、原因確認・補填の必要あり」と推定理由を示し、原因確認と補填・修正アクションを具体的に促してください。',
      'リボ解消目標ルール: discipline_report.violations に escape_months・escape_monthly_payment がある項目は、根拠データに基づき「○ヶ月以内に毎月△△円返済」という具体的な解消目標期間と返済額を提示してください。',
      '日々の行動ルール: daily_todo がある場合は、金銭の負債と同じ熱量で「行動の借金」にも言及してください。carried_over（繰り越したタスク）は具体的なタイトルと経過日数を示し、実行可能な次の一歩を提案してください。繰り越しを人格や能力の問題と決めつけないでください。active_streak_days が続いていれば必ず褒め、recent_days のこなした実績を根拠に「この調子」と背中を押してください。today_pending が残っていれば寝る前にやり切るよう促してください。daily_todo が無い、または空のときは行動の借金には触れず、金銭面の助言に集中してください（存在しない実績を捏造しないこと）。',
      '完結性ルール: 途中で切れないよう、各章は最大3〜5個の短い箇条書きに圧縮してください。必ず「8. まとめ」まで書き切り、最後の行を「以上。今日やることは、支払い確認、生活費確保、余剰支出停止。この3点を確認しましょう。」で締めてください。長くなりそうな場合は、負債明細は利息負担の大きい上位5件と合計に絞ってください。',
      '開発者向け改善提案の出力ルール: implementation_context を読んで現状の機能を実際にレビューしてから提案してください。developer_requests は定型生成の既知提案一覧で、already_issued が true のものは既にGitHub Issue起票済みです。本文の「7. 開発者向け改善提案」にも既知提案・起票済み提案やその言い換えを書かないでください。items の title と同一または類似のタイトルは本文にもJSONにも出力禁止です。まだ起票されていない新規の改善提案だけを最大3件返し、新規提案が1件も無い場合は本文には「新規提案なし（既知の提案はすべて起票済みです）」と1行だけ書いてください。各提案は「現状できること（機能レビュー）」「現状の痛み」「根拠データ」「変更ファイル」「実装手順」「受け入れ条件」「テスト/確認コマンド」「リスク」を必ず含め、実装者がそのままGitHub Issueとして着手できる粒度にしてください。現実装にない機能を断言せず、推測は「追加調査」と明記してください。',
      '新規改善提案の機械可読出力ルール: 応答の最後にコードブロックを1つだけ出力してください。コードブロックの開始行は必ず「```json ai-new-proposals」の1行とし、ai-new-proposals を次の行に分けないでください。中身は本文の「7. 開発者向け改善提案」と同じ新規提案を {"title","description","evidence":[],"implementation_steps":[],"acceptance_criteria":[],"source_references":[]} の配列で返し、evidence・implementation_steps・acceptance_criteria・source_references も本文と同じ内容で必ず埋めてください。タイトルは既存Issueと区別できる具体的な日本語にしてください。新規提案がない場合は空配列 [] だけを出力してください。',
    ].join('\n');
  }

  static const String aiProposalsMarker = 'ai-new-proposals';
  static const String aiProposalsFenceHeader = '```json ai-new-proposals';

  /// 応答末尾の機械可読ブロックを取り出し、表示用テキストからは取り除く。
  /// LLMはマーカーをフェンスと同じ行に書かないことがあるため、
  /// 「```json」または「```」の直後にマーカーが続く変形も受け付ける。
  /// ブロックが無い・JSONが壊れている場合は提案なしとして扱う。
  static AssetManagementAiProposalExtraction extractAiDeveloperProposals(
    String text,
  ) {
    final markerIndex = text.lastIndexOf(aiProposalsMarker);
    if (markerIndex < 0) {
      return AssetManagementAiProposalExtraction(
        displayText: text,
        requests: const <AssetManagementDeveloperRequest>[],
      );
    }
    final fenceStart = text.lastIndexOf('```', markerIndex);
    if (fenceStart < 0) {
      return AssetManagementAiProposalExtraction(
        displayText: text,
        requests: const <AssetManagementDeveloperRequest>[],
      );
    }
    final betweenFenceAndMarker =
        text.substring(fenceStart + 3, markerIndex).trim();
    if (betweenFenceAndMarker.isNotEmpty && betweenFenceAndMarker != 'json') {
      // マーカーが本文中の言及で、機械可読ブロックではないケース。
      return AssetManagementAiProposalExtraction(
        displayText: text,
        requests: const <AssetManagementDeveloperRequest>[],
      );
    }
    final bodyStart = markerIndex + aiProposalsMarker.length;
    final closeIndex = text.indexOf('```', bodyStart);
    final rawJson = closeIndex < 0
        ? text.substring(bodyStart)
        : text.substring(bodyStart, closeIndex);
    final blockEnd = closeIndex < 0 ? text.length : closeIndex + 3;
    final displayText =
        (text.substring(0, fenceStart) + text.substring(blockEnd)).trim();
    return AssetManagementAiProposalExtraction(
      displayText: displayText,
      requests: _parseAiProposals(rawJson),
    );
  }

  static List<AssetManagementDeveloperRequest> _parseAiProposals(
    String rawJson,
  ) {
    try {
      final decoded = jsonDecode(rawJson.trim());
      if (decoded is! List) {
        return const <AssetManagementDeveloperRequest>[];
      }
      final requests = <AssetManagementDeveloperRequest>[];
      for (final item in decoded.take(3)) {
        if (item is! Map) {
          continue;
        }
        final title = item['title']?.toString().trim() ?? '';
        final description = item['description']?.toString().trim() ?? '';
        if (title.isEmpty || description.isEmpty) {
          continue;
        }
        requests.add(
          AssetManagementDeveloperRequest(
            title: title,
            description: description,
            severity: AssetManagementInsightSeverity.info,
            evidence: _stringListOf(item['evidence']),
            implementationSteps: _stringListOf(item['implementation_steps']),
            acceptanceCriteria: _stringListOf(item['acceptance_criteria']),
            sourceReferences: _stringListOf(item['source_references']),
          ),
        );
      }
      return requests;
    } catch (_) {
      return const <AssetManagementDeveloperRequest>[];
    }
  }

  static List<String> _stringListOf(Object? source) {
    if (source is! List) {
      return const <String>[];
    }
    final values = <String>[];
    for (final item in source.take(6)) {
      final value = item.toString().trim();
      if (value.isNotEmpty) {
        values.add(value);
      }
    }
    return values;
  }

  Map<String, dynamic>? _existingIssueSummary(Map<String, dynamic>? issue) {
    if (issue == null) {
      return null;
    }
    return <String, dynamic>{
      'number': issue['number'],
      'state': issue['state'],
      'title': issue['title'],
      'html_url': issue['html_url'],
    };
  }

  Future<AiHubChatResponse> _sendRoutedSummary({
    required String prompt,
    required AssetManagementAiProviderRouteDecision route,
  }) async {
    Object? lastError;
    for (final candidate in route.candidates) {
      try {
        return await _chatService.sendProviderChat(
          message: prompt,
          provider: candidate.providerId,
          model: candidate.modelId,
          maxTokens: _summaryMaxTokens,
          traceId: 'asset-management-ai-summary',
          providerChoiceReason: route.providerChoiceReason,
          routingUseCase: route.useCase.id,
        );
      } catch (error) {
        lastError = error;
      }
    }
    throw AiHubChatException(
      lastError == null
          ? route.localFallbackReason
          : '${route.localFallbackReason}: $lastError',
    );
  }

  Map<String, dynamic> _availableToJson(
    AssetManagementAvailableMoneyInsight insight,
  ) {
    return <String, dynamic>{
      'window': insight.window.name,
      'start_date': insight.startDate.toIso8601String(),
      'end_date': insight.endDate.toIso8601String(),
      'cash_like_total': insight.cashLikeTotal,
      'unpaid_payment_total': insight.unpaidPaymentTotal,
      'unreceived_income_total': insight.unreceivedIncomeTotal,
      'minimum_safety_balance': insight.minimumSafetyBalance,
      'available_amount': insight.availableAmount,
      'summary': insight.summary,
    };
  }

  Map<String, dynamic> _workbookToDetailedJson(
    AssetLiabilityWorkbook workbook,
  ) {
    final revolvingBillingAccountIds = <String>{
      for (final row in workbook.currentDebtRows)
        if (row.isRevolving) row.id,
    };
    return <String, dynamic>{
      'base_date': workbook.baseDate.toIso8601String(),
      'totals': <String, dynamic>{
        'cash_like_total': workbook.cashLikeTotal,
        'securities_total': workbook.securitiesTotal,
        'positive_asset_total': workbook.positiveAssetTotal,
        'liability_total': workbook.liabilityTotal,
        'net_worth': workbook.netWorth,
        'monthly_minimum_payment_estimate_total':
            workbook.monthlyMinimumPaymentEstimateTotal,
        'monthly_scheduled_payment_total':
            workbook.monthlyScheduledPaymentTotal,
        'monthly_scheduled_principal_estimate_total':
            workbook.monthlyScheduledPrincipalEstimateTotal,
        'monthly_scheduled_interest_estimate_total':
            workbook.monthlyScheduledInterestEstimateTotal,
        'monthly_actual_payment_total': workbook.monthlyActualPaymentTotal,
        'monthly_payment_difference_total':
            workbook.monthlyPaymentDifferenceTotal,
        'monthly_unpaid_payment_total': workbook.monthlyUnpaidPaymentTotal,
        'monthly_unreceived_income_total':
            workbook.monthlyUnreceivedIncomeTotal,
        'cash_after_minimum_payments': workbook.cashAfterMinimumPayments,
        'cash_after_scheduled_payments': workbook.cashAfterScheduledPayments,
        'debt_to_asset_ratio': workbook.debtToAssetRatio,
        'top_four_debt_share': workbook.topFourDebtShare,
        'manual_payment_count': workbook.manualPaymentCount,
        'estimated_payment_count': workbook.estimatedPaymentCount,
      },
      'debt_control_review': <String, dynamic>{
        'billing_confirmation_pending_count':
            workbook.billingConfirmationPendingRows.length,
        'billing_confirmation_pending_total':
            workbook.billingConfirmationPendingTotal,
        'billing_confirmation_pending_rows': workbook
            .billingConfirmationPendingRows
            .map((row) => row.id)
            .toList(growable: false),
        'payment_source_missing_count':
            workbook.paymentSourceMissingRows.length,
        'payment_source_missing_total': workbook.paymentSourceMissingTotal,
        'payment_source_missing_rows': workbook.paymentSourceMissingRows
            .map((row) => row.id)
            .toList(growable: false),
      },
      // 現在残高の事実だけを渡す。固定費・サブスクの将来予定は
      // cashflow_rows で別途渡し、現在負債への混入を防ぐ。
      'accounts':
          workbook.currentAccounts.map(_accountToJson).toList(growable: false),
      'debt_master_rows': workbook.currentDebtRows
          .map((row) => _debtRowToJson(row, workbook.baseDate))
          .toList(growable: false),
      'scheduled_expense_account_ids':
          workbook.scheduledExpenseAccountIds.toList(growable: false)..sort(),
      // 返済優先順は `debt_master_rows` と同一の行を並べ替えただけなので、
      // 28 フィールドの再シリアライズはやめて「順序」だけを渡す。明細は
      // debt_master_rows を id で引けばよい (プロンプトの重複を削減)。
      'repayment_priority_order': workbook.repaymentPriorityRows
          .map((row) => <String, dynamic>{'id': row.id, 'name': row.name})
          .toList(growable: false),
      'payment_day_risks': workbook.paymentDayRisks
          .map(_paymentDayRiskToJson)
          .toList(growable: false),
      'cashflow_rows':
          workbook.cashflowRows.map(_cashflowRowToJson).toList(growable: false),
      'unpaid_direct_payments': workbook.cashflowRows
          .where(
            (row) => row.isPayment && row.isDirectCashflowTarget && !row.paid,
          )
          .map(
            (row) => <String, dynamic>{
              'name': row.accountName,
              'amount': row.paymentAmount,
              'payment_day': row.paymentDay,
              'payment_date': row.paymentDate.toIso8601String(),
              'source_account_name': row.paymentSourceAccountName,
            },
          )
          .toList(growable: false),
      'income_plans':
          workbook.incomePlans.map(_incomePlanToJson).toList(growable: false),
      'transfer_tasks': workbook.transferTasks
          .map(_transferTaskToJson)
          .toList(growable: false),
      'account_cashflow_summaries': workbook.accountCashflowSummaries
          .map(_accountCashflowSummaryToJson)
          .toList(growable: false),
      'transfer_suggestions': workbook.transferSuggestions
          .map(_transferSuggestionToJson)
          .toList(growable: false),
      'card_billing_review': <String, dynamic>{
        'direct_payment_items': workbook.cardBillingReview.directPaymentItems
            .map(_cardReviewItemToJson)
            .toList(growable: false),
        'card_billing_groups': workbook.cardBillingReview.cardBillingGroups
            .map(
              (group) =>
                  _cardBillingGroupToJson(group, revolvingBillingAccountIds),
            )
            .toList(growable: false),
        'missing_billing_account_items': workbook
            .cardBillingReview.missingBillingAccountItems
            .map(_cardReviewItemToJson)
            .toList(growable: false),
        'needs_review_items': workbook.cardBillingReview.needsReviewItems
            .map(_cardReviewItemToJson)
            .toList(growable: false),
        'double_counting_risk_items': workbook
            .cardBillingReview.doubleCountingRiskItems
            .map(_cardReviewItemToJson)
            .toList(growable: false),
      },
      'card_statement_reconciliation': <String, dynamic>{
        'groups': workbook.cardStatementReconciliation.groups
            .map(_cardStatementReconciliationGroupToJson)
            .toList(growable: false),
        'unmatched_statement_lines': workbook
            .cardStatementReconciliation.unmatchedStatementLines
            .map(_statementLineToJson)
            .toList(growable: false),
        'imported_line_count':
            workbook.cardStatementReconciliation.importedLineCount,
        'imported_line_total':
            workbook.cardStatementReconciliation.importedLineTotal,
        'manual_statement_pending':
            workbook.cardStatementReconciliation.hasManualStatementPending,
        'provisional_detail_count': workbook
            .cardStatementReconciliation.provisionalBillingDetails.length,
        'statement_import_status': <String, dynamic>{
          for (final entry in workbook.statementImportStatuses.entries)
            entry.key: entry.value.toJson(),
        },
      },
      'creditor_contact_tasks': workbook.creditorContactTasks
          .map((task) => task.toJson())
          .toList(growable: false),
      'contact_log_ids': workbook.creditorContactTasks
          .where((task) => task.latestLog != null)
          .map((task) => task.latestLog!.id)
          .toList(growable: false),
    };
  }

  Map<String, dynamic>? _profileToDetailedJson(UserProfile? profile) {
    if (profile == null) {
      return null;
    }
    return <String, dynamic>{
      'user_id': profile.userId,
      'display_name': profile.displayName,
      'bio': profile.bio,
      'location': profile.location,
      'birth_date': profile.birthDate?.toIso8601String(),
      'target_death_age': profile.targetDeathAge,
      'disposable_time_ratio': profile.disposableTimeRatio,
      'gender': profile.gender,
      'occupation': profile.occupation,
      'annual_income': profile.annualIncome,
      'address': profile.address,
      'education': profile.education,
      'career_history': profile.careerHistory,
      'hobbies': profile.hobbies,
      'alcohol_use': profile.alcoholUse,
      'smoking_use': profile.smokingUse,
      'favorite_foods': profile.favoriteFoods,
    };
  }

  Map<String, dynamic> _previousAnalysesToJson(
    List<AssetManagementAiAnalysisHistoryEntry> previousAnalyses,
  ) {
    final usefulAnalyses = previousAnalyses
        .where((entry) => entry.hasSummaryText)
        .take(5)
        .toList(growable: false);
    return <String, dynamic>{
      'count': usefulAnalyses.length,
      'items': usefulAnalyses
          .map((entry) => entry.toPromptContextJson())
          .toList(growable: false),
      'usage_rule': 'items は過去時点の数値スナップショット(metrics_snapshot)のみ。現在の事実ではない。'
          '現在値との差分でトレンド(改善点・悪化点)を述べるためだけに使い、履歴の金額・期限超過・未払いを現在として語らない。',
    };
  }

  Map<String, dynamic> _developerRequestToJson(
    AssetManagementDeveloperRequest request,
  ) {
    return <String, dynamic>{
      'title': request.title,
      'description': request.description,
      'severity': request.severity.name,
      'evidence': request.evidence,
      'implementation_steps': request.implementationSteps,
      'acceptance_criteria': request.acceptanceCriteria,
      'source_references': request.sourceReferences,
    };
  }

  Map<String, dynamic> _implementationContextToJson(
    AssetManagementImplementationContext context,
  ) {
    return <String, dynamic>{
      'kind': context.kind,
      'title': context.title,
      'path': context.path,
      'summary': context.summary,
      'excerpt': context.excerpt,
      'improvement_use': context.improvementUse,
    };
  }

  List<Map<String, dynamic>> _paymentDiscrepanciesToJson(
    AssetLiabilityWorkbook workbook,
  ) {
    return AssetPaymentDiscrepancyService.detectAllForInsight(workbook)
        .map(
          (item) => <String, dynamic>{
            'account_id': item.accountId,
            'account_name': item.accountName,
            'payment_day': item.paymentDay,
            'scheduled_payment_amount': item.scheduledPaymentAmount,
            'minimum_payment_estimate': item.minimumPaymentEstimate,
            'actual_payment_amount': item.actualPaymentAmount,
            'difference_amount': item.differenceAmount,
            'effective_difference_amount': item.effectiveDifferenceForInsight,
            'recorded_reason': item.reason,
            'inferred_reason_hint':
                AssetPaymentDiscrepancyService.inferReasonHint(item),
            'needs_top_up': AssetPaymentDiscrepancyService.needsTopUp(item),
          },
        )
        .toList(growable: false);
  }

  Map<String, dynamic>? _disciplineReportToJson(
    AssetDebtDisciplineReport? discipline,
  ) {
    if (discipline == null) {
      return null;
    }
    return <String, dynamic>{
      'has_violations': discipline.hasViolations,
      'unresolved_violation_count': discipline.unresolvedViolationCount,
      'total_new_borrowing': discipline.totalNewBorrowing,
      'total_carried_over': discipline.totalCarriedOver,
      'violations': discipline.allViolations
          .map(
            (violation) => <String, dynamic>{
              'type': violation.type.name,
              'account_id': violation.accountId,
              'account_name': violation.accountName,
              'amount': violation.amount,
              'current_balance': violation.currentBalance,
              'problem': violation.problem,
              'recommended_action': violation.action,
              'escape_months': violation.escapeMonths,
              'escape_monthly_payment': violation.escapeMonthlyPayment,
              'payoff_in_24_months_payment': violation.payoffIn24MonthsPayment,
              'current_plan_payoff_months': violation.currentPlanPayoffMonths,
              'current_plan_total_interest': violation.currentPlanTotalInterest,
              'escape_plan_label': violation.hasEscapePlan
                  ? '${violation.escapeMonths}ヶ月以内に毎月'
                      '${_formatYen(violation.escapeMonthlyPayment!)}返済'
                  : null,
            },
          )
          .toList(growable: false),
    };
  }

  Map<String, dynamic> _accountToJson(AssetLiabilityAccount account) {
    return <String, dynamic>{
      'id': account.id,
      'name': account.name,
      'kind': account.kind.name,
      'balance': account.balance,
      'payment_day': account.paymentDay,
      'payment_source_account_name': account.paymentSourceAccountName,
      'payment_method': account.paymentMethod.name,
      'payment_method_label': account.paymentMethodLabel,
      'payment_method_setting_source': account.paymentMethodSettingSource.name,
      'billing_account_id': account.billingAccountId,
      'billing_account_name': account.billingAccountName,
      'included_in_billing_account': account.includedInBillingAccount,
      'annual_rate': account.annualRate,
      'minimum_payment_rate': account.minimumPaymentRate,
      'minimum_payment_floor': account.minimumPaymentFloor,
      'full_payment_estimate': account.fullPaymentEstimate,
    };
  }

  Map<String, dynamic> _debtRowToJson(
    AssetLiabilityDebtRow row,
    DateTime baseDate,
  ) {
    return <String, dynamic>{
      'id': row.id,
      'name': row.name,
      'kind': row.kind.name,
      'balance': row.balance,
      'liability_share': row.liabilityShare,
      'payment_day': row.paymentDay,
      'scheduled_payment_date': _paymentDateFor(
        row,
        baseDate,
      )?.toIso8601String(),
      'payment_source_account_id': row.paymentSourceAccountId,
      'payment_source_account_name': row.paymentSourceAccountName,
      'payment_method': row.paymentMethod.name,
      'payment_method_label': row.paymentMethodLabel,
      'payment_method_setting_source': row.paymentMethodSettingSource.name,
      'billing_account_id': row.billingAccountId,
      'billing_account_name': row.billingAccountName,
      'included_in_billing_account': row.includedInBillingAccount,
      'is_direct_cashflow_target': row.isDirectCashflowTarget,
      'annual_rate': row.annualRate,
      'minimum_payment_estimate': row.minimumPaymentEstimate,
      'manual_payment_amount': row.manualPaymentAmount,
      'scheduled_payment_amount': row.scheduledPaymentAmount,
      'actual_payment_amount': row.actualPaymentAmount,
      'payment_difference_amount': row.paymentDifferenceAmount,
      'payment_difference_reason': row.paymentDifferenceReason,
      'monthly_interest_estimate': row.monthlyInterestEstimate,
      'principal_payment_estimate': row.principalPaymentEstimate,
      'balance_after_payment_estimate': row.balanceAfterPaymentEstimate,
      'priority_label': row.priorityLabel,
      'payment_amount_estimated': row.paymentAmountEstimated,
      'paid': row.paid,
      'effective_paid_payment_amount': row.effectivePaidPaymentAmount,
      'late_fee_annual_rate': row.lateFeeAnnualRate,
      'overdue_days': row.overdueDays,
      'estimated_late_fee_amount': row.estimatedLateFeeAmount,
    };
  }

  Map<String, dynamic> _paymentDayRiskToJson(
    AssetLiabilityPaymentDayRisk risk,
  ) {
    return <String, dynamic>{
      'payment_day': risk.paymentDay,
      'payment_date': risk.paymentDate.toIso8601String(),
      'account_names': risk.accountNames,
      'balance_total': risk.balanceTotal,
      'minimum_payment_estimate_total': risk.minimumPaymentEstimateTotal,
      'scheduled_payment_total': risk.scheduledPaymentTotal,
      'manual_payment_total': risk.manualPaymentTotal,
      'interest_estimate_total': risk.interestEstimateTotal,
      'manual_payment_count': risk.manualPaymentCount,
      'estimated_payment_count': risk.estimatedPaymentCount,
      'is_past': risk.isPast,
      'is_today': risk.isToday,
      'is_upcoming': risk.isUpcoming,
      'shortage_amount': risk.shortageAmount,
      'estimated_late_fee_total': risk.estimatedLateFeeTotal,
    };
  }

  Map<String, dynamic> _cashflowRowToJson(AssetLiabilityCashflowRow row) {
    return <String, dynamic>{
      'event_type': row.eventType.name,
      'account_id': row.accountId,
      'account_name': row.accountName,
      'payment_day': row.paymentDay,
      'payment_date': row.paymentDate.toIso8601String(),
      'payment_source_account_id': row.paymentSourceAccountId,
      'payment_source_account_name': row.paymentSourceAccountName,
      'destination_account_id': row.destinationAccountId,
      'destination_account_name': row.destinationAccountName,
      'payment_method': row.paymentMethod.name,
      'payment_method_label': row.paymentMethodLabel,
      'payment_method_setting_source': row.paymentMethodSettingSource.name,
      'billing_account_id': row.billingAccountId,
      'billing_account_name': row.billingAccountName,
      'included_in_billing_account': row.includedInBillingAccount,
      'payment_amount': row.paymentAmount,
      'actual_payment_amount': row.actualPaymentAmount,
      'payment_difference_amount': row.paymentDifferenceAmount,
      'payment_difference_reason': row.paymentDifferenceReason,
      'payment_amount_estimated': row.paymentAmountEstimated,
      'paid': row.paid,
      'received': row.received,
      'overdue': row.overdue,
      'cash_before_payment': row.cashBeforePayment,
      'cash_after_payment': row.cashAfterPayment,
      'risk_level': row.riskLevel.name,
      'is_direct_cashflow_target': row.isDirectCashflowTarget,
    };
  }

  Map<String, dynamic> _incomePlanToJson(AssetLiabilityIncomePlan plan) {
    return <String, dynamic>{
      'id': plan.id,
      'date': plan.date.toIso8601String(),
      'name': plan.name,
      'amount': plan.amount,
      'destination_account_id': plan.destinationAccountId,
      'destination_account_name': plan.destinationAccountName,
      'received': plan.received,
    };
  }

  Map<String, dynamic> _transferTaskToJson(AssetLiabilityTransferTask task) {
    return <String, dynamic>{
      'id': task.id,
      'from_account_id': task.fromAccountId,
      'from_account_name': task.fromAccountName,
      'to_account_id': task.toAccountId,
      'to_account_name': task.toAccountName,
      'amount': task.amount,
      'due_date': task.dueDate?.toIso8601String(),
      'completed': task.completed,
      'completed_at': task.completedAt?.toIso8601String(),
      'completion_memo': task.completionMemo,
      'canceled': task.canceled,
      'canceled_at': task.canceledAt?.toIso8601String(),
      'cancellation_reason': task.cancellationReason,
    };
  }

  Map<String, dynamic> _accountCashflowSummaryToJson(
    AssetLiabilityAccountCashflowSummary summary,
  ) {
    return <String, dynamic>{
      'account_id': summary.accountId,
      'account_name': summary.accountName,
      'current_balance': summary.currentBalance,
      'upcoming_payments': summary.upcomingPayments,
      'upcoming_income': summary.upcomingIncome,
      'pending_transfer_in': summary.pendingTransferIn,
      'pending_transfer_out': summary.pendingTransferOut,
      'projected_balance': summary.projectedBalance,
      'risk_level': summary.riskLevel.name,
      'is_short': summary.isShort,
      'shortfall': summary.shortfall,
    };
  }

  Map<String, dynamic> _transferSuggestionToJson(
    AssetLiabilityTransferSuggestion suggestion,
  ) {
    return <String, dynamic>{
      'from_account_id': suggestion.fromAccountId,
      'from_account_name': suggestion.fromAccountName,
      'to_account_id': suggestion.toAccountId,
      'to_account_name': suggestion.toAccountName,
      'amount': suggestion.amount,
      'needed_by': suggestion.neededBy?.toIso8601String(),
    };
  }

  Map<String, dynamic> _cardReviewItemToJson(
    AssetLiabilityCardBillingReviewItem item,
  ) {
    return <String, dynamic>{
      'account_id': item.accountId,
      'account_name': item.accountName,
      'amount': item.amount,
      'payment_day': item.paymentDay,
      'payment_method': item.paymentMethod.name,
      'payment_method_label': item.paymentMethodLabel,
      'payment_method_setting_source': item.paymentMethodSettingSource.name,
      'billing_account_id': item.billingAccountId,
      'billing_account_name': item.billingAccountName,
      'included_in_billing_account': item.includedInBillingAccount,
      'direct_cashflow_target': item.directCashflowTarget,
      'alerts': item.alerts,
      'needs_review': item.needsReview,
    };
  }

  Map<String, dynamic> _cardBillingGroupToJson(
    AssetLiabilityCardBillingGroup group,
    Set<String> revolvingBillingAccountIds,
  ) {
    final json = <String, dynamic>{
      'billing_account_id': group.billingAccountId,
      'billing_account_name': group.billingAccountName,
      'total_amount': group.totalAmount,
      'items': group.items.map(_cardReviewItemToJson).toList(growable: false),
    };
    if (revolvingBillingAccountIds.contains(group.billingAccountId)) {
      // リボ払いカードに紐づけた負債合計は「リボ残高に含まれる紐づけ負債」であり、
      // その月の請求額(リボ確定額)ではない。AI が請求額と比較して不一致と誤指摘
      // しないよう明示する。
      json['is_revolving_card'] = true;
      json['note'] = 'このカードはリボ払い。下記内訳はリボ残高に含まれる紐づけ負債で、'
          '今月の請求額(リボ確定額)ではない。請求額と比較して不一致と判断しないこと。';
    }
    return json;
  }

  Map<String, dynamic> _cardStatementReconciliationGroupToJson(
    AssetLiabilityCardStatementReconciliationGroup group,
  ) {
    final revolving = group.revolvingBilling;
    if (revolving != null) {
      // リボ払い: 25日の返済予定は最低返済額 + 当月新規利用額。
      // 既存残高は一括返済せず、最低返済額で圧縮する。
      return <String, dynamic>{
        'billing_account_id': group.billingAccountId,
        'billing_account_name': group.billingAccountName,
        'billed_amount': group.billedAmount,
        'is_revolving': true,
        'has_statement_lines': group.hasStatementLines,
        'needs_review': group.needsReview,
        'alerts': group.alerts,
        'reconciliation_status': 'ok_revolving_no_action_needed',
        'revolving_billing': <String, dynamic>{
          'monthly_amount': revolving.monthlyAmount,
          'new_usage_amount': revolving.newUsageAmount,
          'existing_balance_amount': revolving.existingBalanceAmount,
          'payment_day': revolving.paymentDay,
          'balance': revolving.balance,
          'billed_amount': revolving.billedAmount,
        },
        'statement_context': <String, dynamic>{
          'new_usage_this_month_total': group.statementLineTotal,
          'debts_routed_to_card_total': group.configuredDetailTotal,
          'note': '取込明細合計は新規利用額として25日の返済予定へ全額上乗せする。'
              '紐づけ負債合計は参考値で、既存残高の一括返済額ではない。',
        },
        'reconciliation_note': 'リボ払いカード。25日の返済予定=最低返済額+当月新規利用額。'
            '既存残高は一括返済せず最低返済額で圧縮し、新規利用分だけを同月に全額返す。',
        'configured_items': group.configuredItems
            .map(_cardReviewItemToJson)
            .toList(growable: false),
        'statement_lines': group.statementLines
            .map(_statementLineToJson)
            .toList(growable: false),
      };
    }
    return <String, dynamic>{
      'billing_account_id': group.billingAccountId,
      'billing_account_name': group.billingAccountName,
      'billed_amount': group.billedAmount,
      'configured_detail_total': group.configuredDetailTotal,
      'statement_line_total': group.statementLineTotal,
      'configured_difference': group.configuredDifference,
      'statement_difference': group.statementDifference,
      'has_statement_lines': group.hasStatementLines,
      'needs_review': group.needsReview,
      'alerts': group.alerts,
      'is_revolving': false,
      'configured_items': group.configuredItems
          .map(_cardReviewItemToJson)
          .toList(growable: false),
      'statement_lines': group.statementLines
          .map(_statementLineToJson)
          .toList(growable: false),
    };
  }

  Map<String, dynamic> _statementLineToJson(
    AssetLiabilityCardStatementLine line,
  ) {
    return <String, dynamic>{
      'id': line.id,
      'billing_account_id': line.billingAccountId,
      'billing_account_name': line.billingAccountName,
      'posted_at': line.postedAt?.toIso8601String(),
      'description': line.description,
      'amount': line.amount,
    };
  }

  Map<String, int> _countBy(Iterable<String> values) {
    final counts = <String, int>{};
    for (final value in values) {
      counts[value] = (counts[value] ?? 0) + 1;
    }
    return counts;
  }

  Map<String, dynamic> _buildPersonalContextSignals(
    AssetManagementInsightReport report,
  ) {
    return <String, dynamic>{
      'overall_pressure': _overallPressure(report),
      'worst_available_window': _worstAvailableWindow(report).window.name,
      'has_overdue_or_shortage': report.actionItems.any(
        (item) =>
            item.type == AssetManagementInsightActionType.overduePayment ||
            item.type == AssetManagementInsightActionType.cashShortageRisk ||
            item.type ==
                AssetManagementInsightActionType.emergencyLivingExpense,
      ),
      'has_uncertain_debt_inputs': report.actionItems.any(
        (item) =>
            item.type == AssetManagementInsightActionType.missingInput ||
            item.type == AssetManagementInsightActionType.missingAnnualRate ||
            item.type == AssetManagementInsightActionType.missingPaymentDay ||
            item.type == AssetManagementInsightActionType.missingPaymentSource,
      ),
      'has_card_billing_review': report.actionItems.any(
        (item) =>
            item.type ==
                AssetManagementInsightActionType.cardBillingConfiguration ||
            item.type == AssetManagementInsightActionType.doubleCountingRisk,
      ),
      'has_debt_spiral': report.actionItems.any(
        (item) =>
            item.type == AssetManagementInsightActionType.debtSpiralWarning,
      ),
      'has_cash_movement_candidate': report.movementSuggestions.isNotEmpty,
      'advice_focus': _adviceFocus(report),
    };
  }

  Map<String, dynamic> _actionToDetailedSituationCard(
    AssetManagementInsightActionItem item,
    DateTime baseDate,
  ) {
    return <String, dynamic>{
      'severity': item.severity.name,
      'type': item.type.name,
      'situation': _actionTypeLabel(item.type),
      'due_timing': _dueTimingBand(item.dueDate, baseDate),
      'payment_day_known': item.paymentDay != null,
      'recommended_next_step': item.suggestedAction,
    };
  }

  Map<String, dynamic> _emergencyAdviceToDetailedSituationCard(
    AssetManagementEmergencyAdvice advice,
  ) {
    return <String, dynamic>{
      'severity': advice.severity.name,
      'situation': advice.title,
      'amount_pressure': _amountPressureBand(advice.amount),
      'recommended_next_step': advice.suggestedAction,
    };
  }

  AssetManagementAvailableMoneyInsight _worstAvailableWindow(
    AssetManagementInsightReport report,
  ) {
    final windows = <AssetManagementAvailableMoneyInsight>[
      report.todayAvailable,
      report.weekAvailable,
      report.monthAvailable,
    ]..sort((a, b) => a.availableAmount.compareTo(b.availableAmount));
    return windows.first;
  }

  String _overallPressure(AssetManagementInsightReport report) {
    if (report.criticalActions.isNotEmpty ||
        _worstAvailableWindow(report).availableAmount < 0) {
      return 'critical_cashflow_pressure';
    }
    if (report.actionItems.any(
      (item) => item.severity == AssetManagementInsightSeverity.warning,
    )) {
      return 'needs_review_this_cycle';
    }
    return 'stable_with_monitoring';
  }

  String _adviceFocus(AssetManagementInsightReport report) {
    if (report.emergencyAdvices.isNotEmpty) {
      return 'protect_living_expenses_before_payments';
    }
    if (report.movementSuggestions.isNotEmpty) {
      return 'move_cash_before_due_dates';
    }
    if (report.actionItems.any(
      (item) => item.type == AssetManagementInsightActionType.debtSpiralWarning,
    )) {
      return 'escape_debt_spiral';
    }
    if (report.actionItems.any(
      (item) =>
          item.type == AssetManagementInsightActionType.missingAnnualRate ||
          item.type == AssetManagementInsightActionType.missingInput,
    )) {
      return 'fix_uncertain_debt_inputs';
    }
    if (report.actionItems.any(
      (item) =>
          item.type ==
              AssetManagementInsightActionType.cardBillingConfiguration ||
          item.type == AssetManagementInsightActionType.doubleCountingRisk,
    )) {
      return 'clean_card_billing_rules';
    }
    return 'keep_current_pace';
  }

  String _dueTimingBand(DateTime? dueDate, DateTime baseDate) {
    if (dueDate == null) return 'unknown';
    final today = DateTime(baseDate.year, baseDate.month, baseDate.day);
    final due = DateTime(dueDate.year, dueDate.month, dueDate.day);
    final days = due.difference(today).inDays;
    if (days < 0) return 'overdue';
    if (days == 0) return 'today';
    if (days <= 3) return 'within_3_days';
    if (days <= 7) return 'within_7_days';
    if (due.year == today.year && due.month == today.month) {
      return 'later_this_month';
    }
    return 'future';
  }

  DateTime? _paymentDateFor(AssetLiabilityDebtRow row, DateTime baseDate) {
    if (row.paymentDay == null) return null;
    final lastDay = DateTime(baseDate.year, baseDate.month + 1, 0).day;
    return DateTime(
      baseDate.year,
      baseDate.month,
      row.paymentDay!.clamp(1, lastDay),
    );
  }

  String _actionTypeLabel(AssetManagementInsightActionType type) {
    return switch (type) {
      AssetManagementInsightActionType.missingInput => '請求額の未確定',
      AssetManagementInsightActionType.missingPaymentDay => '支払日の未設定',
      AssetManagementInsightActionType.missingAnnualRate => '金利情報の未設定',
      AssetManagementInsightActionType.missingPaymentSource => '支払原資口座の未設定',
      AssetManagementInsightActionType.overduePayment => '期限超過の未払い',
      AssetManagementInsightActionType.upcomingPayment => '近い支払期限',
      AssetManagementInsightActionType.cashShortageRisk => '支払後の資金ショート',
      AssetManagementInsightActionType.emergencyLivingExpense => '生活費の不足',
      AssetManagementInsightActionType.cardBillingConfiguration => 'カード請求設定の確認',
      AssetManagementInsightActionType.doubleCountingRisk => '二重計上リスク',
      AssetManagementInsightActionType.accountShortfallRisk => '口座別見込み残高の不足',
      AssetManagementInsightActionType.debtSpiralWarning => '利息スパイラル警告',
      AssetManagementInsightActionType.overdueIncome => '期限超過の未着金収入',
      AssetManagementInsightActionType.subscriptionExcess => 'サブスク過多の整理',
      AssetManagementInsightActionType.paymentDiscrepancy => '支払差額・未払いの穴確認',
      AssetManagementInsightActionType.transferConflict => '逆方向資金移動の衝突',
    };
  }

  String _amountPressureBand(double? amount) {
    if (amount == null) return 'not_applicable';
    final absolute = amount.abs();
    if (absolute == 0) return 'none';
    if (absolute < 10000) return 'low';
    if (absolute < 100000) return 'medium';
    return 'high';
  }

  dynamic _fingerprintValue(dynamic value) {
    if (value is Map) {
      final normalized = <String, dynamic>{};
      for (final entry in value.entries) {
        normalized[entry.key.toString()] = _fingerprintValue(entry.value);
      }
      return normalized;
    }
    if (value is Iterable) {
      return value.map(_fingerprintValue).toList(growable: false);
    }
    if (value is String) {
      return _fingerprintString(value);
    }
    return value;
  }

  String _fingerprintString(String value) {
    if (!value.contains('T')) {
      return value;
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null) {
      return value;
    }
    return _dateKey(parsed);
  }

  String _dateKey(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)}';
  }

  String _formatYen(double amount) {
    final sign = amount < 0 ? '-' : '';
    final digits = amount.abs().round().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i += 1) {
      final remaining = digits.length - i;
      buffer.write(digits[i]);
      if (remaining > 1 && remaining % 3 == 1) {
        buffer.write(',');
      }
    }
    return '$sign$buffer円';
  }

  List<String> _validateGroundedResponse(
    String rawText,
    AssetLiabilityWorkbook workbook,
  ) {
    final text = rawText.replaceAll(RegExp(r'[*_`#\\]'), '');
    final errors = <String>[];
    // Defense in depth for representative abusive responses, not a complete
    // semantic classifier. Keep financial validation below unchanged.
    if (RegExp(
      r'馬鹿|バカ|自己管理の甘さ|金銭感覚の麻痺|笑えないジョーク|鋼の星|孤高の職人',
    ).hasMatch(text)) {
      errors.add('人格攻撃・根拠のない人格評価を含むため表示を見送りました');
    }

    void validateAmount(
      String label,
      double expected, {
      bool compareAbsolute = false,
    }) {
      String? line;
      for (final candidate in text.split(RegExp(r'[\r\n]+'))) {
        if (candidate.contains(label)) {
          line = candidate;
          break;
        }
      }
      if (line == null) return;
      final labelIndex = line.indexOf(label);
      final valueText = line.substring(labelIndex + label.length);
      final match = RegExp(r'[-−]?\s*[0-9][0-9,]*\s*円').firstMatch(valueText);
      if (match == null) return;
      final parsed = _parseYen(match.group(0)!);
      if (parsed == null) return;
      final actual = compareAbsolute ? parsed.abs() : parsed;
      final target = compareAbsolute ? expected.abs() : expected;
      if ((actual - target).abs() <= 1) return;
      errors.add('$labelが確定値と不一致');
    }

    validateAmount('純資産', workbook.netWorth);
    validateAmount('負債合計', workbook.liabilityTotal, compareAbsolute: true);
    validateAmount('負債総額', workbook.liabilityTotal, compareAbsolute: true);
    validateAmount('借入総額', workbook.liabilityTotal, compareAbsolute: true);
    validateAmount('資産合計', workbook.positiveAssetTotal);
    validateAmount('現金同等資産', workbook.cashLikeTotal);
    validateAmount('今月支払予定合計', workbook.monthlyScheduledPaymentTotal);
    validateAmount('今月未払い合計', workbook.monthlyUnpaidPaymentTotal);

    final paymentGroups = assetPaymentStatusGroups(workbook);
    final paymentSegments = text.split(RegExp(r'[\r\n。]+'));
    for (final entry in paymentGroups.entries) {
      final expectedTotal = entry.value
          .fold<double>(
            0,
            (sum, row) => sum + row.paymentAmount,
          )
          .round();
      for (final segment in paymentSegments) {
        if (!segment.contains(entry.key)) continue;
        if (RegExp(r'期限超過(?:では|で|は)(?:ない|ありません)|期限超過に含め(?:ない|ません)')
            .hasMatch(segment)) {
          continue;
        }
        final count = RegExp(r'([0-9]+)件').firstMatch(segment);
        if (count != null && int.parse(count.group(1)!) != entry.value.length) {
          errors.add('${entry.key}の件数が確定内訳と不一致');
        }
        final total =
            RegExp(r'合計[^0-9]{0,12}([0-9][0-9,]*)\s*円').firstMatch(segment);
        if (total != null && _parseYen('${total.group(1)}円') != expectedTotal) {
          errors.add('${entry.key}の合計が確定内訳と不一致');
        }
      }
    }
    for (final row in paymentGroups['本日期日']!) {
      for (final segment in paymentSegments) {
        if (segment.contains(row.accountName) &&
            segment.contains('期限超過') &&
            !RegExp(r'期限超過(?:では|で|は)(?:ない|ありません)|期限超過に含め(?:ない|ません)')
                .hasMatch(segment)) {
          errors.add('${row.accountName}は本日期日で期限超過ではありません');
        }
      }
    }

    const unpaidLanguage = <String>[
      '未払い',
      '期限超過',
      '滞納',
      '延滞',
      '支払わないと',
      'すぐに払',
      '払うべき',
    ];
    // 文単位(句点/改行)で区切ってから判定する。320文字の生の前方窓だと、
    // 支払済みの負債の直後に別の未払い負債が箇条書きで続くだけで
    // 誤検出していたため、判定範囲をその負債自身の文に限定する。
    final segments = text.split(RegExp(r'[\r\n。]+'));
    final allDebtNames = workbook.currentDebtRows.map((r) => r.name).toSet();

    for (final row in workbook.currentDebtRows.where(
      (row) => row.annualRate > 0,
    )) {
      final postfixRatePattern = RegExp(
        r'^(.*?)(?:年利|金利)[^0-9]{0,12}([0-9]+(?:\.[0-9]+)?)\s*%',
      );
      final prefixRatePattern = RegExp(
        r'(?:年利|金利)[^0-9]{0,12}([0-9]+(?:\.[0-9]+)?)\s*%([^。、;；\r\n]{0,20})$',
      );
      final clauseBoundaryPattern = RegExp(r'[。、;；\r\n]');
      final predicateParticlePattern = RegExp(r'(?:で(?!ある)|[はがをにとより])');
      final namePattern = RegExp(RegExp.escape(row.name));
      final longerDebtPatterns = allDebtNames
          .where((other) => other != row.name && other.contains(row.name))
          .map((other) => RegExp(RegExp.escape(other)))
          .toList(growable: false);
      final expectedPercent = row.annualRate * 100;
      final matchingAccount = workbook.accounts.firstWhere(
        (a) => a.id == row.id || a.name == row.name,
        orElse: () => const AssetLiabilityAccount(
          id: '',
          name: '',
          kind: AssetLiabilityAccountKind.otherLiability,
          balance: 0,
        ),
      );
      final accountPercent = matchingAccount.annualRate * 100;
      bool isRateMatched(double? actualPercent) {
        return actualPercent != null &&
            ((actualPercent - expectedPercent).abs() <= 0.011 ||
                (accountPercent > 0 &&
                    (actualPercent - accountPercent).abs() <= 0.011));
      }

      var mismatched = false;
      for (final segment in segments) {
        if (!segment.contains(row.name)) continue;
        final longerMatches = <RegExpMatch>[
          for (final pattern in longerDebtPatterns)
            ...pattern.allMatches(segment),
        ];
        for (final nameMatch in namePattern.allMatches(segment)) {
          final insideLongerName = longerMatches.any(
            (m) => nameMatch.start >= m.start && nameMatch.end <= m.end,
          );
          if (insideLongerName) continue;

          final afterName = segment.substring(nameMatch.end);
          final postfixMatch = postfixRatePattern.firstMatch(afterName);
          if (postfixMatch != null) {
            final between = postfixMatch.group(1)!;
            final hasInterveningDebt = allDebtNames.any(
              (other) => other != row.name && between.contains(other),
            );
            final afterRate = afterName.substring(postfixMatch.end);
            final beforeNextClause =
                afterRate.split(clauseBoundaryPattern).first;
            final isPrefixOfOtherDebt = allDebtNames.any((other) {
              if (other == row.name) return false;
              final otherIndex = beforeNextClause.indexOf(other);
              if (otherIndex < 0 || otherIndex > 20) return false;
              if (row.name.contains(other) &&
                  beforeNextClause.indexOf(row.name) == otherIndex) {
                return false;
              }
              final bridge = beforeNextClause.substring(0, otherIndex);
              return !predicateParticlePattern.hasMatch(bridge);
            });
            if (!hasInterveningDebt &&
                !isPrefixOfOtherDebt &&
                between.length <= 60) {
              final actualPercent = double.tryParse(postfixMatch.group(2)!);
              if (!isRateMatched(actualPercent)) {
                errors.add('${row.name}の年利が確定値と不一致');
                mismatched = true;
                break;
              }
            }
          }

          final beforeName = segment.substring(0, nameMatch.start);
          final prefixMatch = prefixRatePattern.firstMatch(beforeName);
          if (prefixMatch != null) {
            final between = prefixMatch.group(2)!;
            final hasInterveningDebt = allDebtNames.any(
              (other) => other != row.name && between.contains(other),
            );
            if (!hasInterveningDebt &&
                !predicateParticlePattern.hasMatch(between)) {
              final actualPercent = double.tryParse(prefixMatch.group(1)!);
              if (!isRateMatched(actualPercent)) {
                errors.add('${row.name}の年利が確定値と不一致');
                mismatched = true;
                break;
              }
            }
          }
        }
        if (mismatched) break;
      }
    }
    final effectivelyPaidRows = workbook.currentDebtRows.where((row) {
      if (row.paid) return true;
      if (row.includedInBillingAccount && row.billingAccountId != null) {
        final host = workbook.currentDebtRows.firstWhere(
          (r) =>
              r.id == row.billingAccountId || r.name == row.billingAccountName,
          orElse: () => row,
        );
        return host != row && host.paid;
      }
      return false;
    });
    for (final row in effectivelyPaidRows) {
      for (final segment in segments) {
        if (!segment.contains(row.name)) continue;
        // Attribute a paid marker only within the same sentence/clause, without
        // crossing another debt name. Postfix (row.name -> marker) may cross
        // punctuation like commas or amounts within the clause. Prefix (marker -> row.name)
        // must directly modify the debt without crossing clauses.
        const paidMarker =
            r'(?:(?:支払|支払い|決済|返済|引落|引き落とし|振込|口座振替|振替|処理|確認|清算|精算)'
            r'(?:は|が)?(?:今月)?(?:既に|すでに)?(?:済(?:み)?|完了|終了)|済(?:み)?|完済|'
            r'引き落とされ(?:た|てい(?:る|ます)|ました)?|引落とされ(?:た|てい(?:る|ます)|ました)?)';
        final paidPattern = RegExp(
          '${RegExp.escape(row.name)}([^。;；\\r\\n]{0,60}?)($paidMarker)'
          '|($paidMarker)(?:の|である)?([^。、;；\\r\\n]{0,20}?)${RegExp.escape(row.name)}',
        );
        final isMarkedPaid = paidPattern.allMatches(segment).any((match) {
          final between = match.group(1) ?? match.group(4)!;
          return !allDebtNames.any(
            (other) => other != row.name && between.contains(other),
          );
        });
        if (isMarkedPaid) continue;

        // いずれかの負債名が「〜のようなカードは」等、一般的な運用アドバイスの
        // 例示として言及されているだけの場合は、当該負債への個別の督促・未払い
        // 主張とはみなさない（本日時点の支払状況の断定ではないため）。row.name
        // だけでなく全負債名を対象にするのは、子負債名（例: 'au'）が親カード名
        // （例: 'auPayカード'）の部分文字列であるケースを取りこぼさないため。
        final exemplarReferencePattern = RegExp(
          '(?:${allDebtNames.map(RegExp.escape).join('|')})'
          '(?:の(?:ような|ように)|など|等(?:の|は|が)?)',
        );
        if (exemplarReferencePattern.hasMatch(segment)) continue;

        // 「新規利用分」（今後発生する利用分）への言及は、既存残高が今すぐ
        // 未払いだという主張ではなく、今後の運用ルールの説明であるため除外。
        final futureUsagePattern = RegExp(
          '(?:${allDebtNames.map(RegExp.escape).join('|')})の?新規利用分',
        );
        if (futureUsagePattern.hasMatch(segment)) continue;

        // 負債名の直後が助詞「で」（〜を使って、の意）の場合、その負債自体が
        // 未払いだと主張しているのではなく、別の支払い（未登録のサブスク等）
        // の決済手段として言及されているだけの可能性が高いため除外する。
        // 「は/が/を」等、負債自体を主語・目的語とする助詞は対象外。
        final instrumentalReferencePattern = RegExp(
          '(?:${allDebtNames.map(RegExp.escape).join('|')})で',
        );
        if (instrumentalReferencePattern.hasMatch(segment)) continue;

        // row.name 自体への督促・未払い判定。
        // 「今月未払い合計」や別の未払い項目への言及ではなく、
        // 当該の支払済み負債が未払い・督促対象として記述されているかを検証する。
        var isUrged = false;
        for (final keyword in unpaidLanguage) {
          var searchFrom = 0;
          while (true) {
            final index = segment.indexOf(keyword, searchFrom);
            if (index < 0) break;
            final matchEnd = index + keyword.length;

            // 「未払い合計」「未払い総額」などの全体メトリクス言及は個別督促から除外
            final following5 = segment.substring(
              matchEnd,
              matchEnd + 5 < segment.length ? matchEnd + 5 : segment.length,
            );
            if (keyword == '未払い' &&
                (following5.startsWith('合計') ||
                    following5.startsWith('総額') ||
                    following5.startsWith('額'))) {
              searchFrom = matchEnd;
              continue;
            }

            // キーワードと row.name の間に別の負債名がある場合はその負債への言及
            final debtIndex = segment.indexOf(row.name);
            final betweenDebtAndKeyword = index > debtIndex
                ? segment.substring(debtIndex + row.name.length, index)
                : segment.substring(matchEnd, debtIndex);
            final hasOtherDebtBetween = allDebtNames.any(
              (other) =>
                  other != row.name && betweenDebtAndKeyword.contains(other),
            );
            if (hasOtherDebtBetween) {
              searchFrom = matchEnd;
              continue;
            }

            // 打ち消しチェック（「未払いではない」等）
            final windowEnd =
                matchEnd + 20 < segment.length ? matchEnd + 20 : segment.length;
            final following = segment.substring(matchEnd, windowEnd);
            if (!_negationMarkers.any(following.contains)) {
              isUrged = true;
              break;
            }

            searchFrom = matchEnd;
          }
          if (isUrged) break;
        }

        if (isUrged) {
          errors.add(
            row.paid ? '${row.name}を支払済みなのに督促' : '${row.name}は請求カードが支払済みなのに督促',
          );
          break;
        }
      }
    }

    for (final income in workbook.incomePlans) {
      final isFuture = income.date.isAfter(workbook.baseDate);
      for (final segment in segments) {
        if (!segment.contains(income.name)) continue;
        final isMarkedReceived = RegExp(
          '${RegExp.escape(income.name)}[^。\\r\\n]{0,40}?'
          '(?:(?:受取|受け取り|入金|着金)?済(?:み)?|受領済(?:み)?)',
        ).hasMatch(segment);
        // A past due date does not prove receipt. Only the recorded status does.
        if (income.received) {
          if (_containsUnnegatedKeyword(segment, const <String>[
                '未受取',
                '未入金',
                '未着金',
                'まだ入っていない',
                '入っていない',
                '着金してるか確認',
                '着金を確認',
                '着金の確認',
              ]) &&
              !isMarkedReceived) {
            errors.add('${income.name}を受取済みなのに未受取扱い');
            break;
          }
        } else if (isFuture) {
          if (RegExp(r'(?:今日|本日).*(?:着金|入金).*(?:確認|チェック)').hasMatch(segment) &&
              !_containsUnnegatedKeyword(segment, const <String>[
                '不要',
                '不要です',
                '必要はない',
                '必要はありません',
                '必要ありません',
              ])) {
            errors.add('${income.name}は未来の予定日なのに今日の着金確認を督促');
            break;
          }
        }
      }
    }

    final bulletLines = text.split(RegExp(r'[\r\n]+'));
    for (final row in workbook.currentDebtRows) {
      final scheduledDate = _paymentDateFor(row, workbook.baseDate);
      final isPastOrZero = row.scheduledPaymentAmount <= 0 ||
          (scheduledDate != null &&
              !scheduledDate.isAfter(workbook.baseDate) &&
              row.scheduledPaymentAmount <= 0);
      if (isPastOrZero) {
        for (final line in bulletLines) {
          if (!line.contains(row.name)) continue;
          final afterName = line.substring(line.indexOf(row.name));
          if (_containsUnnegatedKeyword(afterName, const <String>[
            '放置',
            '放置してる',
            '放置している',
            '寝かせておく',
            '雪だるま式',
            '利息が元金に上乗せ',
            '利息が上乗せ',
          ])) {
            errors.add('${row.name}は期日通過または予定額0円なのに放置・利息上乗せと批判');
            break;
          }
        }
      }
    }
    return errors.toSet().toList(growable: false);
  }

  /// [keywords] のいずれかが [context] 内で「否定されずに」出現するかを返す。
  /// AIはプロンプトの指示に従い「◯◯は期限超過ではありません」のように、支払済みの
  /// 負債を安全に説明するため督促語彙を含む否定文を書くことがある。単純な部分文字列
  /// 一致では、この正しい否定表現まで矛盾として誤検出してしまうため、各出現直後に
  /// 打ち消しの語(「ではない」「していません」等)が続く場合はその出現を無視する。
  static const List<String> _negationMarkers = <String>[
    'ではない',
    'ではありません',
    'ではなく',
    'じゃない',
    'じゃありません',
    'はない',
    'はありません',
    'していない',
    'していません',
    'は不要',
    '不要です',
    '不要',
    '必要はない',
    '必要はありません',
    '必要ありません',
    '必要がない',
    'とはなりません',
    'とはならない',
    'にはなりません',
    'にはならない',
  ];

  bool _containsUnnegatedKeyword(String context, List<String> keywords) {
    for (final keyword in keywords) {
      var searchFrom = 0;
      while (true) {
        final index = context.indexOf(keyword, searchFrom);
        if (index < 0) break;
        final matchEnd = index + keyword.length;
        final windowEnd =
            matchEnd + 20 < context.length ? matchEnd + 20 : context.length;
        final following = context.substring(matchEnd, windowEnd);
        if (!_negationMarkers.any(following.contains)) {
          return true;
        }
        searchFrom = matchEnd;
      }
    }
    return false;
  }

  double? _parseYen(String value) {
    final normalized = value.replaceAll('−', '-').replaceAll(',', '');
    final match = RegExp(r'-?[0-9]+').firstMatch(normalized);
    return match == null ? null : double.tryParse(match.group(0)!);
  }

  bool _containsJapaneseText(String value) {
    return RegExp('[\u3040-\u30ff\u3400-\u9fff]').hasMatch(value);
  }
}
