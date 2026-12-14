import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/models/asset_management_ai_analysis_history.dart';
import 'package:my_web_app/models/daily_todo.dart';
import 'package:my_web_app/models/user_profile.dart';
import 'package:my_web_app/services/ai_hub_chat_service.dart';
import 'package:my_web_app/services/asset_liability_planning_service.dart';
import 'package:my_web_app/services/asset_management_ai_provider_router.dart';
import 'package:my_web_app/services/asset_management_ai_summary_service.dart';
import 'package:my_web_app/services/asset_management_insight_service.dart';

void main() {
  group('AssetManagementAiSummaryService', () {
    setUp(AiHubChatQuotaGuard.resetForTesting);

    test(
        'payment groups reject mixed counts and totals but accept exact values',
        () async {
      // 支払日が土日・祝日に当たると実引落は翌営業日に寄るため、3 区分
      // (期限超過/本日期日/今後) の検証は休日を跨がない日付で組み立てる
      // (2026-10-19 は月曜、20 は火曜、21 は水曜で、いずれも祝日でない)。
      final workbook = const AssetLiabilityPlanningService().buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 10000,
          'Yesterday': -1000,
          'Today': -100,
          'Tomorrow': -200,
        },
        baseDate: DateTime(2026, 10, 20),
        paymentDayOverrides: const <String, int>{
          'Yesterday': 19,
          'Today': 20,
          'Tomorrow': 21,
        },
        monthlyPaymentOverrides: const <String, double>{
          'Yesterday': 1000,
          'Today': 100,
          'Tomorrow': 200,
        },
      );
      final report = const AssetManagementInsightService().buildReport(
        workbook: workbook,
      );
      final prompt = const AssetManagementInsightPromptBuilder()
          .buildDetailedAdvicePrompt(report);
      expect(prompt, contains('期限超過: 1件 / 合計 1000円'));
      expect(prompt, contains('本日期日: 1件 / 合計 100円'));
      expect(prompt, contains('今後の支払い: 1件 / 合計 200円'));
      final overdueIds = report.actionItems
          .where(
            (item) =>
                item.type == AssetManagementInsightActionType.overduePayment,
          )
          .map((item) => item.relatedAccountId);
      final todayId =
          workbook.currentDebtRows.singleWhere((row) => row.name == 'Today').id;
      expect(overdueIds, isNot(contains(todayId)));
      for (final response in <String>[
        '期限超過は2件、合計1,000円です。',
        '期限超過は1件、合計1,100円です。',
        'Todayは期限超過です。',
        '期限超過は1件、合計1,000円です。本日期日は1件、合計100円です。',
        'Todayは本日期日で、期限超過ではありません。',
      ]) {
        AiHubChatQuotaGuard.resetForTesting();
        final service = AssetManagementAiSummaryService(
          aiEnabled: true,
          chatService: AiHubChatService(
            invoker: (_) async => <String, dynamic>{
              'success': true,
              'text': response,
              'provider': 'google',
            },
          ),
        );
        final result = await service.generateSummary(report: report);
        final valid = response.startsWith('期限超過は1件、合計1,000円') ||
            response.contains('期限超過ではありません');
        final expectedStatus = valid
            ? AssetManagementAiSummaryStatus.aiGenerated
            : AssetManagementAiSummaryStatus.fallback;
        expect(result.status, expectedStatus);
        if (!valid) {
          expect(result.text, contains('本日期日: 1件 / 合計 100円'));
        }
      }
    });

    test('provider failure renders all fixed sections and direct unpaid items',
        () async {
      final report = _report();
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (_) async {
            throw StateError('simulated provider failure');
          },
        ),
      );
      final result = await service.generateSummary(report: report);
      expect(result.status, AssetManagementAiSummaryStatus.fallback);
      final headers = RegExp(r'^## [1-8]\. ', multiLine: true)
          .allMatches(result.text)
          .map((m) => m.group(0))
          .toList();
      expect(headers, List.generate(8, (index) => '## ${index + 1}. '));
      expect(
        RegExp(r'^## ', multiLine: true).allMatches(result.text).length,
        8,
      );
      expect(result.text, contains('使用可能額:'));
      expect(result.text, contains('未払い項目'));
      for (final row in report.workbook.cashflowRows.where(
        (row) =>
            row.isPayment &&
            row.isDirectCashflowTarget &&
            !row.paid &&
            row.paymentAmount > 0,
      )) {
        expect(result.text, contains(row.accountName));
      }
      expect(result.text, service.buildDeterministicSummary(report));
    });

    test('fallback signals an unconfirmed card statement', () {
      final workbook = const AssetLiabilityPlanningService().buildWorkbook(
        latestSnapshot: const <String, double>{'bank': 50000, 'PayPay': -20000},
        baseDate: DateTime(2026, 5, 1),
      );
      expect(workbook.billingConfirmationPendingRows.length, 1);
      final report = const AssetManagementInsightService().buildReport(
        workbook: workbook,
      );
      final text =
          AssetManagementAiSummaryService().buildDeterministicSummary(report);
      expect(text, contains('請求額の確認待ち**: 1件'));
    });

    test('fallback keeps paid rows out of direct unpaid section', () {
      final workbook = const AssetLiabilityPlanningService().buildWorkbook(
        latestSnapshot: const <String, double>{
          '三井住友銀行大塚支店': 85266,
          'auPayカード': -505608,
          'モビット': -1452644,
        },
        baseDate: DateTime(2026, 9, 14),
        paidAccountNames: const <String>{'auPayカード'},
      );
      final report = const AssetManagementInsightService().buildReport(
        workbook: workbook,
        minimumSafetyBalance: 10000,
      );
      final text =
          AssetManagementAiSummaryService().buildDeterministicSummary(report);
      final section = text.split('## 4. 未払い項目').last.split('## 5.').first;
      expect(section, isNot(contains('auPayカード')));
      for (final row in workbook.cashflowRows.where(
        (row) =>
            row.isPayment &&
            row.isDirectCashflowTarget &&
            !row.paid &&
            row.paymentAmount > 0,
      )) {
        expect(section, contains(row.accountName));
      }
    });

    test('fallback debt section is bounded to five priority rows', () {
      final workbook = const AssetLiabilityPlanningService().buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 1000,
          'debt-a': -100,
          'debt-b': -200,
          'debt-c': -300,
          'debt-d': -400,
          'debt-e': -500,
          'debt-f': -600,
        },
        baseDate: DateTime(2026, 9, 14),
      );
      final report = const AssetManagementInsightService().buildReport(
        workbook: workbook,
        minimumSafetyBalance: 10000,
      );
      expect(workbook.repaymentPriorityRows.length, greaterThan(5));
      final text =
          AssetManagementAiSummaryService().buildDeterministicSummary(report);
      final section =
          text.split('## 3. 負債の確認（優先順上位5件）').last.split('## 4.').first;
      for (final row in workbook.repaymentPriorityRows.take(5)) {
        expect(section, contains(row.name));
      }
      expect(section, isNot(contains(workbook.repaymentPriorityRows[5].name)));
      expect(text, contains('使用可能額:'));
    });

    test('fallback excludes card-included debt from direct unpaid items', () {
      final workbook = const AssetLiabilityPlanningService().buildWorkbook(
        latestSnapshot: const <String, double>{
          '三井住友銀行大塚支店': 85266,
          'auPayカード': -505608,
          'au': -27395,
        },
        baseDate: DateTime(2026, 9, 14),
        paidAccountNames: const <String>{'auPayカード'},
      );
      final child =
          workbook.currentDebtRows.singleWhere((row) => row.name == 'au');
      expect(child.includedInBillingAccount, isTrue);
      final report = const AssetManagementInsightService().buildReport(
        workbook: workbook,
      );
      final text =
          AssetManagementAiSummaryService().buildDeterministicSummary(report);
      final section = text.split('## 4. 未払い項目').last.split('## 5.').first;
      expect(section, isNot(contains('au:')));
    });

    test('fallback excludes card-funded fixed costs from direct unpaid items',
        () {
      final workbook = const AssetLiabilityPlanningService().buildWorkbook(
        latestSnapshot: const <String, double>{
          'cash': 50000,
          'KDDI': -5764,
          'PayPay': -20000,
        },
        baseDate: DateTime(2026, 5, 1),
        monthlyPaymentOverrides: const <String, double>{
          AssetLiabilityPlanningService.kddiProviderAccountId: 5764,
          'paypay_card': 20000,
        },
        paymentSourceAccountIds: const <String, String>{
          AssetLiabilityPlanningService.kddiProviderAccountId: 'paypay_card',
        },
      );
      final row = workbook.cashflowRows.firstWhere(
        (row) =>
            row.accountId ==
            AssetLiabilityPlanningService.kddiProviderAccountId,
      );
      expect(row.paymentSourceAccountId, 'paypay_card');
      expect(row.isDirectCashflowTarget, isTrue);
      expect(row.cashAfterPayment, row.cashBeforePayment);
      final report = const AssetManagementInsightService().buildReport(
        workbook: workbook,
      );
      final text =
          AssetManagementAiSummaryService().buildDeterministicSummary(report);
      final section = text.split('## 4. 未払い項目').last.split('## 5.').first;
      expect(section, isNot(contains('KDDI:')));
    });

    test('fallback does not list a zero scheduled amount as unpaid', () {
      final workbook = const AssetLiabilityPlanningService().buildWorkbook(
        latestSnapshot: const <String, double>{'bank': 50000, 'PayPay': -20000},
        baseDate: DateTime(2026, 5, 1),
        monthlyPaymentOverrides: const <String, double>{'paypay_card': 0},
      );
      final report = const AssetManagementInsightService().buildReport(
        workbook: workbook,
      );
      final text =
          AssetManagementAiSummaryService().buildDeterministicSummary(report);
      final section = text.split('## 4. 未払い項目').last.split('## 5.').first;
      expect(section, isNot(contains('PayPay:')));
    });

    test('does not call ai-hub when feature flag is off', () async {
      var calls = 0;
      final service = AssetManagementAiSummaryService(
        aiEnabled: false,
        chatService: AiHubChatService(
          invoker: (body) async {
            calls += 1;
            return <String, dynamic>{'success': true, 'text': 'should not run'};
          },
        ),
        now: () => DateTime(2026, 5, 1, 12),
      );

      final result = await service.generateSummary(report: _report());

      expect(calls, 0);
      expect(result.status, AssetManagementAiSummaryStatus.disabled);
      expect(result.usedExternalAi, false);
      expect(result.source.contains('feature flag off'), true);
      expect(result.text.contains('Dartルール'), true);
    });

    for (final response in ['自己管理の甘さが原因です。', 'あんた、馬鹿じゃないの？']) {
      test('rejects abusive response: $response', () async {
        final service = AssetManagementAiSummaryService(
          aiEnabled: true,
          chatService: AiHubChatService(
            invoker: (_) async => <String, dynamic>{
              'success': true,
              'text': response,
              'provider': 'groq',
            },
          ),
        );
        final result = await service.generateSummary(report: _report());
        expect(result.status, AssetManagementAiSummaryStatus.fallback);
        expect(result.text, isNot(contains(response)));
        expect(result.errorMessage, contains('人格攻撃'));
      });
    }

    test('fallback lists critical items even without emergency advice', () {
      final source = _emergencyReport();
      expect(source.criticalActions, isNotEmpty);
      final report = AssetManagementInsightReport(
        workbook: source.workbook,
        actionItems: source.actionItems,
        todayAvailable: source.todayAvailable,
        weekAvailable: source.weekAvailable,
        monthAvailable: source.monthAvailable,
        movementSuggestions: source.movementSuggestions,
        emergencyAdvices: const [],
        developerRequests: const [],
      );
      final text =
          AssetManagementAiSummaryService().buildDeterministicSummary(report);
      expect(text, contains('優先確認:'));
      expect(text, contains(source.criticalActions.first.title));
      expect(text, contains('要確認項目の解消を意味するものではありません'));
      expect(text, isNot(contains('緊急の生活費防衛アドバイスはありません')));
    });

    test('calls ai-hub auto chat when feature flag is on', () async {
      Map<String, dynamic>? capturedBody;
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async {
            capturedBody = body;
            return <String, dynamic>{
              'success': true,
              'text': 'AIが生成した日本語要約です。',
              'provider': 'groq',
            };
          },
        ),
        now: () => DateTime(2026, 5, 1, 12),
      );

      final result = await service.generateSummary(report: _report());

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, true);
      expect(result.text, 'AIが生成した日本語要約です。');
      expect(capturedBody?['action'], 'provider.chat_auto');
      expect(capturedBody?['tier'], 'performance');
      // ai-hub 側で min(8192, ...) にクランプされるため実効値は 8192。
      expect(capturedBody?['max_tokens'], 8192);
      expect(capturedBody?['trace_id'], 'asset-management-ai-summary');
      expect(
        capturedBody?['message'].toString().contains('AIに渡す詳細ペイロード'),
        true,
      );
      expect(
        capturedBody?['message'].toString().contains(
              'GitHub Flavored Markdown',
            ),
        true,
      );
      expect(
        capturedBody?['message'].toString().contains('8. まとめ'),
        true,
      );
      expect(capturedBody?['message'].toString().contains('細木数子'), false);
      expect(capturedBody?['message'].toString().contains('負債マスタ詳細'), true);
      expect(capturedBody?['message'].toString().contains('今月の支払いと利息'), true);
      expect(
        capturedBody?['message'].toString().contains('英語の見出しや英語ラベルは使わないでください'),
        true,
      );
      expect(
        capturedBody?['message'].toString().contains(
              '"external_ai_receives_exact_account_data":true',
            ),
        true,
      );
      expect(
        capturedBody?['message'].toString().contains(
              '"must_respond_in_japanese":true',
            ),
        true,
      );
      expect(
        capturedBody?['message'].toString().contains(
              '"external_ai_may_reference_exact_money_values":true',
            ),
        true,
      );
      expect(capturedBody?['message'].toString().contains('50,000'), true);
      expect(capturedBody?['message'].toString().contains('50000'), true);
      expect(capturedBody?['message'].toString().contains('PayPay'), true);
      expect(capturedBody?['message'].toString().contains('職業: 自営業'), true);
      expect(capturedBody?['message'].toString().contains('年収'), true);
      expect(capturedBody?['provider_choice_reason'], contains('summary'));
      expect(capturedBody?['routing_use_case'], 'summary');
      final prompt = capturedBody!['message'].toString();
      expect(prompt, contains('確認済みの事実・予定・推定・未確認を区別'));
      expect(prompt, contains('取引明細未照合なら新規借入・誓約違反を断定しない'));
      expect(prompt, contains('未受取の入金予定は未入金の証拠ではありません'));
      expect(prompt, contains('月が異なると確認できない限り先月と呼ばない'));
      expect(prompt, contains('返済総額か追加額かを区別'));
      expect(prompt, isNot(contains('断言口調にしてください')));
      expect(prompt, isNot(contains('大きいほど厳しく叱り')));
      expect(prompt, isNot(contains('占いスタイル:')));
      expect(prompt, isNot(contains('時々笑える毒舌')));
      expect(prompt, isNot(contains('1. 宿命・本質')));
      expect(service.buildPayload(_report())['response_policy_version'], 4);
    });

    test('includes previous persisted analyses in the AI prompt', () async {
      Map<String, dynamic>? capturedBody;
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async {
            capturedBody = body;
            return <String, dynamic>{
              'success': true,
              'text': '過去分析を踏まえた日本語要約です。',
              'provider': 'openai',
            };
          },
        ),
        now: () => DateTime(2026, 5, 1, 12),
      );

      final result = await service.generateSummary(
        report: _report(),
        previousAnalyses: <AssetManagementAiAnalysisHistoryEntry>[
          _historyEntry(
            summaryText: '前回は支払い確認と生活費確保を最優先にした分析です。'
                '本日使用可能額は-27337円で安全残高未満、横浜銀行が期限超過で未払いよ。',
          ),
        ],
      );

      final message = capturedBody?['message'].toString() ?? '';
      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(message.contains('previous_ai_analyses'), true);
      expect(message.contains('これまでのAI分析履歴'), true);
      expect(RegExp(r'"id":"history-1"').allMatches(message), hasLength(1));
      // 過去分析の本文(prose)は LLM へ渡さない (= 当時の期限超過/負の値を
      // 現在として再生産させないための物理除外)。
      expect(message.contains('前回は支払い確認と生活費確保'), false);
      expect(message.contains('横浜銀行が期限超過で未払い'), false);
      // 代わりにトレンド比較用の数値スナップショットだけを渡す。
      expect(message.contains('metrics_snapshot'), true);
      expect(message.contains('-7261960'), true);
      expect(message.contains('現在データ優先ルール'), true);
      expect(message.contains('履歴利用ルール'), true);
      // 借入合計（専門窓口案内用・固定費除く）と負債総額（確定値）の混同を
      // AIに言い換えさせないための明示ルールが含まれること。
      expect(message.contains('とは異なる別の数字です'), true);
      expect(
        message.contains('「負債総額」「負債合計」「借入総額」と呼び変えないでください。'),
        true,
      );
    });

    test(
      'routes through configured provider chain when routing is enabled',
      () async {
        final calls = <Map<String, dynamic>>[];
        final service = AssetManagementAiSummaryService(
          aiEnabled: true,
          providerRouter: const AssetManagementAiProviderRouter(
            routingEnabled: true,
          ),
          chatService: AiHubChatService(
            invoker: (body) async {
              calls.add(Map<String, dynamic>.from(body));
              return <String, dynamic>{
                'success': true,
                'text': 'Claude経由の日本語要約です。',
                'observability': <String, dynamic>{
                  'provider': body['provider'],
                  'model': body['model'],
                },
              };
            },
          ),
          now: () => DateTime(2026, 5, 1, 12),
        );

        final result = await service.generateSummary(report: _report());

        expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
        expect(result.text, 'Claude経由の日本語要約です。');
        expect(calls, hasLength(1));
        expect(calls.single['action'], 'provider.chat');
        expect(calls.single['provider'], 'anthropic');
        expect(calls.single['model'], 'claude-opus-4-7');
        // ai-hub 側で min(8192, ...) にクランプされるため実効値は 8192。
        expect(calls.single['max_tokens'], 8192);
        expect(calls.single['routing_use_case'], 'summary');
        expect(
          calls.single['provider_choice_reason'],
          contains('claude-opus-4-7@anthropic'),
        );
        expect(result.providerRoute?['routing_enabled'], true);
      },
    );

    test(
      'provider routing falls back across providers before local summary',
      () async {
        final providers = <String>[];
        final service = AssetManagementAiSummaryService(
          aiEnabled: true,
          providerRouter: const AssetManagementAiProviderRouter(
            routingEnabled: true,
          ),
          chatService: AiHubChatService(
            invoker: (body) async {
              providers.add(body['provider'] as String);
              if (body['provider'] == 'anthropic') {
                throw const AiHubChatException('temporary outage');
              }
              return <String, dynamic>{
                'success': true,
                'text': 'GPT経由の日本語要約です。',
                'provider': body['provider'],
              };
            },
          ),
          now: () => DateTime(2026, 5, 1, 12),
        );

        final result = await service.generateSummary(report: _report());

        expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
        expect(result.text, 'GPT経由の日本語要約です。');
        expect(providers, <String>['anthropic', 'openai']);
      },
    );

    test(
      'falls back when provider ignores the Japanese-only instruction',
      () async {
        final service = AssetManagementAiSummaryService(
          aiEnabled: true,
          chatService: AiHubChatService(
            invoker: (body) async => <String, dynamic>{
              'success': true,
              'text': 'English-only summary',
              'provider': 'openai',
            },
          ),
          now: () => DateTime(2026, 5, 1, 12),
        );

        final result = await service.generateSummary(report: _report());

        expect(result.status, AssetManagementAiSummaryStatus.fallback);
        expect(result.usedExternalAi, false);
        expect(result.errorMessage, contains('日本語ではありません'));
        expect(result.text.contains('Dartルール'), true);
      },
    );

    test('rejects an AI summary that contradicts totals, rates, or paid state',
        () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'アコムカードローン': -500000,
        },
        baseDate: DateTime(2026, 9, 3),
        annualRateOverrides: const <String, double>{
          'acom_card_loan': 0.15,
        },
        paidAccountNames: const <String>{'acom_card_loan'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-700,000円。借入総額は800,000円。'
                'アコムカードローンの年利は18.0%で、今月分をすぐに払うべきです。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.fallback);
      expect(result.usedExternalAi, isFalse);
      expect(result.source, contains('grounding validation failed'));
      expect(result.errorMessage, contains('純資産が確定値と不一致'));
      expect(result.errorMessage, contains('アコムカードローンの年利が確定値と不一致'));
      expect(result.errorMessage, contains('支払済みなのに督促'));
    });

    test(
        'accepts an AI summary where multiple debts are listed and subsequent '
        'debt has an annual interest rate without false rate attribution',
        () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          '三井住友銀行大塚支店CL口座': -500000,
          '横浜銀行': -300000,
        },
        baseDate: DateTime(2026, 9, 3),
        annualRateOverrides: const <String, double>{
          'smbc_card_loan': 0.10,
          'yokohama_bank': 0.146,
          '三井住友銀行大塚支店CL口座': 0.10,
          '横浜銀行': 0.146,
        },
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-700,000円。負債総額は800,000円。\n'
                '- 三井住友銀行大塚支店CL口座のカードを財布から抜きなさい。\n'
                '- 横浜銀行の年利は14.6%です。\n'
                '以上。今日やることは、支払い確認、生活費確保、余剰支出停止。この3つよ。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
      expect(result.errorMessage, isNull);
    });

    test('accepts an AI summary grounded in current totals and confirmed rate',
        () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'アコムカードローン': -500000,
        },
        baseDate: DateTime(2026, 9, 3),
        annualRateOverrides: const <String, double>{
          'acom_card_loan': 0.15,
        },
        paidAccountNames: const <String>{'acom_card_loan'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-400,000円、負債合計は500,000円です。'
                'アコムカードローンの年利は15.00%で、今月分は支払済みです。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test(
        'accepts an AI summary mentioning account rate or overridden debt rate '
        'without false positive rate mismatch (Mobit 15% vs 18% regression)',
        () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'モビット': -1450000,
        },
        baseDate: DateTime(2026, 9, 14),
        annualRateOverrides: const <String, double>{
          'mobit': 0.15,
        },
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-1,350,000円、負債合計は1,450,000円です。\n'
                '- モビット: 残高-1,450,000円、年利は15.0%と記録されています。\n'
                '以上。今日やることは、支払い確認、生活費確保、余剰支出停止。この3点を確認しましょう。',
            'provider': 'google',
          },
        ),
        now: () => DateTime(2026, 9, 14, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
      expect(result.errorMessage, isNull);
    });

    test(
        'accepts an AI summary explaining rate discrepancy between account and debt '
        'without false positive grounding rejection', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final baseWorkbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'モビット': -1452644,
        },
        baseDate: DateTime(2026, 9, 14),
      );
      final accounts = baseWorkbook.accounts.map((a) {
        if (a.name == 'モビット') {
          return a.copyWith(annualRate: 0.18);
        }
        return a;
      }).toList();
      final workbook = baseWorkbook.copyWith(accounts: accounts);
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-1,352,644円、負債合計は1,452,644円です。\n'
                '- モビット: 残高-1,452,644円、年利は18.0%と記録されています。\n'
                '以上。今日やることは、支払い確認、生活費確保、余剰支出停止。この3点を確認しましょう。',
            'provider': 'google',
          },
        ),
        now: () => DateTime(2026, 9, 14, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
      expect(result.errorMessage, isNull);
    });

    test(
        'accepts an AI summary that explicitly denies overdue status for a '
        'paid debt', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'アコムカードローン': -500000,
        },
        baseDate: DateTime(2026, 9, 3),
        annualRateOverrides: const <String, double>{
          'acom_card_loan': 0.15,
        },
        paidAccountNames: const <String>{'acom_card_loan'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-400,000円、負債合計は500,000円です。'
                'アコムカードローンの年利は15.00%で、今月分は支払済みのため'
                '期限超過ではありません。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test(
        'accepts a paid debt list item even when followed by an unpaid debt '
        'with urging keywords', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'ファミマカード': -10000,
          'モビットカードローン': -300000,
        },
        baseDate: DateTime(2026, 9, 3),
        annualRateOverrides: const <String, double>{
          'famima_card': 0.15,
          'mobit_card_loan': 0.18,
        },
        paidAccountNames: const <String>{'ファミマカード'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-210,000円、負債合計は310,000円です。\n'
                '- ファミマカード: 支払済みです。\n'
                '- モビットカードローン: 未払いで期限超過のため、すぐに払うべきです。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test(
        'accepts AI summary with default Acom contract rates (shopping 14.6%, '
        'card loan 15.0%) and rejects incorrect rates', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          '銀行': 200000,
          'アコムカードローン': -500000,
          'アコムショッピング': -1000000,
        },
        baseDate: DateTime(2026, 9, 14),
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );

      // 正しい利率（ショッピング14.6%, ローン15.0%）のAI要約は承認される
      final validService = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-1,300,000円、負債合計は1,500,000円です。\n'
                'アコムショッピングの金利は14.6%、アコムカードローンの金利は15.0%です。',
            'provider': 'gemini',
          },
        ),
        now: () => DateTime(2026, 9, 14, 12),
      );
      final validResult = await validService.generateSummary(report: report);
      expect(validResult.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(validResult.usedExternalAi, isTrue);

      // 誤った利率（ローンに18.0%など）のAI要約はリジェクトされる
      final invalidService = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-1,300,000円、負債合計は1,500,000円です。\n'
                'アコムカードローンの金利は18.0%です。',
            'provider': 'gemini',
          },
        ),
        now: () => DateTime(2026, 9, 14, 12),
      );
      final invalidResult =
          await invalidService.generateSummary(report: report);
      expect(invalidResult.status, AssetManagementAiSummaryStatus.fallback);
      expect(invalidResult.errorMessage, contains('アコムカードローンの年利が確定値と不一致'));
    });

    test(
        'accepts AI summary acknowledging auPay card as paid alongside unpaid '
        'subscription and monthly unpaid total', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          '三井住友銀行大塚支店': 85266,
          'auじぶん銀行': 16230,
          'auPayカード': -505608,
          'モビット': -1452644,
        },
        baseDate: DateTime(2026, 9, 14),
        paidAccountNames: const <String>{'auPayカード'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );

      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-1,856,756円、負債合計は1,958,252円です。\n'
                'auPayカードは、今月分の引き落としが完了しています。\n'
                '優先確認事項として@tamakiyuichiroさんのサブスクリプションが期限超過です。',
            'provider': 'gemini',
          },
        ),
        now: () => DateTime(2026, 9, 14, 12),
      );

      final result = await service.generateSummary(report: report);
      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test(
        'rejects an AI summary when a child debt (au) is directly urged as unpaid '
        'even though its host card (auPayカード) is paid', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          '三井住友銀行大塚支店': 85266,
          'auPayカード': -505608,
          'au': -27395,
        },
        baseDate: DateTime(2026, 9, 14),
        paidAccountNames: const <String>{'auPayカード'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );

      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-447,737円、負債合計は533,003円です。\n'
                'auPayカードは今月分引落完了済みです。\n'
                'auは未払いなので至急支払ってください。',
            'provider': 'gemini',
          },
        ),
        now: () => DateTime(2026, 9, 14, 12),
      );

      final result = await service.generateSummary(report: report);
      expect(
        result.status,
        AssetManagementAiSummaryStatus.fallback,
      );
      expect(result.errorMessage, contains('auは請求カードが支払済みなのに督促'));
    });

    test(
        'accepts an AI summary that gives general revolving-payment advice '
        'mentioning a paid card, without urging it as unpaid', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          '三井住友銀行大塚支店': 85266,
          'auPayカード': -505608,
          'au': -27395,
        },
        baseDate: DateTime(2026, 9, 14),
        paidAccountNames: const <String>{'auPayカード'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );

      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-447,737円、負債合計は533,003円です。\n'
                'auPayカードは今月分引落完了済みです。\n'
                'リボ払いカードの新規利用分は毎月の設定日に全額を上乗せして払うことが'
                '望ましく、auPayカードのようなカードは高金利なため優先して払うべきです。',
            'provider': 'gemini',
          },
        ),
        now: () => DateTime(2026, 9, 14, 12),
      );

      final result = await service.generateSummary(report: report);
      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test(
        'accepts general revolving-payment advice about a paid card without '
        'exemplar framing (no のような/のように)', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          '三井住友銀行大塚支店': 85266,
          'auPayカード': -505608,
          'au': -27395,
        },
        baseDate: DateTime(2026, 9, 14),
        paidAccountNames: const <String>{'auPayカード'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );

      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-447,737円、負債合計は533,003円です。\n'
                'auPayカードは今月分引落完了済みです。\n'
                'auPayカードの新規利用分は毎月25日に全額を上乗せして払うべきです。',
            'provider': 'gemini',
          },
        ),
        now: () => DateTime(2026, 9, 14, 12),
      );

      final result = await service.generateSummary(report: report);
      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test(
        'accepts an AI summary that urges payment of an unregistered '
        'subscription funded via a card that is itself already paid this '
        'month', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          '三井住友銀行大塚支店': 85266,
          'PayPayカード': -3000,
        },
        baseDate: DateTime(2026, 9, 14),
        paidAccountNames: const <String>{'PayPayカード'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );

      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は82,266円、負債合計は3,000円です。\n'
                'PayPayカードは今月分引落完了済みです。\n'
                'PayPayカードで支払われる@tamakiyuichiroさんのサブスクリプション'
                '（100円）が未払いのため、PayPayカードで早急に支払うべきです。',
            'provider': 'gemini',
          },
        ),
        now: () => DateTime(2026, 9, 14, 12),
      );

      final result = await service.generateSummary(report: report);
      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test(
        'accepts an AI summary explaining child debt (au) is included in paid auPay card',
        () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          '三井住友銀行大塚支店': 85266,
          'auPayカード': -505608,
          'au': -27395,
        },
        baseDate: DateTime(2026, 9, 14),
        paidAccountNames: const <String>{'auPayカード'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );

      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-447,737円、負債合計は533,003円です。\n'
                'auPayカードは今月分引落完了済みです。\n'
                'auはauPayカードに含まれて決済済みのため個別の支払いは不要です。',
            'provider': 'gemini',
          },
        ),
        now: () => DateTime(2026, 9, 14, 12),
      );

      final result = await service.generateSummary(report: report);
      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test(
        'rejects an AI summary when a paid debt is directly urged as unpaid '
        'in its segment', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'ファミマカード': -10000,
        },
        baseDate: DateTime(2026, 9, 3),
        annualRateOverrides: const <String, double>{'famima_card': 0.15},
        paidAccountNames: const <String>{'ファミマカード'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は90,000円、負債合計は10,000円です。\n'
                '- ファミマカード: 未払いですぐに払うべきです。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.fallback);
      expect(result.usedExternalAi, isFalse);
      expect(result.errorMessage, contains('ファミマカードを支払済みなのに督促'));
    });

    test(
        'accepts an AI summary that explains a paid debt was covered via a '
        'different payment method using 完了/とはなりません phrasing', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'au': -27395,
        },
        baseDate: DateTime(2026, 9, 3),
        paidAccountNames: const <String>{'au'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は72,605円、負債合計は27,395円です。\n'
                'なお、auの通信費27,395円はauPAYカード払いとして処理され、'
                'auPAYカードの支払いは今月既に完了しておりますので、'
                '個別の未払いとはなりません。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
      expect(result.errorMessage, isNull);
    });

    test('rejects registration-only payment evidence', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'au': -27395,
        },
        baseDate: DateTime(2026, 9, 3),
        paidAccountNames: const <String>{'au'},
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は72,605円、負債合計は27,395円です。'
                'auの支払い登録完了ですが未払いです。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, isNot(AssetManagementAiSummaryStatus.aiGenerated));
      expect(result.usedExternalAi, isFalse);
      expect(result.errorMessage, isNotNull);
    });

    test(
        'rejects an AI summary when a received salary is claimed to be '
        'unreceived or urged for deposit check', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
        },
        baseDate: DateTime(2026, 9, 3),
        incomePlans: [
          AssetLiabilityIncomePlan(
            id: 'salary_1',
            date: DateTime(2026, 8, 25),
            name: '給料',
            amount: 450000,
            destinationAccountId: 'bank',
            destinationAccountName: 'bank',
            received: true,
          ),
        ],
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は100,000円です。\n'
                '- 給料: 未受取の給料450,000円が着金してるか確認すること。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.fallback);
      expect(result.usedExternalAi, isFalse);
      expect(result.errorMessage, contains('給料を受取済みなのに未受取扱い'));
    });

    test(
        'accepts an AI summary when received salary is acknowledged as '
        'received', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
        },
        baseDate: DateTime(2026, 9, 3),
        incomePlans: [
          AssetLiabilityIncomePlan(
            id: 'salary_1',
            date: DateTime(2026, 8, 25),
            name: '給料',
            amount: 450000,
            destinationAccountId: 'bank',
            destinationAccountName: 'bank',
            received: true,
          ),
        ],
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は100,000円です。\n'
                '- 給料: 450,000円は受取済みです。着金確認は不要です。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test(
        'rejects an AI summary when a future income plan is urged as today '
        'deposit check', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
        },
        baseDate: DateTime(2026, 9, 3),
        incomePlans: [
          AssetLiabilityIncomePlan(
            id: 'salary_future',
            date: DateTime(2026, 9, 25),
            name: '給料',
            amount: 450000,
            destinationAccountId: 'bank',
            destinationAccountName: 'bank',
            received: false,
          ),
        ],
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は100,000円です。\n'
                '- 給料: 今日着金を確認してください。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 3, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.fallback);
      expect(result.usedExternalAi, isFalse);
      expect(result.errorMessage, contains('給料は未来の予定日なのに今日の着金確認を督促'));
    });

    test(
        'rejects an AI summary when a debt with zero scheduled payment or '
        'past payment date is claimed to be neglected or ballooning '
        'interest', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'じぶんローン': -988878,
        },
        baseDate: DateTime(2026, 9, 9),
        monthlyPaymentOverrides: const <String, double>{
          'じぶんローン': 0,
        },
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-888,878円です。\n'
                '- じぶんローン: 今月支払予定額が0円になってるわね。これ、放置してるんじゃないかい？'
                '利息が元金に上乗せされて雪だるま式に膨らむのよ！',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 9, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.fallback);
      expect(result.usedExternalAi, isFalse);
      expect(
        result.errorMessage,
        contains('じぶんローンは期日通過または予定額0円なのに放置・利息上乗せと批判'),
      );
    });

    test(
        'accepts an AI summary when a debt with zero scheduled payment '
        'is acknowledged without false neglect accusations', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'じぶんローン': -988878,
        },
        baseDate: DateTime(2026, 9, 9),
        monthlyPaymentOverrides: const <String, double>{
          'じぶんローン': 0,
        },
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は-888,878円です。\n'
                '- じぶんローン: 今月支払予定額は0円で、放置ではありません。8月27日に引落完了済みです。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 9, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test('accepts verification of a past unconfirmed income plan', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
        },
        baseDate: DateTime(2026, 9, 9),
        incomePlans: [
          AssetLiabilityIncomePlan(
            id: 'salary_past',
            date: DateTime(2026, 8, 25),
            name: '給料',
            amount: 450000,
            destinationAccountId: 'bank',
            destinationAccountName: 'bank',
            received: false,
          ),
        ],
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は100,000円です。\n'
                '- 給料: 記録上は未受取です。未入金とは断定せず、予定と実績を照合して着金を確認してください。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 9, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
      expect(
        result.errorMessage,
        isNull,
      );
    });

    test('accepts verification of a today unconfirmed income plan', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
        },
        baseDate: DateTime(2026, 9, 9),
        incomePlans: [
          AssetLiabilityIncomePlan(
            id: 'salary_past',
            date: DateTime(2026, 9, 9),
            name: '給料',
            amount: 450000,
            destinationAccountId: 'bank',
            destinationAccountName: 'bank',
            received: false,
          ),
        ],
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は100,000円です。\n'
                '- 給料: 記録上は未受取です。未入金とは断定せず、予定と実績を照合して着金を確認してください。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 9, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
      expect(
        result.errorMessage,
        isNull,
      );
    });

    test(
        'accepts an AI summary when an unreceived past income plan is '
        'followed by actionable arrival check and update prompt', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{'bank': 100000},
        baseDate: DateTime(2026, 9, 9),
        incomePlans: [
          AssetLiabilityIncomePlan(
            id: 'salary_past',
            date: DateTime(2026, 8, 25),
            name: '給料',
            amount: 450000,
            destinationAccountId: 'bank',
            destinationAccountName: 'bank',
            received: false,
          ),
        ],
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は100,000円です。\n'
                '- 給料: 給料450,000円が未受取のままになっています。'
                '着金を確認し、受取済みに更新してください。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 9, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    test(
        'accepts an AI summary when a paid debt is preceded by paid '
        'marker and other unpaid debts are mentioned', () async {
      const planner = AssetLiabilityPlanningService();
      const insight = AssetManagementInsightService();
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 100000,
          'ファミマカード': -4500,
          'モビット': -32000,
        },
        baseDate: DateTime(2026, 9, 9),
        monthlyPaymentOverrides: const <String, double>{
          'ファミマカード': 4500,
          'モビット': 32000,
        },
        paidAccountNames: const <String>{'ファミマカード'},
      );
      expect(
        workbook.currentDebtRows
            .singleWhere((row) => row.name == 'ファミマカード')
            .paid,
        isTrue,
      );
      final report = insight.buildReport(
        workbook: workbook,
        userProfile: _userProfile(),
        minimumSafetyBalance: 10000,
      );
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => <String, dynamic>{
            'success': true,
            'text': '純資産は63,500円です。\n'
                '- 支払済みのファミマカード（4,500円）を除き、'
                '未払いのモビット32,000円を優先して支払いましょう。',
            'provider': 'openai',
          },
        ),
        now: () => DateTime(2026, 9, 9, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.status, AssetManagementAiSummaryStatus.aiGenerated);
      expect(result.usedExternalAi, isTrue);
    });

    for (final scenario in [
      (
        label: 'payment completion before debt name',
        text: '支払完了のファミマカードを除き、未払いのモビットを確認してください。',
        accepted: true,
      ),
      (
        label: 'settlement completion after debt name',
        text: 'ファミマカードは決済完了です。未払いのモビットを確認してください。',
        accepted: true,
      ),
      (
        label: 'paid marker of previous debt across a clause',
        text: 'モビットは支払済み、ファミマカードは未払いですぐに払ってください。',
        accepted: false,
      ),
      (
        label: 'paid marker of following debt',
        text: 'ファミマカードは未払いでモビットは支払済みです。',
        accepted: false,
      ),
      (
        label: 'prefix marker crosses another debt name',
        text: '支払済みのモビットとファミマカードは未払いです。',
        accepted: false,
      ),
      (
        label: 'nonpayment completion is not paid status',
        text: 'ファミマカードは登録完了ですが未払いです。',
        accepted: false,
      ),
      (
        label: 'paid marker with comma and following unpaid total',
        text: 'ファミマカードは、すでに引き落とし完了しています。未払い合計は32,000円です。',
        accepted: true,
      ),
      (
        label: 'paid debt alongside other unpaid subscription',
        text: 'ファミマカードは引落完了済みですが、未払いの@tamakiyuichiroさんのサブスクリプションが期限超過です。',
        accepted: true,
      ),
      (
        label: 'bank debit completed with unpaid total mention',
        text: '今月未払い合計は32,000円で、ファミマカードは口座振替完了しています。',
        accepted: true,
      ),
    ]) {
      test('paid grounding: ${scenario.label}', () async {
        const planner = AssetLiabilityPlanningService();
        const insight = AssetManagementInsightService();
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 100000,
            'ファミマカード': -4500,
            'モビット': -32000,
          },
          baseDate: DateTime(2026, 9, 9),
          monthlyPaymentOverrides: const <String, double>{
            'ファミマカード': 4500,
            'モビット': 32000,
          },
          paidAccountNames: const <String>{'ファミマカード'},
        );
        expect(
          workbook.currentDebtRows
              .singleWhere((row) => row.name == 'ファミマカード')
              .paid,
          isTrue,
        );
        final report = insight.buildReport(
          workbook: workbook,
          userProfile: _userProfile(),
          minimumSafetyBalance: 10000,
        );
        final service = AssetManagementAiSummaryService(
          aiEnabled: true,
          chatService: AiHubChatService(
            invoker: (body) async => <String, dynamic>{
              'success': true,
              'text': scenario.text,
              'provider': 'openai',
            },
          ),
          now: () => DateTime(2026, 9, 9, 12),
        );

        final result = await service.generateSummary(report: report);

        expect(
          result.status,
          scenario.accepted
              ? AssetManagementAiSummaryStatus.aiGenerated
              : AssetManagementAiSummaryStatus.fallback,
        );
        expect(result.usedExternalAi, scenario.accepted);
        if (!scenario.accepted) {
          expect(result.errorMessage, contains('支払済みなのに督促'));
        }
      });
    }

    test('ai detailed payload includes exact account and debt values', () {
      final service = AssetManagementAiSummaryService(
        now: () => DateTime(2026, 5, 1, 12),
      );

      final payload = service.buildAiDetailedPayload(_emergencyReport());
      final encoded = payload.toString();

      expect(encoded.contains('50000'), true);
      expect(encoded.contains('200000'), true);
      expect(encoded.contains('PayPay'), true);
      expect(encoded.contains('自営業'), true);
      expect(encoded.contains('annual_income'), true);
      expect(encoded.contains('favorite_foods'), true);
      expect(encoded.contains('debt_master_rows'), true);
      expect(encoded.contains('minimum_payment_estimate'), true);
      expect(encoded.contains('scheduled_payment_amount'), true);
      expect(encoded.contains('annual_rate'), true);
      expect(encoded.contains('monthly_interest_estimate'), true);
      expect(encoded.contains('liability_share'), true);
      expect(encoded.contains('available_money'), true);
      expect(encoded.contains('personal_context_signals'), true);
      expect(encoded.contains('priority_situation_cards'), true);
      expect(encoded.contains('recommended_next_step'), true);
      expect(encoded.contains('implementation_context'), true);
      expect(encoded.contains('source_references'), true);
      expect(encoded.contains('acceptance_criteria'), true);
      expect(encoded.contains('external_ai_receives_exact_account_data'), true);
      expect(encoded.contains('external_ai_receives_exact_profile_data'), true);
      expect(
        encoded.contains('external_ai_receives_implementation_context'),
        true,
      );
    });

    test('リボ払いカードはAIペイロードに内訳と注記を渡し差分を出さない', () {
      final service = AssetManagementAiSummaryService(
        now: () => DateTime(2026, 6, 1, 12),
      );

      final payload = service.buildAiDetailedPayload(_revolvingReport());
      final encoded = payload.toString();

      expect(encoded.contains('is_revolving'), true);
      expect(encoded.contains('revolving_billing'), true);
      expect(encoded.contains('reconciliation_note'), true);
      expect(encoded.contains('statement_context'), true);
      expect(encoded.contains('new_usage_amount'), true);
      expect(encoded.contains('existing_balance_amount'), true);
      expect(encoded.contains('payment_day'), true);
      expect(encoded.contains('over_limit_amount'), false);
      expect(encoded.contains('ok_revolving_no_action_needed'), true);
      // カード請求グループ(au等の紐づけ負債)もリボ払いと明示し、請求額と比較させない。
      expect(encoded.contains('is_revolving_card'), true);
      // リボ払いでは比較対象になる生の合計・差分を top-level に置かない
      // (AI が請求額の隣で差を取り「不一致」と誤指摘するのを防ぐ)。
      expect(encoded.contains('configured_difference'), false);
      expect(encoded.contains('statement_difference'), false);
      expect(encoded.contains('configured_detail_total'), false);
      expect(encoded.contains('statement_line_total'), false);
    });

    test('falls back to deterministic text when ai-hub fails', () async {
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async => throw const AiHubChatException('boom'),
        ),
        now: () => DateTime(2026, 5, 1, 12),
      );

      final result = await service.generateSummary(report: _report());

      expect(result.status, AssetManagementAiSummaryStatus.fallback);
      expect(result.usedExternalAi, false);
      expect(result.errorMessage?.contains('boom'), true);
      expect(result.text.contains('Dartルール'), true);
    });

    test(
      'routed summary passes a generous token budget for thinking models',
      () async {
        int? capturedMaxTokens;
        final chatService = AiHubChatService(
          invoker: (body) async {
            capturedMaxTokens = body['max_tokens'] as int?;
            return <String, dynamic>{
              'success': true,
              'text': 'これはAI要約のテスト本文です。',
              'provider': 'anthropic',
            };
          },
        );
        final service = AssetManagementAiSummaryService(
          aiEnabled: true,
          chatService: chatService,
          providerRouter: const AssetManagementAiProviderRouter(
            routingEnabled: true,
          ),
          now: () => DateTime(2026, 6, 1, 12),
        );

        await service.generateSummary(report: _report());

        // ai-hub の `normalizeMaxTokens` が min(8192, ...) にクランプするため、
        // クライアントが 8192 超を送っても本番の実効値は 8192。ここでは
        // 「実効上限いっぱいを要求している」ことを検証する (旧テストは 16000 以上を
        // 期待していたが、その予算が本番で成立したことは一度も無かった)。
        // 実測の本文は ~3,000-3,500 トークンなので 8192 で十分な余裕がある。
        expect(capturedMaxTokens, isNotNull);
        expect(capturedMaxTokens, 8192);
      },
    );

    test('builds payload from calculated insights only', () {
      final report = _report();
      final service = AssetManagementAiSummaryService(
        now: () => DateTime(2026, 5, 1, 12),
      );

      final payload = service.buildPayload(report);
      final available = payload['available_money'] as Map<String, dynamic>;
      final today = available['today'] as Map<String, dynamic>;
      final guardrails = payload['guardrails'] as Map<String, dynamic>;
      final emergencyAdvices = payload['emergency_advices'] as List<dynamic>;
      final workbook = payload['workbook'] as Map<String, dynamic>;
      final profile = payload['user_profile'] as Map<String, dynamic>;
      final debtRows = workbook['debt_master_rows'] as List<dynamic>;
      final developerRequests = payload['developer_requests'] as List<dynamic>;
      final implementationContext =
          payload['implementation_context'] as List<dynamic>;

      expect(payload.containsKey('workbook'), true);
      expect(debtRows, isNotEmpty);
      expect(profile['occupation'], '自営業');
      expect(profile['annual_income'], 452815 * 12);
      expect(today['available_amount'], report.todayAvailable.availableAmount);
      expect(payload['action_items'] is List<dynamic>, true);
      expect(payload['movement_suggestions'] is List<dynamic>, true);
      expect(emergencyAdvices.length, report.emergencyAdvices.length);
      expect(developerRequests, isNotEmpty);
      expect(
        developerRequests.first as Map<String, dynamic>,
        containsPair('acceptance_criteria', isA<List<String>>()),
      );
      expect(implementationContext, isNotEmpty);
      expect(guardrails['calculation_owner'], 'dart_service');
      expect(guardrails['external_ai_receives_exact_account_data'], true);
      expect(guardrails['external_ai_receives_exact_profile_data'], true);
      expect(guardrails['external_ai_receives_implementation_context'], true);
      expect(guardrails['external_ai_may_reference_account_names'], true);
      expect(guardrails['must_not_recommend_starvation_or_water_only'], true);
    });

    test('request fingerprint ignores volatile clock seconds', () {
      final service = AssetManagementAiSummaryService(
        now: () => DateTime(2026, 5, 1, 12),
      );

      final morning = service.buildRequestFingerprint(
        _report(baseDate: DateTime(2026, 5, 1, 9, 0, 1)),
      );
      final evening = service.buildRequestFingerprint(
        _report(baseDate: DateTime(2026, 5, 1, 21, 59, 59)),
      );
      final nextDay = service.buildRequestFingerprint(
        _report(baseDate: DateTime(2026, 5, 2)),
      );

      expect(morning, evening);
      expect(morning, isNot(nextDay));
      expect(morning, startsWith('sha256:'));
      expect(morning, hasLength(71));
      expect(morning, isNot(contains('workbook')));
      expect(morning, isNot(contains('{')));
    });

    test(
      'waiting result keeps deterministic text before external AI returns',
      () {
        final service = AssetManagementAiSummaryService(
          now: () => DateTime(2026, 5, 1, 12),
        );

        final result = service.buildWaitingForAiResult(_report());

        expect(result.status, AssetManagementAiSummaryStatus.fallback);
        expect(result.usedExternalAi, false);
        expect(result.source, 'deterministic fallback / waiting for ai-hub');
        expect(result.text.contains('Dartルール'), true);
      },
    );

    test('deterministic fallback gives concrete emergency living advice', () {
      final report = _emergencyReport();
      final service = AssetManagementAiSummaryService(
        now: () => DateTime(2026, 5, 28, 12),
      );

      final text = service.buildDeterministicSummary(report);
      final payload = service.buildPayload(report);

      expect(text.contains('今日の食費'), true);
      expect(text.contains('支払い'), true);
      expect(text.contains('Dartルール'), true);
      expect(payload['emergency_advices'] is List<dynamic>, true);
      expect((payload['emergency_advices'] as List<dynamic>).isNotEmpty, true);
    });

    test('annotates issued requests and demands novel proposals', () async {
      final report = _reportWithDeveloperRequests();
      expect(report.developerRequests, isNotEmpty);
      final issuedTitle = report.developerRequests.first.title;

      Map<String, dynamic>? capturedBody;
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async {
            capturedBody = body;
            return <String, dynamic>{
              'success': true,
              'text': 'AIが生成した日本語要約です。',
              'provider': 'groq',
            };
          },
        ),
        now: () => DateTime(2026, 6, 12, 12),
      );

      await service.generateSummary(
        report: report,
        existingDeveloperIssuesByTitle: <String, Map<String, dynamic>>{
          issuedTitle: <String, dynamic>{
            'number': 3064,
            'state': 'closed',
            'title': issuedTitle,
            'html_url': 'https://github.com/example/repo/issues/3064',
          },
        },
      );

      final message = capturedBody?['message'].toString() ?? '';
      expect(message.contains('"already_issued":true'), true);
      expect(message.contains('"number":3064'), true);
      expect(message.contains('既にGitHub Issue起票済み'), true);
      expect(message.contains('本文にもJSONにも出力禁止'), true);
      expect(message.contains('新規提案なし（既知の提案はすべて起票済みです）'), true);
      expect(message.contains('起票済み。本文・JSONブロックとも再掲禁止。'), true);
      expect(message.contains('ai-new-proposals'), true);
      // 起票済みテンプレートの本文 (echo の材料) はプロンプトへ渡さない。
      expect(
        message.contains(report.developerRequests.first.description),
        false,
      );
      expect(message.contains('本文・JSONとも再掲禁止'), true);
    });

    test('extracts ai proposal block into issueable requests', () async {
      final response = [
        '## 7. 開発者向け改善提案',
        '- 新規提案: 負債マスタの一括編集モード',
        '',
        '```json ai-new-proposals',
        '[{"title":"負債マスタの一括編集モード",'
            '"description":"請求確定待ちの負債をまとめて編集できるようにする。",'
            '"evidence":["推定額の負債行: 2件"],'
            '"implementation_steps":["一括編集UIを追加"],'
            '"acceptance_criteria":["複数行を同時に保存できる"],'
            '"source_references":["lib/pages/asset_management_page.dart"]}]',
        '```',
        '',
        '## 8. まとめ',
        '以上。',
      ].join('\n');
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async {
            return <String, dynamic>{
              'success': true,
              'text': response,
              'provider': 'groq',
            };
          },
        ),
        now: () => DateTime(2026, 6, 12, 12),
      );

      final result = await service.generateSummary(report: _report());

      expect(result.aiDeveloperRequests, hasLength(1));
      final request = result.aiDeveloperRequests.single;
      expect(request.title, '負債マスタの一括編集モード');
      expect(request.acceptanceCriteria, contains('複数行を同時に保存できる'));
      expect(
        request.sourceReferences,
        contains('lib/pages/asset_management_page.dart'),
      );
      expect(result.text.contains('ai-new-proposals'), false);
      expect(result.text.contains('一括編集UIを追加'), false);
      expect(result.text.contains('## 8. まとめ'), true);
    });

    test('drops broken ai proposal block safely', () async {
      final response = [
        '## 7. 開発者向け改善提案',
        '提案本文です。',
        '```json ai-new-proposals',
        'これはJSONではありません',
        '```',
        '## 8. まとめ',
        '以上。',
      ].join('\n');
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async {
            return <String, dynamic>{
              'success': true,
              'text': response,
              'provider': 'groq',
            };
          },
        ),
        now: () => DateTime(2026, 6, 12, 12),
      );

      final result = await service.generateSummary(report: _report());

      expect(result.aiDeveloperRequests, isEmpty);
      expect(result.text.contains('ai-new-proposals'), false);
      expect(result.text.contains('## 8. まとめ'), true);
    });

    test('parses marker on the line after the fence', () async {
      final response = [
        '## 7. 開発者向け改善提案',
        '- 新規提案: サンプル',
        '',
        '```json',
        'ai-new-proposals',
        '[{"title":"サンプル新規提案","description":"説明です。"}]',
        '```',
        '',
        '## 8. まとめ',
        '以上。',
      ].join('\n');
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async {
            return <String, dynamic>{
              'success': true,
              'text': response,
              'provider': 'groq',
            };
          },
        ),
        now: () => DateTime(2026, 6, 12, 12),
      );

      final result = await service.generateSummary(report: _report());

      expect(result.aiDeveloperRequests, hasLength(1));
      expect(result.aiDeveloperRequests.single.title, 'サンプル新規提案');
      expect(result.text.contains('ai-new-proposals'), false);
      expect(result.text.contains('```json'), false);
      expect(result.text.contains('## 8. まとめ'), true);
    });

    test('filters proposals that repeat known template titles', () async {
      final report = _reportWithDeveloperRequests();
      expect(report.developerRequests, isNotEmpty);
      final knownTitle = report.developerRequests.first.title;
      final response = [
        '## 7. 開発者向け改善提案',
        '提案本文です。',
        '```json ai-new-proposals',
        '[{"title":"$knownTitle","description":"既知提案の再掲です。"},'
            '{"title":"全く新しい改善提案","description":"新規の提案です。"}]',
        '```',
        '## 8. まとめ',
        '以上。',
      ].join('\n');
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async {
            return <String, dynamic>{
              'success': true,
              'text': response,
              'provider': 'groq',
            };
          },
        ),
        now: () => DateTime(2026, 6, 12, 12),
      );

      final result = await service.generateSummary(report: report);

      expect(result.aiDeveloperRequests, hasLength(1));
      expect(result.aiDeveloperRequests.single.title, '全く新しい改善提案');
    });

    test('ignores prose mention of the marker without a block', () async {
      final response = [
        '## 7. 開発者向け改善提案',
        '今回は ai-new-proposals に該当する新規提案はありません。',
        '## 8. まとめ',
        '以上。',
      ].join('\n');
      final service = AssetManagementAiSummaryService(
        aiEnabled: true,
        chatService: AiHubChatService(
          invoker: (body) async {
            return <String, dynamic>{
              'success': true,
              'text': response,
              'provider': 'groq',
            };
          },
        ),
        now: () => DateTime(2026, 6, 12, 12),
      );

      final result = await service.generateSummary(report: _report());

      expect(result.aiDeveloperRequests, isEmpty);
      expect(result.text, response);
    });
  });

  group('daily_todo をAIペイロードへ載せる', () {
    final service = AssetManagementAiSummaryService(aiEnabled: false);

    test('digest があり非空なら daily_todo を含み、行動の借金/実績を渡す', () {
      final now = DateTime(2026, 7, 31, 22);
      final digest = DailyTodoDigest.fromState(
        tasks: <DailyTodoTask>[
          DailyTodoTask(id: 'today', title: '今日の分', plannedDate: now),
          DailyTodoTask(
            id: 'debt',
            title: '溜めた借金',
            plannedDate: DateTime(2026, 7, 28),
          ),
        ],
        log: const <DailyTodoCompletionLogEntry>[],
        now: now,
      );
      final payload = service.buildAiDetailedPayload(
        _reportWithDailyTodo(digest: digest),
      );
      expect(payload.containsKey('daily_todo'), isTrue);
      final todo = payload['daily_todo'] as Map<String, dynamic>;
      expect(todo['today_total'], 1);
      expect(todo['carried_over_count'], 1);
      expect(todo['max_carry_over_days'], 3);
    });

    test('digest が null なら daily_todo を含まない', () {
      final payload = service.buildAiDetailedPayload(_report());
      expect(payload.containsKey('daily_todo'), isFalse);
    });

    test('digest が空(ToDo未使用)なら daily_todo を含まない', () {
      final emptyDigest = DailyTodoDigest.fromState(
        tasks: const <DailyTodoTask>[],
        log: const <DailyTodoCompletionLogEntry>[],
        now: DateTime(2026, 7, 31),
      );
      expect(emptyDigest.isEmpty, isTrue);
      final payload = service.buildAiDetailedPayload(
        _reportWithDailyTodo(digest: emptyDigest),
      );
      expect(payload.containsKey('daily_todo'), isFalse);
    });
  });

  group('Issue #3393 & #4086 AI payload, rules, and deterministic summary', () {
    test(
      'emits payment_discrepancies and discipline escape plan in payload, prompt, and fallback summary',
      () async {
        const planner = AssetLiabilityPlanningService();
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'cash': 80000,
            'auPayカード': -500000,
            'モビット': -200000,
          },
          baseDate: DateTime(2026, 6, 15),
          revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
            'aupay_card': AssetLiabilityRevolvingCreditConfig(
              monthlyAmount: 5000,
              newUsageAmount: 25000,
              creditLimit: 500000,
            ),
          },
          monthlyPaymentOverrides: const <String, double>{'mobit': 12000},
          paidAccountNames: const <String>{'auPayカード'},
          actualPaymentAmounts: const <String, double>{
            'aupay_card': 5000,
            'mobit': 5000,
          },
        );
        final report = const AssetManagementInsightService().buildReport(
          workbook: workbook,
          userProfile: _userProfile(),
          minimumSafetyBalance: 10000,
        );

        String? capturedMessage;
        final service = AssetManagementAiSummaryService(
          aiEnabled: true,
          chatService: AiHubChatService(
            invoker: (body) async {
              capturedMessage = body['message']?.toString();
              return <String, dynamic>{
                'success': true,
                'text': '## 1. 現状\n- 日本語の要約テストです。',
                'provider': 'groq',
              };
            },
          ),
          now: () => DateTime(2026, 6, 15, 12),
        );

        final payload = service.buildPayload(report);
        final detailedPayload = service.buildAiDetailedPayload(report);
        expect(payload['payment_discrepancies'], isList);
        expect(detailedPayload['payment_discrepancies'], isList);
        final discrepancies = payload['payment_discrepancies'] as List<dynamic>;
        expect(discrepancies, hasLength(2));
        final mobitDiff = discrepancies.firstWhere(
          (item) => (item as Map<String, dynamic>)['account_id'] == 'mobit',
        ) as Map<String, dynamic>;
        expect(mobitDiff['account_id'], 'mobit');
        expect(mobitDiff['difference_amount'], -7000);
        expect(mobitDiff['needs_top_up'], isTrue);

        final disciplineMap =
            payload['discipline_report'] as Map<String, dynamic>;
        final violations = disciplineMap['violations'] as List<dynamic>;
        expect(violations, isNotEmpty);
        final aupayViolation = violations.single as Map<String, dynamic>;
        expect(aupayViolation['escape_months'], 12);
        expect(aupayViolation['escape_monthly_payment'], isA<num>());
        expect(
          aupayViolation['escape_plan_label'],
          contains('12ヶ月以内に毎月'),
        );

        final deterministic = service.buildDeterministicSummary(report);
        expect(deterministic, contains('支払差額確認: モビット'));
        expect(deterministic, contains('原因確認・補填の必要あり'));
        expect(deterministic, contains('リボ解消目標: auPayカード'));
        expect(deterministic, contains('12ヶ月以内に毎月'));

        await service.generateSummary(report: report);
        expect(capturedMessage, contains('支払差額ルール'));
        expect(capturedMessage, contains('リボ解消目標ルール'));
      },
    );

    test(
      'deduplicates Markdown tables and implementation_context in AI prompt while keeping 8-section & JSON contract',
      () async {
        final report = _reportWithDeveloperRequests();
        String? capturedMessage;
        final service = AssetManagementAiSummaryService(
          aiEnabled: true,
          chatService: AiHubChatService(
            invoker: (body) async {
              capturedMessage = body['message']?.toString();
              return <String, dynamic>{
                'success': true,
                'text': 'AIが生成した日本語要約です。',
                'provider': 'groq',
              };
            },
          ),
          now: () => DateTime(2026, 6, 12, 12),
        );

        await service.generateSummary(report: report);

        final message = capturedMessage ?? '';
        final fullLegacyPromptLength =
            const AssetManagementInsightPromptBuilder()
                .buildDetailedAdvicePrompt(report)
                .length;
        final payloadMarkerIndex = message.indexOf('## AIに渡す詳細ペイロード');
        expect(payloadMarkerIndex, greaterThan(0));
        final markdownPrefix = message.substring(0, payloadMarkerIndex);

        expect(markdownPrefix.length, lessThan(fullLegacyPromptLength));
        expect(markdownPrefix, contains('## 口座一覧'));
        expect(markdownPrefix, contains('## 負債マスタ詳細'));
        expect(markdownPrefix, contains('## 今月キャッシュフロー'));
        expect(markdownPrefix, isNot(contains('今月支払予定日:')));
        expect(markdownPrefix, isNot(contains('支払前現金:')));
        expect(
          markdownPrefix,
          contains('詳細は詳細ペイロード内 implementation_context を参照'),
        );
        expect(message, contains('1. 確認できている状況'));
        expect(message, contains('8. まとめ'));
        expect(message, contains('ai-new-proposals'));
      },
    );

    test(
      'condenses billing_confirmation_pending_rows and payment_source_missing_rows to ID lists',
      () {
        final service = AssetManagementAiSummaryService(
          now: () => DateTime(2026, 4, 30, 12),
        );
        final payload = service.buildAiDetailedPayload(_report());
        final workbook = payload['workbook'] as Map<String, dynamic>;
        final review = workbook['debt_control_review'] as Map<String, dynamic>;

        expect(review['billing_confirmation_pending_count'], isA<int>());
        expect(review['billing_confirmation_pending_total'], isA<num>());
        expect(
          review['billing_confirmation_pending_rows'],
          isA<List<String>>(),
        );
        expect(review['payment_source_missing_count'], isA<int>());
        expect(review['payment_source_missing_total'], isA<num>());
        expect(review['payment_source_missing_rows'], isA<List<String>>());
      },
    );
  });
}

AssetManagementInsightReport _reportWithDailyTodo({DailyTodoDigest? digest}) {
  const planner = AssetLiabilityPlanningService();
  const insight = AssetManagementInsightService();
  final workbook = planner.buildWorkbook(
    latestSnapshot: const <String, double>{'bank': 50000, 'PayPay': -20000},
    baseDate: DateTime(2026, 7, 31),
  );
  return insight.buildReport(
    workbook: workbook,
    userProfile: _userProfile(),
    minimumSafetyBalance: 10000,
    dailyTodoDigest: digest,
  );
}

AssetManagementInsightReport _reportWithDeveloperRequests() {
  const planner = AssetLiabilityPlanningService();
  const insight = AssetManagementInsightService();
  final workbook = planner.buildWorkbook(
    latestSnapshot: const <String, double>{'bank': 50000, 'PayPay': -20000},
    baseDate: DateTime(2026, 6, 1),
  );
  return insight.buildReport(
    workbook: workbook,
    userProfile: _userProfile(),
    minimumSafetyBalance: 10000,
  );
}

AssetManagementInsightReport _report({DateTime? baseDate}) {
  const planner = AssetLiabilityPlanningService();
  const insight = AssetManagementInsightService();
  final workbook = planner.buildWorkbook(
    latestSnapshot: const <String, double>{'bank': 50000, 'PayPay': -20000},
    baseDate: baseDate ?? DateTime(2026, 5, 1),
    monthlyPaymentOverrides: const <String, double>{'paypay_card': 20000},
    paymentSourceAccountIds: const <String, String>{'paypay_card': 'bank'},
  );
  return insight.buildReport(
    workbook: workbook,
    userProfile: _userProfile(),
    minimumSafetyBalance: 10000,
  );
}

AssetManagementInsightReport _emergencyReport() {
  const planner = AssetLiabilityPlanningService();
  const insight = AssetManagementInsightService();
  final workbook = planner.buildWorkbook(
    latestSnapshot: const <String, double>{'bank': 50000, 'PayPay': -200000},
    baseDate: DateTime(2026, 5, 28),
    monthlyPaymentOverrides: const <String, double>{'paypay_card': 200000},
    paymentSourceAccountIds: const <String, String>{'paypay_card': 'bank'},
  );
  return insight.buildReport(
    workbook: workbook,
    userProfile: _userProfile(),
    minimumSafetyBalance: 10000,
  );
}

AssetManagementInsightReport _revolvingReport() {
  const planner = AssetLiabilityPlanningService();
  const insight = AssetManagementInsightService();
  final workbook = planner.buildWorkbook(
    latestSnapshot: const <String, double>{
      'cash': 50000,
      'auPayカード': -530163,
      'au': -32152,
    },
    baseDate: DateTime(2026, 6, 1),
    revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
      'aupay_card': AssetLiabilityRevolvingCreditConfig(
        monthlyAmount: 10000,
        creditLimit: 500000,
      ),
    },
    cardBillingAccountIds: const <String, String>{'au': 'aupay_card'},
    cardStatementLines: const <AssetLiabilityCardStatementLine>[
      AssetLiabilityCardStatementLine(
        id: 'l1',
        billingAccountId: 'aupay_card',
        billingAccountName: 'auPayカード',
        postedAt: null,
        description: 'レモンガス',
        amount: 8066,
      ),
    ],
  );
  return insight.buildReport(
    workbook: workbook,
    userProfile: _userProfile(),
    minimumSafetyBalance: 10000,
  );
}

UserProfile _userProfile() {
  return UserProfile(
    userId: 'user-1',
    displayName: 'kanta',
    bio: '借金を減らして生活を立て直したい',
    location: '東京都',
    birthDate: DateTime(1978, 9, 30),
    targetDeathAge: 85,
    gender: '男',
    occupation: '自営業',
    annualIncome: 452815 * 12,
    address: '東京都豊島区',
    education: '大学卒',
    careerHistory: '営業、Web開発、個人事業',
    hobbies: 'AIツール検証、音楽',
    alcoholUse: '時々',
    smokingUse: '吸わない',
    favoriteFoods: 'カレー、焼肉',
  );
}

AssetManagementAiAnalysisHistoryEntry _historyEntry({
  required String summaryText,
}) {
  return AssetManagementAiAnalysisHistoryEntry(
    id: 'history-1',
    requestFingerprint: 'fingerprint-1',
    summaryText: summaryText,
    status: AssetManagementAiSummaryStatus.aiGenerated.name,
    source: 'ai-hub provider.chat_auto / openai',
    generatedAt: DateTime(2026, 4, 30, 12),
    createdAt: DateTime(2026, 4, 30, 12),
    reportBaseDate: DateTime(2026, 4, 30),
    providerChoiceReason: 'test route',
    providerRoute: const <String, dynamic>{'provider': 'openai'},
    inputPayload: const <String, dynamic>{
      'workbook': <String, dynamic>{
        'totals': <String, dynamic>{
          'net_worth': -7261960,
          'liability_total': -7412535,
          'monthly_unpaid_payment_total': 356052,
          'monthly_actual_payment_total': 0,
        },
      },
      'available_money': <String, dynamic>{
        'today': <String, dynamic>{'available_amount': -27337},
        'week': <String, dynamic>{'available_amount': -20000},
        'month': <String, dynamic>{'available_amount': -10000},
      },
    },
  );
}
