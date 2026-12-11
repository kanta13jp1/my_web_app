import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/models/asset_management_ai_analysis_history.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/ai_hub_chat_service.dart';
import 'package:my_web_app/services/asset_liability_monthly_state_store.dart';
import 'package:my_web_app/services/asset_liability_repository.dart';
import 'package:my_web_app/services/asset_management_ai_analysis_history_service.dart';
import 'package:my_web_app/services/asset_management_ai_summary_service.dart';
import 'package:my_web_app/services/asset_management_insight_service.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:my_web_app/services/asset_recurring_fixed_cost_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MonthlyRepository extends SharedPreferencesAssetLiabilityRepository {
  AssetLiabilityMonthlyState state = AssetLiabilityMonthlyState(
    incomePlans: <AssetLiabilityIncomePlan>[
      AssetLiabilityIncomePlan(
        id: 'synthetic-income',
        date: DateTime(2026, 9, 5),
        name: 'Synthetic salary',
        amount: 40000,
        destinationAccountId: 'bank',
        destinationAccountName: 'bank',
        received: false,
      ),
    ],
  );

  @override
  Future<AssetLiabilityMonthlyState> loadMonth(DateTime month) async {
    return state;
  }

  @override
  Future<void> saveMonth({
    required DateTime month,
    required AssetLiabilityMonthlyState state,
  }) async {
    this.state = state;
  }
}

class _CalendarCountingRepository extends _MonthlyRepository {
  int saveCalls = 0;

  @override
  Future<void> saveMonth({
    required DateTime month,
    required AssetLiabilityMonthlyState state,
  }) async {
    saveCalls++;
    await super.saveMonth(month: month, state: state);
  }
}

class _DelayedMonthlyRepository extends _MonthlyRepository {
  final restored = Completer<AssetLiabilityMonthlyState>();
  int loads = 0;
  int failures = 0;
  bool failRestoration = false;
  bool ownershipCurrent = true;

  @override
  bool isMonthVerifiedForAi(DateTime month) => ownershipCurrent;

  @override
  Future<Map<String, int>> loadDebtPaymentDayOverrides() async {
    return <String, int>{'synthetic debt': 5};
  }

  @override
  Future<AssetLiabilityMonthlyState> loadMonth(DateTime month) async {
    loads++;
    final state = await restored.future;
    if (failRestoration) {
      failures++;
      throw StateError('synthetic restore failed');
    }
    return state;
  }
}

class _CountingHistory extends _EmptyHistory {
  int reads = 0;
  int saves = 0;

  @override
  Future<AssetManagementAiAnalysisHistoryEntry?> loadLatestForBaseDate({
    required String reportBaseDate,
  }) async {
    reads++;
    return null;
  }

  @override
  Future<void> saveResult({
    required AssetManagementAiSummaryResult result,
    required AssetManagementInsightReport report,
    required String requestFingerprint,
  }) async {
    saves++;
  }
}

class _EmptyHistory extends AssetManagementAiAnalysisHistoryService {
  @override
  Future<List<AssetManagementAiAnalysisHistoryEntry>> loadRecent({
    int limit = 5,
  }) async {
    return <AssetManagementAiAnalysisHistoryEntry>[];
  }

  @override
  Future<AssetManagementAiAnalysisHistoryEntry?> loadLatestForBaseDate({
    required String reportBaseDate,
  }) async {
    return null;
  }

  @override
  Future<void> saveResult({
    required AssetManagementAiSummaryResult result,
    required AssetManagementInsightReport report,
    required String requestFingerprint,
  }) async {}
}

class _StaleHistory extends _EmptyHistory {
  AssetManagementAiAnalysisHistoryEntry? firstSaved;
  int reads = 0;

  @override
  Future<AssetManagementAiAnalysisHistoryEntry?> loadLatestForBaseDate({
    required String reportBaseDate,
  }) async {
    reads++;
    return firstSaved;
  }

  @override
  Future<void> saveResult({
    required AssetManagementAiSummaryResult result,
    required AssetManagementInsightReport report,
    required String requestFingerprint,
  }) async {
    // Model a history store whose newest visible record is still the old one.
    firstSaved ??= AssetManagementAiAnalysisHistoryEntry(
      id: 'synthetic-history',
      requestFingerprint: requestFingerprint,
      summaryText: result.text,
      status: result.status.name,
      source: result.source,
      generatedAt: result.generatedAt,
      createdAt: result.generatedAt,
      reportBaseDate: report.workbook.baseDate,
      providerChoiceReason: null,
      providerRoute: const <String, dynamic>{},
      inputPayload: result.payload,
    );
  }
}

class _ControlledAi extends AssetManagementAiSummaryService {
  _ControlledAi() : super(aiEnabled: true);

  final requests = <AssetManagementInsightReport>[];
  final responses = <Completer<AssetManagementAiSummaryResult>>[];

  @override
  Future<AssetManagementAiSummaryResult> generateSummary({
    required AssetManagementInsightReport report,
    List<AssetManagementAiAnalysisHistoryEntry> previousAnalyses =
        const <AssetManagementAiAnalysisHistoryEntry>[],
    Map<String, Map<String, dynamic>> existingDeveloperIssuesByTitle =
        const <String, Map<String, dynamic>>{},
  }) {
    requests.add(report);
    final response = Completer<AssetManagementAiSummaryResult>();
    responses.add(response);
    return response.future;
  }

  void complete(
    int index,
    String text, {
    List<AssetManagementDeveloperRequest> proposals = const [],
  }) {
    responses[index].complete(
      AssetManagementAiSummaryResult(
        status: AssetManagementAiSummaryStatus.aiGenerated,
        text: text,
        source: 'synthetic provider',
        errorMessage: null,
        generatedAt: DateTime(2026, 9, 6, 12),
        payload: buildPayload(requests[index]),
        aiDeveloperRequests: proposals,
      ),
    );
  }
}

/// AI アシスタント節は管理ボードの「履歴とレポート」グループ
/// (初期折りたたみ) の中へ移った。節の構築が AI 要約生成のトリガーに
/// なるため、シナリオの待機前にグループを展開しておく。
Future<void> _ensureBoardHistoryGroupExpanded(WidgetTester tester) async {
  final tile = find.byKey(const Key('asset_board_group_history'));
  if (tile.evaluate().isEmpty) return;
  final controller = tester.widget<ExpansionTile>(tile).controller;
  if (controller != null && controller.isExpanded) return;
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  await _ensureBoardHistoryGroupExpanded(tester);
  for (var attempt = 0; attempt < 100 && !ready(); attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(ready(), isTrue, reason: 'Expected UI transition within ten seconds');
}

void main({
  void Function(String direction, String phase, FlutterErrorDetails details)?
      onCalendarOverflow,
}) {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'http://127.0.0.1:9999',
      publishableKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });

  testWidgets('provider failure displays the fallback in the real summary',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'asset_management_display_mode_v1': 'full',
    });
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
    AiHubChatQuotaGuard.resetForTesting();
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var calls = 0;
    final service = AssetManagementAiSummaryService(
      aiEnabled: true,
      chatService: AiHubChatService(
        invoker: (_) async {
          calls++;
          throw StateError('synthetic provider failure');
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          assetLiabilityRepository: _MonthlyRepository(),
          aiSummaryService: service,
          aiAnalysisHistoryService: _EmptyHistory(),
          debugNow: DateTime(2026, 9, 6, 12),
          debugInitialAssetData: const <String, Map<String, double>>{
            '2026-09-06': <String, double>{
              'bank': 30000,
              'synthetic debt': -10000,
            },
          },
        ),
      ),
    );
    final summary = find.byWidgetPredicate(
      (widget) => widget is MarkdownBody && widget.data.startsWith('## 1. 現状'),
    );
    await _pumpUntil(tester, () => calls > 0 && summary.evaluate().isNotEmpty);
    final markdown = tester.widget<MarkdownBody>(summary);
    for (var section = 1; section <= 8; section++) {
      expect(markdown.data, contains('## $section. '));
    }
    expect(
      find.descendant(of: summary, matching: find.byType(RichText)),
      findsWidgets,
    );
    expect(find.textContaining('使用可能額', findRichText: true), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  for (final paid in <bool>[false, true]) {
    testWidgets('paid actual amount reaches AI report: $paid', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_management_display_mode_v1': 'full',
      });
      AssetSyncDirtyKeysStore.resetWriteLockForTest();
      AssetRecurringTombstoneSyncService.resetSharedForTest();
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _MonthlyRepository()
        ..state = AssetLiabilityMonthlyState(
          paymentOverrides: const <String, double>{'モビット': 5000},
          actualPaymentAmounts: const <String, double>{'モビット': 15000},
          annualRateOverrides: const <String, double>{'mobit': 0.15},
          paidAccountNames: paid ? const <String>{'モビット'} : const <String>{},
        );
      final ai = _ControlledAi();
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            assetLiabilityRepository: repository,
            aiSummaryService: ai,
            aiAnalysisHistoryService: _EmptyHistory(),
            debugNow: DateTime(2026, 9, 14, 12),
            debugInitialAssetData: const <String, Map<String, double>>{
              '2026-09-14': <String, double>{'bank': 500000, 'モビット': -100000},
            },
          ),
        ),
      );
      await _pumpUntil(tester, () => ai.requests.isNotEmpty);
      final row = ai.requests.last.workbook.debtMasterRows
          .singleWhere((row) => row.name == 'モビット');
      expect(row.scheduledPaymentAmount, 5000);
      expect(row.monthlyInterestEstimate, closeTo(1250, 0.001));
      expect(row.principalPaymentEstimate, closeTo(paid ? 13750 : 3750, 0.001));
      expect(
        row.balanceAfterPaymentEstimate,
        closeTo(paid ? -86250 : -96250, 0.001),
      );
      ai.complete(0, 'Synthetic paid amount report');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    });
  }

  for (final mode in <int>[0, 1, 2]) {
    final failRestoration = mode == 1;
    final ownershipChanges = mode == 2;
    testWidgets(
      failRestoration
          ? 'failed monthly restoration never generates or saves AI input'
          : ownershipChanges
              ? 'changed user never displays or saves an in-flight AI response'
              : 'slow monthly restoration blocks automatic and manual AI input',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1': 'full',
        });
        AssetSyncDirtyKeysStore.resetWriteLockForTest();
        AssetRecurringTombstoneSyncService.resetSharedForTest();
        await tester.binding.setSurfaceSize(const Size(1600, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final repository = _DelayedMonthlyRepository();
        final ai = _ControlledAi();
        final history = _CountingHistory();
        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              assetLiabilityRepository: repository,
              aiSummaryService: ai,
              aiAnalysisHistoryService: history,
              debugNow: DateTime(2026, 9, 6, 12),
              debugInitialAssetData: const <String, Map<String, double>>{
                '2026-09-06': <String, double>{
                  'bank': 30000,
                  'synthetic debt': -10000,
                },
              },
            ),
          ),
        );
        await _pumpUntil(tester, () => repository.loads > 0);
        // Longer than the old 2.5-second debounce, with an unresolved loader.
        for (var frame = 0; frame < 60; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(ai.requests, isEmpty);
        expect(history.reads, 0);
        expect(history.saves, 0);
        final updateButton = find.ancestor(
          of: find.text('AI要約を更新'),
          matching: find.byType(OutlinedButton),
        );
        expect(tester.widget<OutlinedButton>(updateButton).onPressed, isNull);
        if (failRestoration) {
          // Raise the error in the requesting widget's error zone. A failed
          // Completer created in the test zone cannot cross error-zone boundaries.
          repository.failRestoration = true;
          repository.restored.complete(const AssetLiabilityMonthlyState());
          for (var frame = 0; frame < 60; frame++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(repository.failures, 1);
          expect(ai.requests, isEmpty);
          expect(history.reads, 0);
          expect(history.saves, 0);
          expect(tester.widget<OutlinedButton>(updateButton).onPressed, isNull);
        } else {
          repository.restored.complete(
            const AssetLiabilityMonthlyState(
              paymentOverrides: <String, double>{'synthetic debt': 1000},
              paidAccountNames: <String>{'synthetic debt'},
              actualPaymentAmounts: <String, double>{'synthetic debt': 1000},
            ),
          );
          await _pumpUntil(tester, () => ai.requests.isNotEmpty);
          expect(ai.requests, hasLength(1));
          final debt = ai.requests.single.workbook.debtMasterRows.singleWhere(
            (row) => row.name == 'synthetic debt',
          );
          expect(debt.paid, isTrue);
          expect(ai.requests.single.workbook.monthlyActualPaymentTotal, 1000);
          if (ownershipChanges) repository.ownershipCurrent = false;
          ai.complete(0, 'Restored synthetic payment is paid');
          if (ownershipChanges) {
            for (var frame = 0; frame < 60; frame++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(history.saves, 0);
            expect(
              find.textContaining('Restored synthetic payment is paid'),
              findsNothing,
            );
          } else {
            await _pumpUntil(tester, () => history.saves == 1);
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 3));
      },
    );
  }

  testWidgets('received income removes old AI prose before regeneration', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'asset_management_display_mode_v1': 'full',
    });
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? clipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardText =
              (call.arguments as Map<Object?, Object?>)['text']?.toString();
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    final repository = _MonthlyRepository();
    final ai = _ControlledAi();
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          assetLiabilityRepository: repository,
          aiSummaryService: ai,
          aiAnalysisHistoryService: _EmptyHistory(),
          debugNow: DateTime(2026, 9, 6, 12),
          debugInitialAssetData: const <String, Map<String, double>>{
            '2026-09-06': <String, double>{'bank': 30000},
          },
        ),
      ),
    );
    await _pumpUntil(tester, () => ai.responses.isNotEmpty);
    expect(ai.requests.first.workbook.incomePlans.single.received, isFalse);
    const oldProposalTitle = 'Synthetic obsolete receipt proposal';
    ai.complete(
      0,
      'Old synthetic income is unreceived',
      proposals: const <AssetManagementDeveloperRequest>[
        AssetManagementDeveloperRequest(
          title: oldProposalTitle,
          description: 'Synthetic proposal for the previous receipt state.',
          severity: AssetManagementInsightSeverity.warning,
        ),
      ],
    );
    final oldText = find.text(
      'Old synthetic income is unreceived',
      findRichText: true,
    );
    await _pumpUntil(tester, () => oldText.evaluate().isNotEmpty);
    final oldProposal = find.text(oldProposalTitle);
    await _pumpUntil(tester, () => oldProposal.evaluate().isNotEmpty);
    expect(oldProposal, findsOneWidget);
    final copy = find.text('分析結果をコピー');
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    expect(clipboardText, 'Old synthetic income is unreceived');
    final received = find.byKey(
      const Key('asset_income_received_synthetic-income'),
    );
    await tester.ensureVisible(received);
    await tester.tap(received);
    await tester.pump();
    expect(oldText, findsNothing);
    expect(oldProposal, findsNothing);
    clipboardText = null;
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    expect(clipboardText, isNotNull);
    expect(clipboardText, isNot(isEmpty));
    expect(
      clipboardText,
      isNot(contains('Old synthetic income is unreceived')),
    );
    await _pumpUntil(tester, () => ai.responses.length == 2);
    expect(ai.requests.last.workbook.incomePlans.single.received, isTrue);
    expect(repository.state.incomePlans.single.received, isTrue);
    ai.complete(1, 'Current synthetic income is received');
    final newText = find.text(
      'Current synthetic income is received',
      findRichText: true,
    );
    await _pumpUntil(tester, () => newText.evaluate().isNotEmpty);
    expect(oldText, findsNothing);
    expect(oldProposal, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
  testWidgets('a late old response stays hidden after a receipt edit', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'asset_management_display_mode_v1': 'full',
    });
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _MonthlyRepository();
    final ai = _ControlledAi();
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          assetLiabilityRepository: repository,
          aiSummaryService: ai,
          aiAnalysisHistoryService: _EmptyHistory(),
          debugNow: DateTime(2026, 9, 6, 12),
          debugInitialAssetData: const <String, Map<String, double>>{
            '2026-09-06': <String, double>{'bank': 30000},
          },
        ),
      ),
    );
    await _pumpUntil(tester, () => ai.responses.isNotEmpty);
    expect(ai.requests.first.workbook.incomePlans.single.received, isFalse);
    final received = find.byKey(
      const Key('asset_income_received_synthetic-income'),
    );
    await tester.ensureVisible(received);
    await tester.tap(received);
    await tester.pump();
    await _pumpUntil(
      tester,
      () => repository.state.incomePlans.single.received,
    );
    ai.complete(0, 'Late obsolete income is unreceived');
    final obsolete = find.text(
      'Late obsolete income is unreceived',
      findRichText: true,
    );
    // Check every frame while the new request is scheduled: old output must
    // never flash as current merely because its request finished last.
    for (var frame = 0; frame < 100 && ai.responses.length < 2; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(obsolete, findsNothing);
    }
    expect(ai.responses, hasLength(2));
    expect(ai.requests.last.workbook.incomePlans.single.received, isTrue);
    ai.complete(1, 'Fresh synthetic income is received');
    final fresh = find.text(
      'Fresh synthetic income is received',
      findRichText: true,
    );
    await _pumpUntil(tester, () => fresh.evaluate().isNotEmpty);
    expect(obsolete, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('failed regeneration keeps fallback and retry recovers', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'asset_management_display_mode_v1': 'full',
    });
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? clipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardText =
              (call.arguments as Map<Object?, Object?>)['text']?.toString();
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    final repository = _MonthlyRepository();
    final ai = _ControlledAi();
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          assetLiabilityRepository: repository,
          aiSummaryService: ai,
          aiAnalysisHistoryService: _EmptyHistory(),
          debugNow: DateTime(2026, 9, 6, 12),
          debugInitialAssetData: const <String, Map<String, double>>{
            '2026-09-06': <String, double>{'bank': 30000},
          },
        ),
      ),
    );
    await _pumpUntil(tester, () => ai.responses.isNotEmpty);
    expect(ai.requests.first.workbook.incomePlans.single.received, isFalse);
    ai.complete(0, 'Old synthetic income is unreceived');
    final oldText = find.text(
      'Old synthetic income is unreceived',
      findRichText: true,
    );
    await _pumpUntil(tester, () => oldText.evaluate().isNotEmpty);
    final copy = find.text('分析結果をコピー');
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    expect(clipboardText, 'Old synthetic income is unreceived');
    final received = find.byKey(
      const Key('asset_income_received_synthetic-income'),
    );
    await tester.ensureVisible(received);
    await tester.tap(received);
    await tester.pump();
    expect(oldText, findsNothing);
    clipboardText = null;
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    expect(clipboardText, isNotNull);
    expect(clipboardText, isNot(isEmpty));
    expect(
      clipboardText,
      isNot(contains('Old synthetic income is unreceived')),
    );
    await _pumpUntil(tester, () => ai.responses.length == 2);
    expect(ai.requests.last.workbook.incomePlans.single.received, isTrue);
    expect(repository.state.incomePlans.single.received, isTrue);
    ai.responses[1].complete(
      AssetManagementAiSummaryResult(
        status: AssetManagementAiSummaryStatus.fallback,
        text: ai.buildDeterministicSummary(ai.requests[1]),
        source: 'deterministic fallback / ai-hub failed',
        errorMessage: 'Synthetic provider unavailable',
        generatedAt: DateTime(2026, 9, 6, 12),
        payload: ai.buildPayload(ai.requests[1]),
      ),
    );
    final failure = find.text('Synthetic provider unavailable');
    await _pumpUntil(tester, () => failure.evaluate().isNotEmpty);
    expect(oldText, findsNothing);
    clipboardText = null;
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    expect(clipboardText, ai.buildDeterministicSummary(ai.requests[1]).trim());
    final retry = find.text('AI要約を更新');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await _pumpUntil(tester, () => ai.responses.length == 3);
    expect(ai.requests.last.workbook.incomePlans.single.received, isTrue);
    ai.complete(2, 'Current synthetic income is received');
    final newText = find.text(
      'Current synthetic income is received',
      findRichText: true,
    );
    await _pumpUntil(tester, () => newText.evaluate().isNotEmpty);
    expect(oldText, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('page remount rejects an obsolete persisted summary', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'asset_management_display_mode_v1': 'full',
    });
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? clipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardText =
              (call.arguments as Map<Object?, Object?>)['text']?.toString();
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    final repository = _MonthlyRepository();
    final ai = _ControlledAi();
    final history = _StaleHistory();
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          assetLiabilityRepository: repository,
          aiSummaryService: ai,
          aiAnalysisHistoryService: history,
          debugNow: DateTime(2026, 9, 6, 12),
          debugInitialAssetData: const <String, Map<String, double>>{
            '2026-09-06': <String, double>{'bank': 30000},
          },
        ),
      ),
    );
    await _pumpUntil(tester, () => ai.responses.isNotEmpty);
    expect(ai.requests.first.workbook.incomePlans.single.received, isFalse);
    ai.complete(0, 'Old synthetic income is unreceived');
    final oldText = find.text(
      'Old synthetic income is unreceived',
      findRichText: true,
    );
    await _pumpUntil(tester, () => oldText.evaluate().isNotEmpty);
    final copy = find.text('分析結果をコピー');
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    expect(clipboardText, 'Old synthetic income is unreceived');
    final received = find.byKey(
      const Key('asset_income_received_synthetic-income'),
    );
    await tester.ensureVisible(received);
    await tester.tap(received);
    await tester.pump();
    expect(oldText, findsNothing);
    clipboardText = null;
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    expect(clipboardText, isNotNull);
    expect(clipboardText, isNot(isEmpty));
    expect(
      clipboardText,
      isNot(contains('Old synthetic income is unreceived')),
    );
    await _pumpUntil(tester, () => ai.responses.length == 2);
    expect(ai.requests.last.workbook.incomePlans.single.received, isTrue);
    expect(repository.state.incomePlans.single.received, isTrue);
    ai.complete(1, 'Current synthetic income is received');
    final newText = find.text(
      'Current synthetic income is received',
      findRichText: true,
    );
    await _pumpUntil(tester, () => newText.evaluate().isNotEmpty);
    expect(oldText, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    expect(
      history.firstSaved?.summaryText,
      'Old synthetic income is unreceived',
    );
    final previousReads = history.reads;
    final reloadedAi = _ControlledAi();
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          assetLiabilityRepository: repository,
          aiSummaryService: reloadedAi,
          aiAnalysisHistoryService: history,
          debugNow: DateTime(2026, 9, 6, 12),
          debugInitialAssetData: const <String, Map<String, double>>{
            '2026-09-06': <String, double>{'bank': 30000},
          },
        ),
      ),
    );
    for (var frame = 0; frame < 100 && reloadedAi.responses.isEmpty; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(oldText, findsNothing);
    }
    expect(history.reads, greaterThan(previousReads));
    expect(reloadedAi.responses, hasLength(1));
    expect(
      reloadedAi.requests.single.workbook.incomePlans.single.received,
      isTrue,
    );
    expect(tester.widget<Checkbox>(received).value, isTrue);
    reloadedAi.complete(0, 'Reloaded current income is received');
    final reloadedText = find.text(
      'Reloaded current income is received',
      findRichText: true,
    );
    await _pumpUntil(tester, () => reloadedText.evaluate().isNotEmpty);
    expect(oldText, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  for (final scenario in <({String name, Size size, double scale})>[
    (name: 'desktop', size: const Size(1600, 1000), scale: 1),
    (name: 'narrow large text', size: const Size(360, 800), scale: 2),
  ]) {
    testWidgets('available amount explanation: ${scenario.name}', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_management_display_mode_v1': 'full',
      });
      AssetSyncDirtyKeysStore.resetWriteLockForTest();
      AssetRecurringTombstoneSyncService.resetSharedForTest();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = scenario.size;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final repository = _MonthlyRepository();
      final ai = _ControlledAi();
      expect(Supabase.instance.client.auth.currentUser, isNull);
      final previousErrorHandler = FlutterError.onError;
      if (previousErrorHandler == null) {
        throw StateError('test error handler unavailable');
      }
      final semantics = tester.ensureSemantics();
      var flexOverflow = 0;
      var otherFlutter = 0;
      var otherError = 0;
      var observerError = 0;
      FlutterError.onError = (details) {
        try {
          final error = details.exception;
          if (error is FlutterError) {
            final description = error.toString();
            if (description.contains('RenderFlex') &&
                description.contains('overflowed by')) {
              flexOverflow++;
            } else {
              otherFlutter++;
            }
          } else {
            otherError++;
          }
        } catch (_) {
          observerError++;
        } finally {
          previousErrorHandler(details);
        }
      };
      try {
        try {
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scenario.scale)),
                child: child!,
              ),
              home: AssetManagementPage(
                assetLiabilityRepository: repository,
                aiSummaryService: ai,
                aiAnalysisHistoryService: _EmptyHistory(),
                debugNow: DateTime(2026, 9, 6, 12),
                debugInitialAssetData: const <String, Map<String, double>>{
                  '2026-09-06': <String, double>{'bank': 30000},
                },
              ),
            ),
          );
          final explanation = find.textContaining(
            '計算に取り込まれた台帳の未払いの直接支払',
            skipOffstage: false,
          );
          await _pumpUntil(
            tester,
            () => explanation.evaluate().isNotEmpty || ai.responses.isNotEmpty,
          );
          if (ai.responses.isNotEmpty) {
            ai.complete(0, 'Synthetic explanation test');
          }
          await _pumpUntil(tester, () => explanation.evaluate().isNotEmpty);
          await tester.ensureVisible(explanation);
          await tester.pump();
          expect(explanation, findsOneWidget);
          final context = tester.element(explanation);
          expect(
            MediaQuery.textScalerOf(context).scale(10),
            closeTo(10 * scenario.scale, 0.001),
          );
          expect(
            MediaQuery.sizeOf(context).width,
            closeTo(scenario.size.width, 0.001),
          );
          final text = tester.widget<Text>(explanation).data!;
          expect(text, contains('今週は基準日から日曜まで'));
          expect(text, contains('暦月ではありません'));
          expect(text, contains('給与日設定は使いません'));
          expect(text, contains('貯蓄計画は別途反映しません'));
          expect(text, contains('証券等はすぐに使える現金とは限りません'));
          final rect = tester.getRect(explanation);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(scenario.size.width));
          expect(
            find.bySemanticsLabel(RegExp('計算に取り込まれた台帳の未払いの直接支払')),
            findsWidgets,
          );
          expect(tester.takeException(), isNull);
        } finally {
          for (var index = 0; index < ai.responses.length; index++) {
            if (!ai.responses[index].isCompleted) {
              ai.complete(index, 'Synthetic explanation test');
            }
          }
          await tester.pump();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 3));
        }
        expect(tester.takeException(), isNull);
      } finally {
        try {
          semantics.dispose();
        } finally {
          FlutterError.onError = previousErrorHandler;
          debugPrint(
            'synthetic-errors flex=$flexOverflow flutter=$otherFlutter '
            'other=$otherError observer=$observerError',
          );
        }
      }
    });
  }
  for (final direction in [TextDirection.ltr, TextDirection.rtl]) {
    testWidgets('expanded calendar scrolls and selects a day: $direction',
        (tester) async {
      final previousErrorHandler = FlutterError.onError;
      if (previousErrorHandler == null) {
        throw StateError('test error handler unavailable');
      }
      var phase = 'setup';
      FlutterError.onError = (details) {
        try {
          final error = details.exception;
          if (error is FlutterError &&
              error.toString().contains('RenderFlex') &&
              error.toString().contains('overflowed by')) {
            onCalendarOverflow?.call(direction.toString(), phase, details);
            debugPrintSynchronously(
              'calendar-overflow direction=$direction phase=$phase\n'
              '${details.toString()}',
            );
          }
        } catch (_) {
          // Do not let diagnostic formatting alter the test result.
        } finally {
          previousErrorHandler(details);
        }
      };
      try {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1': 'full',
        });
        AssetSyncDirtyKeysStore.resetWriteLockForTest();
        AssetRecurringTombstoneSyncService.resetSharedForTest();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final repository = _CalendarCountingRepository();
        try {
          expect(Supabase.instance.client.auth.currentUser, isNull);
          phase = 'setup/pumpWidget';
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => Directionality(
                textDirection: direction,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(2),
                  ),
                  child: child!,
                ),
              ),
              home: AssetManagementPage(
                assetLiabilityRepository: repository,
                aiSummaryService: _ControlledAi(),
                aiAnalysisHistoryService: _EmptyHistory(),
                debugNow: DateTime(2026, 9, 6, 12),
                debugCalendarNow: DateTime(2026, 9, 6, 12),
                debugInitialAssetData: const <String, Map<String, double>>{
                  '2026-09-06': <String, double>{'bank': 30000},
                },
              ),
            ),
          );
          final scroll =
              find.byKey(const Key('asset_calendar_expanded_scroll'));
          phase = 'wait/scroll-visible';
          await _pumpUntil(tester, () => scroll.evaluate().isNotEmpty);
          phase = 'scroll/ensure-visible';
          await tester.ensureVisible(scroll);
          await tester.pump();
          final controller =
              tester.widget<SingleChildScrollView>(scroll).controller!;
          expect(controller.position.maxScrollExtent, greaterThan(0));
          phase = 'scroll/drag';
          await tester.drag(
            scroll,
            Offset(direction == TextDirection.ltr ? -600 : 600, 0),
          );
          phase = 'pump/after-drag';
          await tester.pump(const Duration(milliseconds: 500));
          expect(controller.offset, greaterThan(0));

          final day = find.byKey(const Key('asset_calendar_day_5'));
          expect(day, findsOneWidget);
          final viewportRect = tester.getRect(scroll);
          final dayRect = tester.getRect(day);
          expect(dayRect.left, greaterThanOrEqualTo(viewportRect.left - 1));
          expect(dayRect.right, lessThanOrEqualTo(viewportRect.right + 1));
          phase = 'scroll/ensure-day';
          await tester.ensureVisible(day);
          await tester.pump();
          final savesBeforeSelection = repository.saveCalls;
          phase = 'tap/day';
          await tester.tap(day);
          phase = 'pump/after-tap';
          await tester.pump();
          phase = 'wait/after-tap';
          await tester.pump(const Duration(seconds: 3));
          expect(find.text('9月5日 のイベント'), findsOneWidget);
          expect(repository.saveCalls, savesBeforeSelection);
          expect(Supabase.instance.client.auth.currentUser, isNull);
          expect(tester.takeException(), isNull);
        } finally {
          phase = 'cleanup';
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 3));
        }
      } finally {
        FlutterError.onError = previousErrorHandler;
      }
    });
  }
  testWidgets(
      'last billing edit persists, excludes plans and clear restores them',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'asset_management_display_mode_v1': 'full',
    });
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const cost = AssetRecurringFixedCost(
      id: 'synthetic-billing',
      name: 'Synthetic recurring bill',
      amount: 600,
      paymentDay: 20,
      sourceAccountId: 'bank',
    );
    const store = AssetRecurringFixedCostStore();
    final repository = _MonthlyRepository();
    final ai = _ControlledAi();
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          assetLiabilityRepository: repository,
          aiSummaryService: ai,
          aiAnalysisHistoryService: _EmptyHistory(),
          debugNow: DateTime(2026, 9, 6, 12),
          debugInitialRecurringFixedCosts: const <AssetRecurringFixedCost>[
            cost,
          ],
          debugInitialAssetData: const <String, Map<String, double>>{
            '2026-09-06': <String, double>{'bank': 30000},
          },
        ),
      ),
    );
    await _pumpUntil(tester, () => ai.requests.isNotEmpty);
    expect(
      ai.requests.first.workbook.debtMasterRows.map((row) => row.name),
      contains('Synthetic recurring bill'),
    );
    ai.complete(0, 'Synthetic bill is currently planned');
    await tester.pump(const Duration(milliseconds: 100));
    final edit = find.byTooltip('Synthetic recurring bill を編集');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await _pumpUntil(
      tester,
      () => find
          .byKey(const Key('recurring_last_billing_date'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 300));
    final date = find.byKey(const Key('recurring_last_billing_date'));
    await tester.enterText(date, '2026-08-20');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await _pumpUntil(tester, () => ai.requests.length == 2);
    expect(
      ai.requests.last.workbook.debtMasterRows.map((row) => row.name),
      isNot(contains('Synthetic recurring bill')),
    );
    final saved = await store.load();
    expect(
      saved.singleWhere((row) => row.id == cost.id).lastBillingDate,
      DateTime(2026, 8, 20),
    );
    ai.complete(1, 'Synthetic bill ended before this cycle');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await _pumpUntil(
      tester,
      () => find
          .byKey(const Key('recurring_last_billing_date'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<TextFormField>(date).controller!.text, '2026-08-20');
    await tester.enterText(date, '');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await _pumpUntil(tester, () => ai.requests.length == 3);
    expect(
      ai.requests.last.workbook.debtMasterRows.map((row) => row.name),
      contains('Synthetic recurring bill'),
    );
    final cleared = await store.load();
    expect(
      cleared.singleWhere((row) => row.id == cost.id).lastBillingDate,
      isNull,
    );
    ai.complete(2, 'Synthetic planned billing restored');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('contract rate survives save and remount into AI interest input',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'asset_management_display_mode_v1': 'full',
    });
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
    await tester.binding.setSurfaceSize(const Size(1600, 3200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _MonthlyRepository();
    final ai = _ControlledAi();
    Widget page(_ControlledAi provider) => MaterialApp(
          home: AssetManagementPage(
            assetLiabilityRepository: repository,
            aiSummaryService: provider,
            aiAnalysisHistoryService: _EmptyHistory(),
            debugNow: DateTime(2026, 9, 6, 12),
            debugInitialAssetData: const <String, Map<String, double>>{
              '2026-09-06': <String, double>{
                'bank': 30000,
                'モビット': -120000,
              },
            },
          ),
        );
    await tester.pumpWidget(page(ai));
    await _pumpUntil(tester, () => ai.requests.isNotEmpty);
    final initialDebt = ai.requests.single.workbook.debtMasterRows
        .singleWhere((row) => row.id == 'mobit');
    expect(initialDebt.annualRate, 0.15);
    ai.complete(0, 'Synthetic initial rate');
    await _pumpUntil(
      tester,
      () => find
          .text('Synthetic initial rate', findRichText: true)
          .evaluate()
          .isNotEmpty,
    );
    final rateField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.helperText == '契約書の年利を入力（証跡は任意）',
    );
    expect(rateField, findsOneWidget);
    await tester.ensureVisible(rateField);
    await tester.enterText(rateField, '12');
    await _pumpUntil(
      tester,
      () => repository.state.annualRateOverrides['mobit'] == 0.12,
    );
    await _pumpUntil(tester, () => ai.requests.length == 2);
    final updatedDebt = ai.requests.last.workbook.debtMasterRows
        .singleWhere((row) => row.id == 'mobit');
    expect(updatedDebt.annualRate, 0.12);
    expect(updatedDebt.monthlyInterestEstimate, closeTo(1200, 0.001));
    expect(
      find.text('Synthetic initial rate', findRichText: true),
      findsNothing,
    );
    ai.complete(1, 'Synthetic confirmed rate');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    final reloadedAi = _ControlledAi();
    await tester.pumpWidget(page(reloadedAi));
    await _pumpUntil(tester, () => reloadedAi.requests.isNotEmpty);
    final restoredDebt = reloadedAi.requests.single.workbook.debtMasterRows
        .singleWhere((row) => row.id == 'mobit');
    expect(restoredDebt.annualRate, 0.12);
    expect(restoredDebt.monthlyInterestEstimate, closeTo(1200, 0.001));
    expect(repository.state.annualRateOverrides['mobit'], 0.12);
    reloadedAi.complete(0, 'Synthetic reloaded rate');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
}
