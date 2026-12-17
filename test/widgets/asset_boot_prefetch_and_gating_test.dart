import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/models/asset_management_ai_analysis_history.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_management_ai_analysis_history_service.dart';
import 'package:my_web_app/services/asset_management_ai_summary_service.dart';
import 'package:my_web_app/services/asset_management_insight_service.dart';
import 'package:my_web_app/services/asset_recurring_fixed_cost_store.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:my_web_app/services/asset_waste_training_ai_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _EmptyAiHistoryService extends AssetManagementAiAnalysisHistoryService {
  @override
  Future<List<AssetManagementAiAnalysisHistoryEntry>> loadRecent({
    int limit = 5,
  }) async {
    return const <AssetManagementAiAnalysisHistoryEntry>[];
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

class _SpyAiSummaryService extends AssetManagementAiSummaryService {
  _SpyAiSummaryService() : super(aiEnabled: true);

  final List<AssetManagementInsightReport> requests =
      <AssetManagementInsightReport>[];

  @override
  Future<AssetManagementAiSummaryResult> generateSummary({
    required AssetManagementInsightReport report,
    List<AssetManagementAiAnalysisHistoryEntry> previousAnalyses =
        const <AssetManagementAiAnalysisHistoryEntry>[],
    Map<String, Map<String, dynamic>> existingDeveloperIssuesByTitle =
        const <String, Map<String, dynamic>>{},
  }) async {
    requests.add(report);
    return AssetManagementAiSummaryResult(
      status: AssetManagementAiSummaryStatus.aiGenerated,
      text: 'テスト用AI要約',
      source: 'test-ai',
      errorMessage: null,
      generatedAt: DateTime(2026, 9, 28, 12),
      payload: buildPayload(report),
    );
  }
}

class _SpyWasteTrainingAiService extends AssetWasteTrainingAiService {
  int calls = 0;

  @override
  Future<AssetWasteTrainingAiReview> generateReview(
    AssetWasteTrainingSnapshot snapshot,
  ) async {
    calls++;
    return AssetWasteTrainingAiReview(
      summary: 'テスト用浪費抑制レビュー',
      source: 'test-waste-ai',
      generatedAt: DateTime(2026, 9, 28, 12),
    );
  }
}

Future<void> _expandExpansionTileByKey(WidgetTester tester, Key key) async {
  final tile = find.byKey(key);
  if (tile.evaluate().isEmpty) return;
  final controller = tester.widget<ExpansionTile>(tile).controller;
  if (controller != null && controller.isExpanded) return;
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _pumpFrames(WidgetTester tester, {int count = 15}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 起動時の非同期チェーン (プリフェッチ→復元→ミラー/AI デバウンス) が
/// 収束するまでポンプする。固定フレーム数では実行ごとに収束タイミングが
/// ぶれて不安定になるため、条件が満たされるまで (上限付きで) 待つ。
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxFrames = 600,
}) async {
  var frames = 0;
  while (!condition() && frames < maxFrames) {
    await tester.pump(const Duration(milliseconds: 100));
    frames++;
  }
}

/// AI 自動生成の完了まで待つ。生成パイプラインは事前の core-hub 照合
/// (Supabase Functions) を挟み、その JSON エンコードは
/// yet_another_json_isolate の実 isolate 往復になるため、fake async の
/// ポンプだけでは照合が永遠に完了しない。実非同期を進める runAsync と
/// ポンプを交互に回して収束させる (検証内容自体は変えない)。
Future<void> _pumpUntilAiSettled(
  WidgetTester tester, {
  required bool Function() condition,
  int attempts = 6,
}) async {
  for (var i = 0; i < attempts && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await _pumpFrames(tester, count: 30);
  }
}

void main() {
  const userId = '00000000-0000-4000-8000-000000000684';
  final mirrorWriteRequests = <http.Request>[];
  late Future<http.Response> Function(http.Request request)
      prefMirrorGetHandler;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // supabase_flutter listens to app_links on the VM. Without this mock the
    // MissingPluginException lands asynchronously and, depending on test
    // order, is picked up by a later `tester.takeException()`.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.app_links/events'),
      (call) async => null,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final payload = base64Url
        .encode(
          utf8.encode(
            jsonEncode(<String, Object>{
              'sub': userId,
              'exp': 4102444800,
              'role': 'authenticated',
            }),
          ),
        )
        .replaceAll('=', '');

    prefMirrorGetHandler = (request) async => http.Response(
          '[]',
          200,
          headers: const <String, String>{'content-type': 'application/json'},
          request: request,
        );

    await Supabase.initialize(
      url: 'http://127.0.0.1:9999',
      publishableKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        const headers = <String, String>{'content-type': 'application/json'};
        if (request.url.path == '/auth/v1/token') {
          return http.Response(
            jsonEncode(<String, Object>{
              'access_token': 'e30.$payload.test',
              'refresh_token': 'test-refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': <String, Object>{
                'id': userId,
                'aud': 'authenticated',
                'role': 'authenticated',
                'app_metadata': <String, Object>{},
                'user_metadata': <String, Object>{},
                'created_at': '2026-01-01T00:00:00Z',
              },
            }),
            200,
            headers: headers,
            request: request,
          );
        }
        if (request.url.path.endsWith('/rest/v1/asset_pref_mirror')) {
          if (request.method == 'GET') {
            return prefMirrorGetHandler(request);
          }
          mirrorWriteRequests.add(request);
          return http.Response('', 201, headers: headers, request: request);
        }
        if (request.url.path
            .endsWith('/rpc/asset_management_recent_cfo_assets')) {
          return http.Response(
            jsonEncode(<Map<String, Object>>[
              <String, Object>{
                'id': 1,
                'title': '現金',
                'amount': 500000,
                'created_at': '2026-01-01T03:00:00Z',
              },
              <String, Object>{
                'id': 2,
                'title': 'モビット',
                'amount': -300000,
                'created_at': '2026-01-01T03:00:00Z',
              },
              <String, Object>{
                'id': 3,
                'title': 'アコムカードローン',
                'amount': -200000,
                'created_at': '2026-01-01T03:00:00Z',
              },
            ]),
            200,
            headers: headers,
            request: request,
          );
        }
        return http.Response('[]', 200, headers: headers, request: request);
      }),
    );
  });

  setUp(() async {
    mirrorWriteRequests.clear();
    prefMirrorGetHandler = (request) async => http.Response(
          '[]',
          200,
          headers: const <String, String>{'content-type': 'application/json'},
          request: request,
        );
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
    if (Supabase.instance.client.auth.currentUser?.id != userId) {
      await Supabase.instance.client.auth.signInWithPassword(
        email: 'boot-gating@example.invalid',
        password: 'synthetic-password',
      );
    }
  });

  Map<String, Object> seededPrefs() {
    const fixedCost = AssetRecurringFixedCost(
      id: 'fc_seed_1',
      name: 'テスト固定費',
      amount: 5000,
      paymentDay: 10,
      sourceAccountId: '現金',
      category: AssetRecurringFixedCostCategory.utility,
    );
    return <String, Object>{
      'asset_management_display_mode_v1': 'full',
      AssetRecurringFixedCostStore.prefsKey: jsonEncode(
        AssetRecurringFixedCostStore.encodeMirrorValue(
          const <AssetRecurringFixedCost>[fixedCost],
        ),
      ),
      AssetSyncDirtyKeysStore.prefsKey: jsonEncode(<String, List<String>>{
        'recurring_fixed_costs': <String>['fc_seed_1'],
      }),
    };
  }

  Widget buildPage({
    required _SpyAiSummaryService ai,
    required _SpyWasteTrainingAiService wasteAi,
  }) {
    return MaterialApp(
      home: AssetManagementPage(
        debugNow: DateTime(2026, 9, 28, 12),
        aiSummaryService: ai,
        wasteTrainingAiService: wasteAi,
        aiAnalysisHistoryService: _EmptyAiHistoryService(),
        debugInitialAssetData: const <String, Map<String, double>>{
          '2026-01-01': <String, double>{
            '現金': 500000,
            'モビット': -300000,
            'アコムカードローン': -200000,
          },
        },
        debugInitialRecentFlows: const <Map<String, dynamic>>[],
      ),
    );
  }

  void expectConfirmedDisplayBlocked() {
    expect(find.byKey(const Key('asset_summary_loading')), findsOneWidget);
    expect(find.byKey(const Key('asset_summary_strip')), findsNothing);
    expect(find.byKey(const Key('asset_board_loading')), findsOneWidget);
    expect(find.byKey(const Key('asset_board_overview_chips')), findsNothing);
  }

  void expectConfirmedDisplayAllowed() {
    expect(find.byKey(const Key('asset_summary_loading')), findsNothing);
    expect(find.byKey(const Key('asset_summary_strip')), findsOneWidget);
    expect(find.byKey(const Key('asset_board_loading')), findsNothing);
    expect(find.byKey(const Key('asset_board_overview_chips')), findsOneWidget);
  }

  void expectBulkButtonsEnabled(WidgetTester tester, {required bool enabled}) {
    // CI の Flutter 3.38 では Button.icon() の実装ウィジェットの
    // runtimeType が公開クラスと一致しないため、byType ではなく
    // 共通基底クラス ButtonStyleButton の subtype で探す
    // (検証対象と onPressed の意味は変えない)。
    final saveAllFinder = find.ancestor(
      of: find.text('全体状況を保存'),
      matching: find.bySubtype<ButtonStyleButton>(),
    );
    expect(saveAllFinder, findsOneWidget);
    final saveAllBtn = tester.widget<ButtonStyleButton>(saveAllFinder);
    expect(saveAllBtn.onPressed, enabled ? isNotNull : isNull);

    final quickAllFinder = find.ancestor(
      of: find.textContaining('前回と同額で一括記録'),
      matching: find.bySubtype<ButtonStyleButton>(),
    );
    expect(quickAllFinder, findsOneWidget);
    final quickAllBtn = tester.widget<ButtonStyleButton>(quickAllFinder);
    expect(quickAllBtn.onPressed, enabled ? isNotNull : isNull);

    final overdueFinder = find.byKey(
      const Key('asset_overdue_bulk_confirm_button'),
    );
    expect(overdueFinder, findsOneWidget);
    final overdueBtn = tester.widget<OutlinedButton>(overdueFinder);
    expect(overdueBtn.onPressed, enabled ? isNotNull : isNull);

    final sourceBulkFinder = find.byKey(
      const Key('asset_payment_source_bulk_assign'),
    );
    expect(sourceBulkFinder, findsOneWidget);
    final sourceBulkBtn = tester.widget<TextButton>(sourceBulkFinder);
    expect(sourceBulkBtn.onPressed, enabled ? isNotNull : isNull);

    // 「推定額を一括確定」は請求確定待ち行があるときだけ描画される
    // (ページ側の `if (billingRows.isNotEmpty)` 条件)。行の有無は boot
    // ゲートとは無関係なので、存在する場合にだけ有効/無効を検証する。
    final estimateBulkFinder = find.ancestor(
      of: find.text('推定額を一括確定'),
      matching: find.bySubtype<ButtonStyleButton>(),
    );
    if (estimateBulkFinder.evaluate().isNotEmpty) {
      expect(estimateBulkFinder, findsOneWidget);
      final estimateBulkBtn =
          tester.widget<ButtonStyleButton>(estimateBulkFinder);
      expect(estimateBulkBtn.onPressed, enabled ? isNotNull : isNull);
    }
  }

  testWidgets(
      'boot prefetch failure (500) skips backfill, preserves dirty keys, and blocks confirmed display, AI generation, and bulk updates',
      (tester) async {
    SharedPreferences.setMockInitialValues(seededPrefs());
    prefMirrorGetHandler = (request) async => http.Response(
          '{"message":"boot mirror unavailable"}',
          500,
          headers: const <String, String>{'content-type': 'application/json'},
          request: request,
        );

    final ai = _SpyAiSummaryService();
    final wasteAi = _SpyWasteTrainingAiService();

    await tester.binding.setSurfaceSize(const Size(1400, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(buildPage(ai: ai, wasteAi: wasteAi));
    await _pumpFrames(tester, count: 20);
    await _expandExpansionTileByKey(
      tester,
      const Key('asset_alerts_card_tile'),
    );
    await _expandExpansionTileByKey(
      tester,
      const Key('asset_board_group_history'),
    );
    await _pumpFrames(tester, count: 30);

    // Stage 1: 失敗を空サーバと同一視しないため backfill upsert は走らず、dirty keys も保持される。
    expect(mirrorWriteRequests, isEmpty);
    final dirtyKeys = await const AssetSyncDirtyKeysStore()
        .loadDirty('recurring_fixed_costs');
    expect(dirtyKeys, contains('fc_seed_1'));

    // Stage 2: 失敗バナーが出て、確定表示・AI生成・一括更新のすべてが禁止される。
    expect(
      find.byKey(const Key('asset_boot_restore_failed_banner')),
      findsOneWidget,
    );
    expectConfirmedDisplayBlocked();
    expect(ai.requests, isEmpty);
    expect(wasteAi.calls, 0);
    final aiUpdateBtn = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('AI要約を更新'),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(aiUpdateBtn.onPressed, isNull);
    expectBulkButtonsEnabled(tester, enabled: false);

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 21));
  });

  testWidgets(
      'verified empty server (200 []) runs backfill and unlocks confirmed display, AI generation, and bulk updates',
      (tester) async {
    SharedPreferences.setMockInitialValues(seededPrefs());
    prefMirrorGetHandler = (request) async => http.Response(
          '[]',
          200,
          headers: const <String, String>{'content-type': 'application/json'},
          request: request,
        );

    final ai = _SpyAiSummaryService();
    final wasteAi = _SpyWasteTrainingAiService();

    await tester.binding.setSurfaceSize(const Size(1400, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(buildPage(ai: ai, wasteAi: wasteAi));
    await _pumpFrames(tester, count: 20);
    await _expandExpansionTileByKey(
      tester,
      const Key('asset_alerts_card_tile'),
    );
    await _expandExpansionTileByKey(
      tester,
      const Key('asset_board_group_history'),
    );
    await _pumpFrames(tester, count: 35);
    await _pumpUntil(tester, () => mirrorWriteRequests.isNotEmpty);

    // Stage 1: サーバが正常応答で空 (0件) だった場合のみ初回バックフィルが走る。
    expect(mirrorWriteRequests, isNotEmpty);
    expect(
      find.byKey(const Key('asset_boot_restore_failed_banner')),
      findsNothing,
    );
    await _pumpUntilAiSettled(
      tester,
      condition: () => ai.requests.isNotEmpty && wasteAi.calls > 0,
    );

    // Stage 2: 復元完了後は確定表示・AI生成・一括更新が許可される。
    expectConfirmedDisplayAllowed();
    expect(ai.requests, isNotEmpty);
    expect(wasteAi.calls, greaterThan(0));
    final aiUpdateBtn = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('AI要約を更新'),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(aiUpdateBtn.onPressed, isNotNull);
    expectBulkButtonsEnabled(tester, enabled: true);

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 21));
  });

  testWidgets(
      'in-flight boot prefetch blocks confirmed display, AI generation, and bulk updates until restore finishes',
      (tester) async {
    SharedPreferences.setMockInitialValues(seededPrefs());
    final gate = Completer<void>();
    prefMirrorGetHandler = (request) async {
      await gate.future;
      return http.Response(
        '[]',
        200,
        headers: const <String, String>{'content-type': 'application/json'},
        request: request,
      );
    };

    final ai = _SpyAiSummaryService();
    final wasteAi = _SpyWasteTrainingAiService();

    await tester.binding.setSurfaceSize(const Size(1400, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(buildPage(ai: ai, wasteAi: wasteAi));
    await _pumpFrames(tester, count: 10);
    await _expandExpansionTileByKey(
      tester,
      const Key('asset_alerts_card_tile'),
    );
    await _expandExpansionTileByKey(
      tester,
      const Key('asset_board_group_history'),
    );
    await _pumpFrames(tester, count: 30);

    // 復元完了前は失敗バナーを出さず、確定表示・AI生成・一括更新のみをブロックする。
    expect(
      find.byKey(const Key('asset_boot_restore_failed_banner')),
      findsNothing,
    );
    expectConfirmedDisplayBlocked();
    expect(ai.requests, isEmpty);
    expect(wasteAi.calls, 0);
    expect(
      tester
          .widget<OutlinedButton>(
            find.ancestor(
              of: find.text('AI要約を更新'),
              matching: find.byType(OutlinedButton),
            ),
          )
          .onPressed,
      isNull,
    );
    expectBulkButtonsEnabled(tester, enabled: false);

    // 復元完了後はすべて解除される。
    gate.complete();
    await _pumpFrames(tester, count: 40);
    await _pumpUntilAiSettled(
      tester,
      condition: () => ai.requests.isNotEmpty && wasteAi.calls > 0,
    );

    expect(
      find.byKey(const Key('asset_boot_restore_failed_banner')),
      findsNothing,
    );
    expectConfirmedDisplayAllowed();
    expect(ai.requests, isNotEmpty);
    expect(wasteAi.calls, greaterThan(0));
    expect(
      tester
          .widget<OutlinedButton>(
            find.ancestor(
              of: find.text('AI要約を更新'),
              matching: find.byType(OutlinedButton),
            ),
          )
          .onPressed,
      isNotNull,
    );
    expectBulkButtonsEnabled(tester, enabled: true);

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 21));
  });
}
