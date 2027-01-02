import 'dart:ui' show Tristate;
import 'package:flutter/semantics.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/models/asset_management_ai_analysis_history.dart';
import 'package:my_web_app/models/asset_obsidian_vault_import.dart';
import 'package:my_web_app/models/asset_external_points.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_card_usage_policy_store.dart';
import 'package:my_web_app/services/asset_category_budget_store.dart';
import 'package:my_web_app/services/asset_chat_privacy_settings_service.dart';
import 'package:my_web_app/services/asset_expected_inflow_store.dart';
import 'package:my_web_app/services/asset_external_points_store.dart';
import 'package:my_web_app/services/asset_liability_monthly_state_store.dart';
import 'package:my_web_app/services/asset_liability_planning_service.dart';
import 'package:my_web_app/services/asset_liability_repository.dart';
import 'package:my_web_app/services/asset_management_display_mode_store.dart';
import 'package:my_web_app/services/asset_management_main_account_store.dart';
import 'package:my_web_app/services/asset_recurring_fixed_cost_store.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_revolving_credit_config_store.dart';
import 'package:my_web_app/services/asset_salary_day_store.dart';
import 'package:my_web_app/services/asset_subscription_audit_store.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:my_web_app/services/asset_sync_timestamp_store.dart';
import 'package:my_web_app/services/asset_watchlist_service.dart';
import 'package:my_web_app/widgets/asset_recurring_transaction_suggestion_card.dart';
import 'package:my_web_app/widgets/recurring_fixed_cost_card.dart';
import 'package:my_web_app/widgets/recurring_fixed_cost_editor_dialog.dart';
import 'package:my_web_app/widgets/subscription_audit_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 支払日上書きだけ差し替え可能なテスト用 repo (#part295 fake repo 足場)。
/// 他のロード/保存は SharedPreferences 実装に委譲(テストでは空)。
class _FakeDebtOverrideRepository
    extends SharedPreferencesAssetLiabilityRepository {
  _FakeDebtOverrideRepository(
    this._seed, {
    this.monthlyState = const AssetLiabilityMonthlyState(),
  });

  final Map<String, int> _seed;
  final AssetLiabilityMonthlyState monthlyState;
  Map<String, int>? savedDebtOverrides;

  @override
  Future<AssetLiabilityMonthlyState> loadMonth(DateTime month) async {
    return monthlyState;
  }

  @override
  Future<Map<String, int>> loadDebtPaymentDayOverrides() async {
    return Map<String, int>.from(_seed);
  }

  @override
  Future<void> saveDebtPaymentDayOverrides(Map<String, int> overrides) async {
    savedDebtOverrides = Map<String, int>.from(overrides);
  }
}

/// ローカル保存 (replaceAll) が必ず失敗するウォッチリストサービス。
/// 復元時の保存失敗が無音にならず (catchError でログ)、かつページを
/// クラッシュさせないことを検証する (review medium / silent save)。
class _ThrowingWatchlistService extends AssetWatchlistService {
  _ThrowingWatchlistService(this._seed);

  final List<AssetWatchlistEntry> _seed;

  @override
  Future<List<AssetWatchlistEntry>> loadEntries({
    SharedPreferences? prefs,
  }) async {
    return List<AssetWatchlistEntry>.from(_seed);
  }

  @override
  Future<List<AssetWatchlistEntry>> replaceAll(
    List<AssetWatchlistEntry> entries, {
    SharedPreferences? prefs,
  }) async {
    throw Exception('simulated disk failure');
  }
}

class _ThrowingRecurringFixedCostStore extends AssetRecurringFixedCostStore {
  const _ThrowingRecurringFixedCostStore();

  @override
  Future<void> save(
    List<AssetRecurringFixedCost> costs, {
    SharedPreferences? prefs,
  }) async {
    throw StateError('simulated recurring fixed cost save failure');
  }
}

/// 資産管理ページの widget スモーク足場 (#3260)。
/// 未ログイン (auth.currentUser == null) では Supabase フェッチ群が
/// 早期 return する性質を利用し、ネットワークなしで UI 契約だけを検証する。
Future<void> _pumpAssetPage(WidgetTester tester) async {
  AssetSyncDirtyKeysStore.resetWriteLockForTest();
  AssetRecurringTombstoneSyncService.resetSharedForTest();
  await tester.pumpWidget(
    const MaterialApp(home: AssetManagementPage()),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

/// 同期バナー・未同期バッジ・表示モード切替は「診断・設定」グループ
/// (初期折りたたみ) の中へ移ったため、それらを操作するテストは先に
/// グループを展開する。
Future<void> _expandDiagnosticsSettingsGroup(WidgetTester tester) async {
  final tile = find.byKey(const Key('asset_diagnostics_settings_group'));
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

/// 管理ボードの中身は3グループ (支払いと残高=初期展開 / 明細と照合 /
/// 履歴とレポート=初期折りたたみ) に分かれたため、ボード内部を操作する
/// テストは先に全グループを展開する。
Future<void> _expandBoardGroups(WidgetTester tester) async {
  for (final key in const [
    Key('asset_board_group_details'),
    Key('asset_board_group_history'),
  ]) {
    final tile = find.byKey(key);
    if (tile.evaluate().isEmpty) continue;
    if (tester.widget<ExpansionTile>(tile).controller?.isExpanded ?? false) {
      continue;
    }
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }
}

/// 上部バナー7枠は「要対応」カード (初期折りたたみ) へ集約されたため、
/// バナー内の操作をするテストは先にカードを展開する。
Future<void> _expandAlertsCard(WidgetTester tester) async {
  final tile = find.byKey(const Key('asset_alerts_card_tile'));
  if (tile.evaluate().isEmpty) return;
  if (tester.widget<ExpansionTile>(tile).controller?.isExpanded ?? false) {
    return;
  }
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
}

class _FailingIncomeTemplateRepository
    extends SharedPreferencesAssetLiabilityRepository {
  Completer<void>? pendingSave;
  int attempts = 0;
  bool failTemplate = true;
  bool failMonth = false;
  final attemptedIds = <String>[];
  AssetLiabilityMonthlyState? savedState;
  @override
  Future<void> saveMonth({
    required DateTime month,
    required AssetLiabilityMonthlyState state,
  }) async {
    if (failMonth) throw StateError('synthetic month save failure');
    await super.saveMonth(month: month, state: state);
    savedState = state;
  }

  @override
  Future<void> saveRecurringIncomeTemplates(
    List<AssetLiabilityRecurringIncomeTemplate> templates,
  ) async {
    attempts++;
    await pendingSave?.future;
    attemptedIds.addAll(templates.map((template) => template.id));
    if (failTemplate) throw StateError('synthetic local save failure');
    await super.saveRecurringIncomeTemplates(templates);
  }
}

class _BudgetSaveProbe extends AssetCategoryBudgetStore {
  bool fail = false;
  int attempts = 0;
  Completer<void>? pending;
  @override
  Future<void> save(
    Map<String, double> budgets, {
    SharedPreferences? prefs,
  }) async {
    attempts++;
    await pending?.future;
    if (fail) throw StateError('synthetic budget save failure');
    await super.save(budgets, prefs: prefs);
  }
}

class _CsvRestoreProbeRepository
    extends SharedPreferencesAssetLiabilityRepository {
  final snapshots = <AssetLiabilityMonthlySnapshot>[];
  Completer<void>? pending;
  int attempts = 0;
  bool failBeforePersist = false;
  bool failAfterPersist = false;

  @override
  Future<List<AssetLiabilityMonthlySnapshot>> loadMonthlySnapshots() async {
    return List<AssetLiabilityMonthlySnapshot>.from(snapshots);
  }

  @override
  Future<void> saveMonthlySnapshot(
    AssetLiabilityMonthlySnapshot snapshot,
  ) async {
    attempts++;
    if (failBeforePersist) {
      throw StateError('synthetic restore failure before persistence');
    }
    await pending?.future;
    snapshots.add(snapshot);
    if (failAfterPersist) {
      throw StateError('synthetic restore failure after persistence');
    }
  }
}

Finder _csvRestoreInput() => find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == 'Exported CSV',
    );

Finder _csvRestoreButton(String label, bool filled) => find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate(
        (widget) => filled ? widget is FilledButton : widget is OutlinedButton,
      ),
    );

String _syntheticRestoreCsv(String month) =>
    'month_key,saved_at,assets,liabilities,net_worth,cash,scheduled,paid,'
    'unpaid,overdue,actual_paid_payment_total,payment_difference_total\n'
    '$month,2026-05-31 20:00:00,100,0,100,100,0,0,0,0,0,0';

Future<void> _pumpCsvRestorePage(
  WidgetTester tester,
  _CsvRestoreProbeRepository repository,
) async {
  await tester.binding.setSurfaceSize(const Size(1200, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: AssetManagementPage(
        assetLiabilityRepository: repository,
        debugCalendarNow: DateTime(2026, 5, 15),
        debugInitialAssetData: const {
          '2026-05-15': {'現金': 1000.0},
        },
        debugInitialRecentFlows: const [],
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  // CSV 復元パネルは管理ボードの「明細と照合」グループ内にある。
  await _expandBoardGroups(tester);
  expect(_csvRestoreInput(), findsOneWidget);
  expect(repository.attempts, 0);
  await tester.ensureVisible(_csvRestoreInput());
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _previewSyntheticRestore(WidgetTester tester, String month) async {
  await tester.enterText(_csvRestoreInput(), _syntheticRestoreCsv(month));
  final preview = _csvRestoreButton('Preview', false);
  await tester.ensureVisible(preview);
  await tester.tap(preview);
  await tester.pump();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'http://127.0.0.1:9999',
      publishableKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        const headers = {'content-type': 'application/json'};
        final isExternalPointsRead = request.method == 'GET' &&
            request.url.path == '/rest/v1/asset_pref_mirror' &&
            request.url.queryParameters['pref_key'] == 'eq.external_points_v1';
        if (isExternalPointsRead) {
          return http.Response('[]', 200, headers: headers, request: request);
        }
        return http.Response(
          '{"message":"Unexpected HTTP request during asset management smoke test"}',
          400,
          headers: headers,
          request: request,
        );
      }),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // 各テストを個別の FakeAsync zone で開始するため、前テストが残し得る
    // static write-lock future を現在の zone の完了済み future へ再初期化する
    // (= 将来ログイン状態の編集 smoke が write 経路を踏んでも orphan-hang しない)。
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
  });

  testWidgets('external points follow the asset page account switch', (
    tester,
  ) async {
    const ownerA = 'synthetic-points-owner-a';
    const ownerB = 'synthetic-points-owner-b';
    final now = DateTime(2026, 6, 20);
    const storeA = AssetExternalPointsStore.forOwner(ownerA);
    const storeB = AssetExternalPointsStore.forOwner(ownerB);
    final pointA = AssetExternalPointRecord(
      id: 'fixture-a',
      programName: 'サンプルポイントA',
      observedAt: now,
      balanceAfter: 105,
    );
    final pointB = AssetExternalPointRecord(
      id: 'fixture-b',
      programName: 'サンプルポイントB',
      observedAt: now,
      balanceAfter: 207,
    );
    SharedPreferences.setMockInitialValues({
      'asset_management_display_mode_v1':
          AssetManagementDisplayMode.full.storageId,
      storeA.storageKey:
          jsonEncode(AssetExternalPointsStore.encodeMirrorValue([pointA])),
      storeB.storageKey:
          jsonEncode(AssetExternalPointsStore.encodeMirrorValue([pointB])),
    });

    Future<void> showOwner(String owner) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugExternalPointsOwnerId: owner,
            debugNow: now,
            debugCalendarNow: now,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
    }

    Finder point(String name) => find.descendant(
          of: find.byKey(const Key('asset_external_points_card')),
          matching: find.text(name),
        );

    await showOwner(ownerA);
    expect(point(pointA.programName), findsWidgets);
    expect(point(pointB.programName), findsNothing);

    await showOwner(ownerB);
    expect(point(pointA.programName), findsNothing);
    expect(point(pointB.programName), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('CSV edits require a fresh preview before applying',
      (tester) async {
    final repository = _CsvRestoreProbeRepository();
    await _pumpCsvRestorePage(tester, repository);
    await _previewSyntheticRestore(tester, '2026-04');
    final apply = _csvRestoreButton('Apply append-only', true);
    expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);

    await tester.enterText(_csvRestoreInput(), _syntheticRestoreCsv('2026-05'));
    await tester.pump();
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    expect(repository.attempts, 0);

    await _previewSyntheticRestore(tester, '2026-05');
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.attempts, 1);
    expect(repository.snapshots.single.monthKey, '2026-05');
    await _unmount(tester);
  });

  testWidgets('CSV programmatic edits cannot apply a cached preview',
      (tester) async {
    final repository = _CsvRestoreProbeRepository();
    await _pumpCsvRestorePage(tester, repository);
    await _previewSyntheticRestore(tester, '2026-04');
    final input = tester.widget<TextField>(_csvRestoreInput());
    input.controller!.text = _syntheticRestoreCsv('2026-05');
    final apply = _csvRestoreButton('Apply append-only', true);
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pump();
    expect(repository.attempts, 0);
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    expect(find.textContaining('Preview again before applying.'), findsWidgets);
    await _unmount(tester);
  });

  testWidgets('CSV pending apply blocks input preview and repeated callbacks',
      (tester) async {
    final repository = _CsvRestoreProbeRepository()
      ..pending = Completer<void>();
    await _pumpCsvRestorePage(tester, repository);
    await _previewSyntheticRestore(tester, '2026-05');
    final apply = _csvRestoreButton('Apply append-only', true);
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.tap(apply);
    await tester.pump();
    expect(repository.attempts, 1);
    expect(tester.widget<TextField>(_csvRestoreInput()).enabled, isFalse);
    final preview = _csvRestoreButton('Preview', false);
    expect(tester.widget<OutlinedButton>(preview).onPressed, isNull);
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);

    repository.pending!.complete();
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.attempts, 1);
    expect(repository.snapshots.single.monthKey, '2026-05');
    expect(tester.widget<TextField>(_csvRestoreInput()).enabled, isTrue);
    expect(tester.widget<OutlinedButton>(preview).onPressed, isNotNull);
    await _unmount(tester);
  });

  for (final persistedBeforeFailure in <bool>[false, true]) {
    testWidgets(
      'CSV failure after persistence=$persistedBeforeFailure requires new preview',
      (tester) async {
        final repository = _CsvRestoreProbeRepository()
          ..failBeforePersist = !persistedBeforeFailure
          ..failAfterPersist = persistedBeforeFailure;
        await _pumpCsvRestorePage(tester, repository);
        await _previewSyntheticRestore(tester, '2026-05');
        final inputBefore =
            tester.widget<TextField>(_csvRestoreInput()).controller!.text;
        final apply = _csvRestoreButton('Apply append-only', true);
        await tester.ensureVisible(apply);
        await tester.tap(apply);
        await tester.pump(const Duration(milliseconds: 300));

        expect(repository.attempts, 1);
        expect(repository.snapshots, hasLength(persistedBeforeFailure ? 1 : 0));
        expect(tester.widget<FilledButton>(apply).onPressed, isNull);
        expect(tester.widget<TextField>(_csvRestoreInput()).enabled, isTrue);
        expect(
          tester.widget<TextField>(_csvRestoreInput()).controller!.text,
          inputBefore,
        );
        expect(find.textContaining('一部が保存済みの可能性'), findsOneWidget);
        expect(find.textContaining('再プレビューしてください'), findsOneWidget);
        final preview = _csvRestoreButton('Preview', false);
        expect(tester.widget<OutlinedButton>(preview).onPressed, isNotNull);
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );
  }

  for (final width in <double>[1200, 390]) {
    testWidgets('balance change explains recorded-date difference at $width', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(Size(width, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 10, 20),
            debugInitialAssetData: const <String, Map<String, double>>{
              '2026-09-01': <String, double>{'現金': 1000},
              '2026-09-10': <String, double>{'現金': 1200},
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      final title = find.text('戦略マップ (資産推移)');
      await tester.ensureVisible(title);
      await tester.pump(const Duration(milliseconds: 200));
      final header = find.ancestor(of: title, matching: find.byType(Row)).first;
      final toggle = find.descendant(of: header, matching: find.byType(Switch));
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('残高差（前回記録比）'), findsOneWidget);
      expect(find.text('利益・日次収支とは異なります'), findsOneWidget);
      final cardNode = tester.getSemantics(
        find.byKey(const ValueKey('asset-chart-card-semantics')),
      );
      expect(cardNode.flagsCollection.isToggled, Tristate.none);
      expect(
        cardNode.getSemanticsData().hasAction(SemanticsAction.tap),
        isFalse,
      );

      final note = find.textContaining('記録間隔は一定ではありません');
      expect(note, findsOneWidget);
      await tester.ensureVisible(note);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSize(note).width, lessThanOrEqualTo(width));
      expect(find.text('戦果レポート (日次損益)'), findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
      await _unmount(tester);
    });
  }

  testWidgets('balance change returns to the ordinary trend', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpAssetPage(tester);
    final title = find.text('戦略マップ (資産推移)');
    await tester.ensureVisible(title);
    await tester.pump(const Duration(milliseconds: 200));
    final header = find.ancestor(of: title, matching: find.byType(Row)).first;
    await tester
        .tap(find.descendant(of: header, matching: find.byType(Switch)));
    await tester.pump(const Duration(milliseconds: 200));
    final changed = find.text('残高差（前回記録比）');
    await tester.ensureVisible(changed);
    final changedHeader = find
        .ancestor(
          of: changed,
          matching: find.byType(Row),
        )
        .first;
    await tester.tap(
      find.descendant(of: changedHeader, matching: find.byType(Switch)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(title, findsOneWidget);
    expect(find.textContaining('記録間隔は一定ではありません'), findsNothing);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  test('Obsidian解約候補は全変更前に現在のサブスクへ再照合する', () {
    const current = <AssetRecurringFixedCost>[
      AssetRecurringFixedCost(
        id: 'sub_xbox',
        name: 'Xbox Game Pass',
        amount: 1550,
        paymentDay: 7,
        category: AssetRecurringFixedCostCategory.subscription,
      ),
    ];
    const valid = AssetObsidianSubscriptionCancellationCandidate(
      sourceSubscriptionName: 'Xbox Game Pass',
      sourceStatus: '解約完了',
      status: AssetObsidianSubscriptionCancellationStatus.matched,
      sourcePaths: <String>['SUBSCRIPTION_LIST.md'],
      matchedSubscriptionId: 'sub_xbox',
      matchedSubscriptionName: 'Xbox Game Pass',
      matchedMonthlyAmount: 1550,
    );

    expect(
      validateObsidianSubscriptionCancellations(
        const <AssetObsidianSubscriptionCancellationCandidate>[valid],
        current,
      ),
      current,
    );
    expect(
      () => validateObsidianSubscriptionCancellations(
        const <AssetObsidianSubscriptionCancellationCandidate>[
          AssetObsidianSubscriptionCancellationCandidate(
            sourceSubscriptionName: 'Xbox Game Pass',
            sourceStatus: '解約完了',
            status: AssetObsidianSubscriptionCancellationStatus.notRegistered,
            sourcePaths: <String>['SUBSCRIPTION_LIST.md'],
            matchedSubscriptionId: 'sub_xbox',
            matchedSubscriptionName: 'Xbox Game Pass',
            matchedMonthlyAmount: 1550,
          ),
        ],
        current,
      ),
      throwsStateError,
    );
    expect(
      () => validateObsidianSubscriptionCancellations(
        const <AssetObsidianSubscriptionCancellationCandidate>[valid, valid],
        current,
      ),
      throwsStateError,
    );
    expect(
      () => validateObsidianSubscriptionCancellations(
        const <AssetObsidianSubscriptionCancellationCandidate>[
          AssetObsidianSubscriptionCancellationCandidate(
            sourceSubscriptionName: 'Xbox Game Pass',
            sourceStatus: '解約完了',
            status: AssetObsidianSubscriptionCancellationStatus.matched,
            sourcePaths: <String>['SUBSCRIPTION_LIST.md'],
            matchedSubscriptionId: 'sub_xbox',
            matchedSubscriptionName: 'Xbox Game Pass',
            matchedMonthlyAmount: 999,
          ),
        ],
        current,
      ),
      throwsStateError,
    );
  });

  for (final months in <List<int>>[
    <int>[1, 3, 5],
    <int>[2, 4, 6],
    <int>[1, 2, 3, 4, 5, 6],
  ]) {
    testWidgets('income cadence supported registration $months',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_management_display_mode_v1':
            AssetManagementDisplayMode.standard.storageId,
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugNow: DateTime(2026, 6, 20),
            debugInitialAssetData: const {
              '2026-06-20': {'synthetic cash': 1000.0},
            },
            debugCalendarNow: DateTime(2026, 6, 20),
            debugInitialRecentFlows: [
              for (final month in months)
                <String, dynamic>{
                  'action_type': 'conquer',
                  'amount': 10000,
                  'description': 'synthetic income',
                  'occurred_at':
                      DateTime(2026, month, 15, 12).toIso8601String(),
                },
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      final cards = tester
          .widgetList<AssetRecurringTransactionSuggestionCard>(
            find.byType(AssetRecurringTransactionSuggestionCard),
          )
          .where((card) => card.keyPrefix == 'asset_recurring_income')
          .toList();
      expect(cards, hasLength(1));
      final suggestions = cards.single.suggestions;
      if (months.length == 6) {
        expect(suggestions, hasLength(1));
        expect(suggestions.single.typicalAmount, 10000);
      } else {
        // The registration destination only supports monthly templates.
        expect(
          suggestions,
          isEmpty,
          reason: 'Bimonthly income must not become a monthly income plan',
        );
      }
      await _unmount(tester);
    });
  }

  for (final width in [1200.0, 390.0]) {
    for (final failure in [
      'template',
      'monthly',
      'none',
      'pending',
      'delete',
      'delete_monthly',
      'delete_none',
      'delete_pending',
    ]) {
      testWidgets(
          'income save failure keeps data and retries $failure width $width',
          (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.standard.storageId,
        });
        await tester.binding
            .setSurfaceSize(Size(width, width == 390 ? 844 : 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final repository = _FailingIncomeTemplateRepository()
          ..failTemplate = failure == 'template'
          ..failMonth = failure == 'monthly';
        if (failure == 'pending') repository.pendingSave = Completer<void>();
        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              assetLiabilityRepository: repository,
              debugNow: DateTime(2026, 6, 20),
              debugCalendarNow: DateTime(2026, 6, 20),
              debugInitialAssetData: const {
                '2026-06-20': {'synthetic cash': 1000.0},
              },
              debugInitialRecentFlows: [
                for (final month in [1, 2, 3, 4, 5, 6])
                  <String, dynamic>{
                    'action_type': 'conquer',
                    'amount': 10000,
                    'description': 'synthetic income',
                    'occurred_at':
                        DateTime(2026, month, 15, 12).toIso8601String(),
                  },
              ],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        try {
          final register = find.byKey(
            const Key('asset_recurring_income_suggestion_register_0'),
          );
          expect(register, findsOneWidget);
          await tester.ensureVisible(register);
          await tester.tap(register);
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(AlertDialog), findsOneWidget);
          final save = find.widgetWithText(FilledButton, '保存');
          expect(save, findsOneWidget);
          await tester.ensureVisible(save);
          await tester.tap(save);
          await tester.pump(const Duration(milliseconds: 300));
          expect(repository.attempts, 1);
          if (failure == 'pending') {
            expect(tester.widget<FilledButton>(save).onPressed, isNull);
            final cancel = find.widgetWithText(TextButton, 'キャンセル');
            expect(tester.widget<TextButton>(cancel).onPressed, isNull);
            await tester.tap(save);
            await tester.binding.handlePopRoute();
            await tester.pump();
            expect(repository.attempts, 1);
            expect(find.byType(AlertDialog), findsOneWidget);
            repository.pendingSave!.complete();
            await tester.pump();
          }
          if (failure == 'template' || failure == 'monthly') {
            expect(find.byType(AlertDialog), findsOneWidget);
            expect(
              find.byKey(const Key('recurring_income_save_error')),
              findsOneWidget,
            );
            expect(find.text('synthetic income'), findsWidgets);
            repository.failTemplate = false;
            repository.failMonth = false;
            await tester.tap(save);
            await tester.pump(const Duration(milliseconds: 300));
            expect(repository.attempts, 2);
          }
          // Allow the dismissal animation started after async persistence to finish.
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(AlertDialog), findsNothing);
          expect(repository.attemptedIds.toSet(), hasLength(1));
          final templates = await repository.loadRecurringIncomeTemplates();
          expect(templates, hasLength(1));
          expect(repository.savedState, isNotNull);
          expect(
            repository.savedState!.incomePlans.where(
              (plan) => plan.name == 'synthetic income',
            ),
            hasLength(1),
          );
          if (failure.startsWith('delete')) {
            repository.failTemplate = failure == 'delete';
            repository.failMonth = failure == 'delete_monthly';
            if (failure == 'delete_pending') {
              repository.pendingSave = Completer<void>();
            }
            final chip = find.byWidgetPredicate(
              (widget) =>
                  widget is InputChip &&
                  widget.label is Text &&
                  ((widget.label as Text).data ?? '')
                      .contains('synthetic income'),
            );
            expect(chip, findsOneWidget);
            await tester.ensureVisible(chip);
            final delete = find.descendant(
              of: chip,
              matching: find.byTooltip('Delete'),
            );
            expect(delete, findsOneWidget);
            await tester.tap(delete);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
            if (failure == 'delete_pending') {
              expect(chip, findsOneWidget);
              expect(tester.widget<InputChip>(chip).onDeleted, isNull);
              await tester.tap(chip);
              await tester.pump();
              expect(find.byType(AlertDialog), findsNothing);
              expect(repository.attempts, 2);
              repository.pendingSave!.complete();
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 300));
            }
            if (failure == 'delete' || failure == 'delete_monthly') {
              expect(chip, findsOneWidget);
              expect(find.textContaining('もう一度削除してください'), findsOneWidget);
              repository.failTemplate = false;
              repository.failMonth = false;
              await tester.tap(delete);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 300));
            }
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
            expect(chip, findsNothing);
            expect(await repository.loadRecurringIncomeTemplates(), isEmpty);
            expect(repository.savedState!.incomePlans, isEmpty);
          }
        } finally {
          await _unmount(tester);
        }
      });
    }
  }

  for (final size in [const Size(1200, 2400), const Size(390, 844)]) {
    for (final invalid in ['Infinity', 'abc', '-1']) {
      testWidgets('budget save retains invalid input $invalid at ${size.width}',
          (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.full.storageId,
          'asset_category_budgets_v2_synthetic-budget-owner':
              jsonEncode({'食費': 5000}),
        });
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugCategoryBudgetOwnerId: 'synthetic-budget-owner',
              debugNow: DateTime(2026, 6, 20),
              debugCalendarNow: DateTime(2026, 6, 20),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        final edit = find.byKey(const Key('asset_category_budget_edit'));
        expect(edit, findsOneWidget);
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        final dialog = find.byType(AlertDialog);
        final field =
            find.descendant(of: dialog, matching: find.byType(TextField)).first;
        await tester.enterText(field, invalid);
        await tester.tap(find.byKey(const Key('asset_category_budget_save')));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          dialog,
          findsOneWidget,
          reason: 'invalid input must remain editable',
        );
        expect(
          find
              .descendant(of: dialog, matching: find.byType(TextField))
              .evaluate()
              .any(
                (e) => (e.widget as TextField).controller!.text == invalid,
              ),
          isTrue,
        );
        final prefs = await SharedPreferences.getInstance();
        expect(
          jsonDecode(
            prefs.getString(
              'asset_category_budgets_v2_synthetic-budget-owner',
            )!,
          ),
          {'食費': 5000},
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
      });
    }
  }

  for (final size in [const Size(1200, 2400), const Size(390, 844)]) {
    for (final mode in ['normal', 'retry', 'pending', 'clear']) {
      testWidgets('budget save lifecycle $mode at ${size.width}',
          (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.full.storageId,
          'asset_category_budgets_v1': jsonEncode({'食費': 5000}),
        });
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final store = _BudgetSaveProbe()..fail = mode == 'retry';
        if (mode == 'pending') store.pending = Completer<void>();
        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              categoryBudgetStore: store,
              debugCategoryBudgetOwnerId: 'synthetic-budget-owner',
              debugNow: DateTime(2026, 6, 20),
              debugCalendarNow: DateTime(2026, 6, 20),
            ),
          ),
        );
        Future<void> settle() async {
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 300));
        }

        await settle();
        try {
          final edit = find.byKey(const Key('asset_category_budget_edit'));
          await tester.ensureVisible(edit);
          await tester.tap(edit);
          await settle();
          final field =
              find.byKey(const ValueKey('asset_category_budget_input_食費'));
          expect(field, findsOneWidget);
          await tester.enterText(field, mode == 'clear' ? '' : '7,500');
          final save = find.byKey(const Key('asset_category_budget_save'));
          await tester.tap(save);
          await settle();
          if (mode == 'retry') {
            expect(find.byType(AlertDialog), findsOneWidget);
            expect(
              find.byKey(const Key('asset_category_budget_save_error')),
              findsOneWidget,
            );
            expect(tester.widget<TextField>(field).controller!.text, '7,500');
            expect(await store.load(), {'食費': 5000});
            store.fail = false;
            await tester.tap(save);
            await settle();
          } else if (mode == 'pending') {
            expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
            expect(
              tester
                  .widget<TextButton>(
                    find.widgetWithText(TextButton, 'キャンセル'),
                  )
                  .onPressed,
              isNull,
            );
            expect(tester.widget<TextField>(field).enabled, isFalse);
            expect(store.attempts, 1);
            expect(await store.load(), {'食費': 5000});
            store.pending!.complete();
            await settle();
          }
          expect(find.byType(AlertDialog), findsNothing);
          expect(store.attempts, mode == 'retry' ? 2 : 1);
          expect(
            await store.load(),
            mode == 'clear' ? <String, double>{} : {'食費': 7500},
          );
          expect(tester.takeException(), isNull);
          if (mode == 'clear') {
            expect(
              find.byKey(const Key('asset_category_budget_card')),
              findsNothing,
            );
          } else {
            await tester.ensureVisible(edit);
            await tester.tap(edit);
            await settle();
            expect(tester.widget<TextField>(field).controller!.text, '7500');
            await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
            await settle();
            expect(tester.takeException(), isNull);
          }
        } finally {
          if (store.pending != null && !store.pending!.isCompleted) {
            store.pending!.complete();
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await settle();
        }
      });
    }
  }

  for (final size in [const Size(1200, 2400), const Size(390, 844)]) {
    for (final query in ['定期収入', '収入予定', '毎月の収入']) {
      testWidgets('income search reaches editor $query at ${size.width}',
          (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.full.storageId,
        });
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugNow: DateTime(2026, 6, 20),
              debugCalendarNow: DateTime(2026, 6, 20),
              debugInitialAssetData: const {
                '2026-06-20': {'synthetic cash': 1000.0},
              },
            ),
          ),
        );
        Future<void> settle() async {
          await tester.pump();
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await tester.pump();
        }

        await settle();
        try {
          await tester
              .tap(find.byKey(const Key('asset_section_search_appbar_button')));
          await settle();
          final search = find.byWidgetPredicate(
            (w) =>
                w is TextField &&
                (w.decoration?.hintText?.startsWith('カード名・項目名で検索') ?? false),
          );
          expect(search, findsOneWidget);
          await tester.enterText(search, query);
          await settle();
          final destination = find.text('定期収入・収入予定');
          expect(destination, findsOneWidget);
          await tester.ensureVisible(destination);
          await tester.tap(destination);
          await settle();
          final editor = find
              .ancestor(
                of: find.text('定期収入'),
                matching:
                    find.byWidgetPredicate((widget) => widget is TextButton),
              )
              .first;
          expect(editor, findsOneWidget);
          final center = tester.getCenter(editor);
          expect(center.dy, greaterThan(56));
          expect(center.dy, lessThan(size.height));
          await tester.tap(editor);
          await settle();
          expect(find.text('定期収入を追加'), findsOneWidget);
          await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
          await settle();
          expect(find.byType(AlertDialog), findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await settle();
        }
      });
    }
  }
  for (final size in [const Size(1200, 2400), const Size(390, 844)]) {
    for (final invalid in ['Infinity', 'abc', '-1']) {
      testWidgets('budget save retains invalid input $invalid at ${size.width}',
          (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_category_budgets_v2_synthetic-budget-owner':
              jsonEncode({'食費': 5000}),
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.full.storageId,
        });
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugCategoryBudgetOwnerId: 'synthetic-budget-owner',
              debugNow: DateTime(2026, 6, 20),
              debugCalendarNow: DateTime(2026, 6, 20),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        final edit = find.byKey(const Key('asset_category_budget_edit'));
        expect(edit, findsOneWidget);
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        final dialog = find.byType(AlertDialog);
        final field =
            find.descendant(of: dialog, matching: find.byType(TextField)).first;
        await tester.enterText(field, invalid);
        await tester.tap(find.byKey(const Key('asset_category_budget_save')));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          dialog,
          findsOneWidget,
          reason: 'invalid input must remain editable',
        );
        expect(
          find
              .descendant(of: dialog, matching: find.byType(TextField))
              .evaluate()
              .any(
                (e) => (e.widget as TextField).controller!.text == invalid,
              ),
          isTrue,
        );
        final prefs = await SharedPreferences.getInstance();
        expect(
          jsonDecode(
            prefs.getString(
              'asset_category_budgets_v2_synthetic-budget-owner',
            )!,
          ),
          {'食費': 5000},
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
      });
    }
  }

  for (final size in [const Size(1200, 2400), const Size(390, 844)]) {
    for (final mode in ['normal', 'retry', 'pending', 'clear']) {
      testWidgets('budget save lifecycle $mode at ${size.width}',
          (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_category_budgets_v1': jsonEncode({'食費': 5000}),
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.full.storageId,
        });
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final store = _BudgetSaveProbe()..fail = mode == 'retry';
        if (mode == 'pending') store.pending = Completer<void>();
        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              categoryBudgetStore: store,
              debugCategoryBudgetOwnerId: 'synthetic-budget-owner',
              debugNow: DateTime(2026, 6, 20),
              debugCalendarNow: DateTime(2026, 6, 20),
            ),
          ),
        );
        Future<void> settle() async {
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 300));
        }

        await settle();
        try {
          final edit = find.byKey(const Key('asset_category_budget_edit'));
          await tester.ensureVisible(edit);
          await tester.tap(edit);
          await settle();
          final field =
              find.byKey(const ValueKey('asset_category_budget_input_食費'));
          expect(field, findsOneWidget);
          await tester.enterText(field, mode == 'clear' ? '' : '7,500');
          final save = find.byKey(const Key('asset_category_budget_save'));
          await tester.tap(save);
          await settle();
          if (mode == 'retry') {
            expect(find.byType(AlertDialog), findsOneWidget);
            expect(
              find.byKey(const Key('asset_category_budget_save_error')),
              findsOneWidget,
            );
            expect(tester.widget<TextField>(field).controller!.text, '7,500');
            expect(await store.load(), {'食費': 5000});
            store.fail = false;
            await tester.tap(save);
            await settle();
          } else if (mode == 'pending') {
            expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
            expect(
              tester
                  .widget<TextButton>(
                    find.widgetWithText(TextButton, 'キャンセル'),
                  )
                  .onPressed,
              isNull,
            );
            expect(tester.widget<TextField>(field).enabled, isFalse);
            expect(store.attempts, 1);
            expect(await store.load(), {'食費': 5000});
            store.pending!.complete();
            await settle();
          }
          expect(find.byType(AlertDialog), findsNothing);
          expect(store.attempts, mode == 'retry' ? 2 : 1);
          expect(
            await store.load(),
            mode == 'clear' ? <String, double>{} : {'食費': 7500},
          );
          expect(tester.takeException(), isNull);
          if (mode == 'clear') {
            expect(
              find.byKey(const Key('asset_category_budget_card')),
              findsNothing,
            );
          } else {
            await tester.ensureVisible(edit);
            await tester.tap(edit);
            await settle();
            expect(tester.widget<TextField>(field).controller!.text, '7500');
            await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
            await settle();
            expect(tester.takeException(), isNull);
          }
        } finally {
          if (store.pending != null && !store.pending!.isCompleted) {
            store.pending!.complete();
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await settle();
        }
      });
    }
  }

  for (final size in [const Size(1200, 2400), const Size(390, 844)]) {
    for (final query in ['予算を設定', '予算設定']) {
      testWidgets('budget search reaches editor $query at ${size.width}',
          (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_category_budgets_v2_synthetic-budget-owner': '{"食費":10000}',
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.full.storageId,
        });
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugCategoryBudgetOwnerId: 'synthetic-budget-owner',
              debugNow: DateTime(2026, 6, 20),
              debugCalendarNow: DateTime(2026, 6, 20),
              debugInitialAssetData: const {
                '2026-06-20': {'synthetic cash': 1000.0},
              },
            ),
          ),
        );
        Future<void> settle() async {
          await tester.pump();
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await tester.pump();
        }

        await settle();
        try {
          await tester
              .tap(find.byKey(const Key('asset_section_search_appbar_button')));
          await settle();
          final search = find.byWidgetPredicate(
            (w) =>
                w is TextField &&
                (w.decoration?.hintText?.startsWith('カード名・項目名で検索') ?? false),
          );
          expect(search, findsOneWidget);
          await tester.enterText(search, query);
          await settle();
          final destination = find.descendant(
            of: find.byType(ListTile),
            matching: find.text('予算を設定'),
          );
          expect(destination, findsOneWidget);
          await tester.ensureVisible(destination);
          await tester.tap(destination);
          await settle();
          final editor = find
              .ancestor(
                of: find.text('予算を設定'),
                matching:
                    find.byWidgetPredicate((widget) => widget is TextButton),
              )
              .first;
          expect(editor, findsOneWidget);
          final center = tester.getCenter(editor);
          expect(center.dy, greaterThan(56));
          expect(center.dy, lessThan(size.height));
          await tester.tap(editor);
          await settle();
          expect(find.text('カテゴリ別の月次予算'), findsOneWidget);
          await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
          await settle();
          expect(find.byType(AlertDialog), findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await settle();
        }
      });
    }
  }

  testWidgets('fixed cost persistence failure retains edited input',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      AssetRecurringFixedCostStore.prefsKey: jsonEncode(
        AssetRecurringFixedCostStore.encodeMirrorValue(
          const <AssetRecurringFixedCost>[
            AssetRecurringFixedCost(
              id: 'synthetic_cost',
              name: 'Synthetic utility',
              amount: 2000,
              paymentDay: 7,
            ),
          ],
        ),
      ),
    });
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
    await tester.binding.setSurfaceSize(const Size(1200, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: AssetManagementPage(
          debugRecurringFixedCostStore: _ThrowingRecurringFixedCostStore(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    try {
      final edit = find.byTooltip('Synthetic utility を編集');
      expect(edit, findsOneWidget);
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(RecurringFixedCostEditorDialog), findsOneWidget);
      final name = find.widgetWithText(TextFormField, '名称');
      await tester.enterText(name, 'Synthetic utility changed');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pump(const Duration(milliseconds: 500));
      final persisted = await const AssetRecurringFixedCostStore().load();
      expect(persisted.single.name, 'Synthetic utility');
      expect(
        find.byType(RecurringFixedCostEditorDialog),
        findsOneWidget,
        reason: 'Failed persistence must keep entered data for retry',
      );
      expect(find.text('Synthetic utility changed'), findsOneWidget);
    } finally {
      await _unmount(tester);
    }
  });
  testWidgets(
      'disposable cycle budget does not claim a spendable daily balance recorded 1200',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: DateTime(2026, 6, 20),
          debugCalendarNow: DateTime(2026, 6, 20),
          debugInitialPayslipRows: const <Map<String, dynamic>>[
            <String, dynamic>{
              'pay_date': '2026-05-25',
              'net_amount': 300000,
              'confidence': 1,
            },
          ],
          debugInitialAssetData: const {
            '2026-06-20': {'synthetic cash': 1000.0},
          },
          debugInitialRecentFlows: const <Map<String, dynamic>>[
            <String, dynamic>{
              'action_type': 'spend',
              'amount': 200000,
              'description': 'synthetic living expense',
              'occurred_at': '2026-06-15T12:00:00',
            },
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    try {
      final card = find.byKey(const Key('asset_disposable_balance_card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('1日あたり')),
        findsNothing,
        reason:
            'A full-cycle salary remainder excludes recorded spending and is not a daily spendable balance',
      );
      expect(
        find.descendant(of: card, matching: find.text('給料日までの可処分残高')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('日割り使用可能額は未算出'),
        ),
        findsWidgets,
      );
    } finally {
      await _unmount(tester);
    }
  });
  testWidgets(
      'disposable cycle budget does not claim a spendable daily balance no_expense 1200',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: DateTime(2026, 6, 20),
          debugCalendarNow: DateTime(2026, 6, 20),
          debugInitialPayslipRows: const <Map<String, dynamic>>[
            <String, dynamic>{
              'pay_date': '2026-05-25',
              'net_amount': 300000,
              'confidence': 1,
            },
          ],
          debugInitialAssetData: const {
            '2026-06-20': {'synthetic cash': 1000.0},
          },
          debugInitialRecentFlows: const <Map<String, dynamic>>[],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    try {
      final card = find.byKey(const Key('asset_disposable_balance_card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('1日あたり')),
        findsNothing,
        reason:
            'A full-cycle salary remainder excludes recorded spending and is not a daily spendable balance',
      );
      expect(
        find.descendant(of: card, matching: find.text('給料日までの可処分残高')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('日割り使用可能額は未算出'),
        ),
        findsWidgets,
      );
    } finally {
      await _unmount(tester);
    }
  });
  testWidgets(
      'disposable cycle budget does not claim a spendable daily balance no_income 1200',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: DateTime(2026, 6, 20),
          debugCalendarNow: DateTime(2026, 6, 20),
          debugInitialPayslipRows: const <Map<String, dynamic>>[],
          debugInitialAssetData: const {
            '2026-06-20': {'synthetic cash': 1000.0},
          },
          debugInitialRecentFlows: const <Map<String, dynamic>>[
            <String, dynamic>{
              'action_type': 'spend',
              'amount': 200000,
              'description': 'synthetic living expense',
              'occurred_at': '2026-06-15T12:00:00',
            },
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    try {
      final card = find.byKey(const Key('asset_disposable_balance_card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('1日あたり')),
        findsNothing,
        reason:
            'A full-cycle salary remainder excludes recorded spending and is not a daily spendable balance',
      );
      expect(
        find.descendant(of: card, matching: find.text('給料日までの可処分残高')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('日割り使用可能額は未算出'),
        ),
        findsWidgets,
      );
    } finally {
      await _unmount(tester);
    }
  });
  testWidgets(
      'disposable cycle budget does not claim a spendable daily balance recorded 390',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(390, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: DateTime(2026, 6, 20),
          debugCalendarNow: DateTime(2026, 6, 20),
          debugInitialPayslipRows: const <Map<String, dynamic>>[
            <String, dynamic>{
              'pay_date': '2026-05-25',
              'net_amount': 300000,
              'confidence': 1,
            },
          ],
          debugInitialAssetData: const {
            '2026-06-20': {'synthetic cash': 1000.0},
          },
          debugInitialRecentFlows: const <Map<String, dynamic>>[
            <String, dynamic>{
              'action_type': 'spend',
              'amount': 200000,
              'description': 'synthetic living expense',
              'occurred_at': '2026-06-15T12:00:00',
            },
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    try {
      final card = find.byKey(const Key('asset_disposable_balance_card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('1日あたり')),
        findsNothing,
        reason:
            'A full-cycle salary remainder excludes recorded spending and is not a daily spendable balance',
      );
      expect(
        find.descendant(of: card, matching: find.text('給料日までの可処分残高')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('日割り使用可能額は未算出'),
        ),
        findsWidgets,
      );
    } finally {
      await _unmount(tester);
    }
  });
  testWidgets(
      'disposable cycle budget does not claim a spendable daily balance no_expense 390',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(390, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: DateTime(2026, 6, 20),
          debugCalendarNow: DateTime(2026, 6, 20),
          debugInitialPayslipRows: const <Map<String, dynamic>>[
            <String, dynamic>{
              'pay_date': '2026-05-25',
              'net_amount': 300000,
              'confidence': 1,
            },
          ],
          debugInitialAssetData: const {
            '2026-06-20': {'synthetic cash': 1000.0},
          },
          debugInitialRecentFlows: const <Map<String, dynamic>>[],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    try {
      final card = find.byKey(const Key('asset_disposable_balance_card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('1日あたり')),
        findsNothing,
        reason:
            'A full-cycle salary remainder excludes recorded spending and is not a daily spendable balance',
      );
      expect(
        find.descendant(of: card, matching: find.text('給料日までの可処分残高')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('日割り使用可能額は未算出'),
        ),
        findsWidgets,
      );
    } finally {
      await _unmount(tester);
    }
  });
  testWidgets(
      'disposable cycle budget does not claim a spendable daily balance no_income 390',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.binding.setSurfaceSize(const Size(390, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: DateTime(2026, 6, 20),
          debugCalendarNow: DateTime(2026, 6, 20),
          debugInitialPayslipRows: const <Map<String, dynamic>>[],
          debugInitialAssetData: const {
            '2026-06-20': {'synthetic cash': 1000.0},
          },
          debugInitialRecentFlows: const <Map<String, dynamic>>[
            <String, dynamic>{
              'action_type': 'spend',
              'amount': 200000,
              'description': 'synthetic living expense',
              'occurred_at': '2026-06-15T12:00:00',
            },
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    try {
      final card = find.byKey(const Key('asset_disposable_balance_card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('1日あたり')),
        findsNothing,
        reason:
            'A full-cycle salary remainder excludes recorded spending and is not a daily spendable balance',
      );
      expect(
        find.descendant(of: card, matching: find.text('給料日までの可処分残高')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('日割り使用可能額は未算出'),
        ),
        findsWidgets,
      );
    } finally {
      await _unmount(tester);
    }
  });
  group('AssetManagementPage smoke', () {
    testWidgets('mobile chat reserves space outside the scrolling content', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pumpAssetPage(tester);
      final dock = find.byKey(const Key('asset_chat_docked_bar'));
      expect(dock, findsOneWidget);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(scaffold.floatingActionButton, isNull);
      expect(
        tester.getRect(find.byWidget(scaffold.body!)).bottom,
        lessThanOrEqualTo(tester.getRect(dock).top),
      );
      await tester.tap(find.byKey(const Key('asset_chat_open_button')));
      await tester.pump();
      expect(find.byKey(const Key('asset_chat_panel')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('asset_chat_close_button')));
      await tester.pump();
      expect(find.byKey(const Key('asset_chat_open_button')), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('desktop chat reserves space outside the scrolling content', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pumpAssetPage(tester);
      final dock = find.byKey(const Key('asset_chat_docked_bar'));
      expect(dock, findsOneWidget);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(scaffold.floatingActionButton, isNull);
      expect(
        tester.getRect(find.byWidget(scaffold.body!)).bottom,
        lessThanOrEqualTo(tester.getRect(dock).top),
      );
      await _unmount(tester);
    });

    testWidgets('sticky asset chat entry opens and closes the panel', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpAssetPage(tester);

      expect(find.byKey(const Key('asset_chat_open_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('asset_chat_open_button')));
      await tester.pump();
      expect(find.byKey(const Key('asset_chat_panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('asset_chat_close_button')));
      await tester.pump();
      expect(find.byKey(const Key('asset_chat_panel')), findsNothing);

      await _unmount(tester);
    });

    testWidgets('asset chat money range protection defaults off and persists', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpAssetPage(tester);
      await _expandDiagnosticsSettingsGroup(tester);
      final customizeButton =
          find.byKey(const Key('asset_section_customize_button'));
      await tester.ensureVisible(customizeButton);
      await tester.tap(customizeButton);
      await tester.pump(const Duration(milliseconds: 200));

      final toggle = find.byKey(const Key('asset_chat_money_range_toggle'));
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 200));

      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getBool(
          AssetChatPrivacySettingsService.maskMoneyAmountsKey,
        ),
        isTrue,
      );
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

      await _unmount(tester);
    });

    testWidgets('display mode chips reduce visible sections', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpAssetPage(tester);
      await _expandDiagnosticsSettingsGroup(tester);

      expect(find.byKey(const Key('asset_display_mode_minimum')), findsOne);
      final cardsInFull = tester.widgetList(find.byType(Card)).length;

      await tester.tap(find.byKey(const Key('asset_display_mode_minimum')));
      await tester.pump(const Duration(milliseconds: 100));

      final cardsInMinimum = tester.widgetList(find.byType(Card)).length;
      expect(cardsInMinimum, lessThan(cardsInFull));
      expect(find.textContaining('最重要のみ'), findsWidgets);

      await _unmount(tester);
    });

    testWidgets('calendar cycle navigation updates the range label', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 「今日」を 2026-07-10 に固定 → 表示サイクルは 6/25〜7/24 (給料日既定25)。
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(debugCalendarNow: DateTime(2026, 7, 10)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('2026/6/25〜7/24'), findsNWidgets(2));

      await tester.ensureVisible(
        find.byKey(const Key('asset_calendar_next_month')),
      );
      await tester.tap(find.byKey(const Key('asset_calendar_next_month')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('2026/7/25〜8/24'), findsNWidgets(2));
      expect(find.text('2026/6/25〜7/24'), findsNothing);

      await _unmount(tester);
    });

    testWidgets('past cycle shows the actual summary instead of plan chips', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 「今日」= 2026-07-10 → 表示サイクルは 6/25〜7/24。前サイクル(5/25〜6/24)は
      // 全日が過去なので予定チップの代わりに実績サマリが出る。
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialRecentFlows: <Map<String, dynamic>>[
              <String, dynamic>{
                'action_type': 'conquer',
                'amount': 300000,
                'description': '給料',
                'occurred_at': DateTime(2026, 5, 25, 12).toIso8601String(),
              },
              <String, dynamic>{
                'action_type': 'expense',
                'amount': 12000,
                'description': '食費',
                'occurred_at': DateTime(2026, 6, 10, 12).toIso8601String(),
              },
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // 現在サイクルでは実績サマリは出ず、予定チップが出る。
      expect(
        find.byKey(const Key('asset_calendar_cycle_actual_summary')),
        findsNothing,
      );
      expect(find.text('支払予定合計'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('asset_calendar_prev_month')),
      );
      await tester.tap(find.byKey(const Key('asset_calendar_prev_month')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('2026/5/25〜6/24'), findsNWidgets(2));
      final summary = find.byKey(
        const Key('asset_calendar_cycle_actual_summary'),
      );
      expect(summary, findsOneWidget);
      expect(find.text('支払予定合計'), findsNothing);

      // 実績合算: 収入 300,000 / 支出 12,000 / 差引 +288,000 / 記録 2 日。
      expect(
        find.descendant(of: summary, matching: find.text('¥300,000')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.text('¥12,000')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.text('+¥288,000')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: summary,
          matching: find.textContaining('記録がある日: 2日'),
        ),
        findsOneWidget,
      );

      // さらに前(4/25〜5/24)は記録なし → 空メッセージ。
      await tester.tap(find.byKey(const Key('asset_calendar_prev_month')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.textContaining('この期間に記録されたフローはありません'),
        findsOneWidget,
      );

      await _unmount(tester);
    });

    testWidgets(
      'monthly flow card hides manual income CTA when income exists',
      (tester) async {
        // 当サイクルに収入フロー(conquer)があれば収入¥0ではないので CTA は出ない。
        final now = DateTime.now();
        final cycleStart = AssetLiabilityMonthlyStateStore.salaryCycleStart(
          now,
          salaryDay: AssetSalaryDayStore.defaultSalaryDay,
        );
        final cycleSalary = DateTime(
          cycleStart.year,
          cycleStart.month,
          cycleStart.day,
          12,
        );

        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugInitialRecentFlows: <Map<String, dynamic>>[
                <String, dynamic>{
                  'action_type': 'conquer',
                  'amount': 280000,
                  'description': '給料',
                  'occurred_at': cycleSalary.toIso8601String(),
                },
              ],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.byKey(const Key('asset_monthly_flow_income_cta')),
          findsNothing,
        );

        await _unmount(tester);
      },
    );

    testWidgets('tapping a day reveals the prefill action', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpAssetPage(tester);

      expect(
        find.byKey(const Key('asset_calendar_prefill_flow_button')),
        findsNothing,
      );

      await tester.ensureVisible(
        find.byKey(const Key('asset_calendar_day_15')),
      );
      await tester.tap(find.byKey(const Key('asset_calendar_day_15')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.byKey(const Key('asset_calendar_prefill_flow_button')),
        findsOneWidget,
      );

      await _unmount(tester);
    });

    testWidgets('starts in stored minimum mode', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_management_display_mode_v1': 'minimum',
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpAssetPage(tester);
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('最重要のみ'), findsWidgets);

      await _unmount(tester);
    });

    testWidgets('seeded inflows surface as chips and managed rules', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_expected_inflows_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'seeded_one',
            'date': DateTime(2026, 7, 10).toUtc().toIso8601String(),
            'amount': 5000,
            'label': '臨時収入',
          },
        ]),
        'asset_expected_inflow_rules_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'seeded_rule',
            'day_of_month': 25,
            'amount': 280000,
            'label': '給料',
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // サイクル窓 6/25〜7/24: 単発 7/10 と毎月25日ルールの 6/25 分が窓内。
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(debugCalendarNow: DateTime(2026, 7, 10)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(
        find.byKey(const Key('asset_inflow_chip_seeded_one')),
      );
      expect(
        find.byKey(const Key('asset_inflow_chip_seeded_one')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('asset_inflow_chip_rule_seeded_rule_202606')),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const Key('asset_inflow_rules_button')),
      );
      await tester.tap(find.byKey(const Key('asset_inflow_rules_button')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('毎月25日 給料'), findsOneWidget);

      await _unmount(tester);
    });

    testWidgets('tombstone GC settings dialog edits and saves the config', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_expected_inflow_rules_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'seeded_rule',
            'day_of_month': 25,
            'amount': 280000,
            'label': '給料',
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: AssetManagementPage(
            debugTombstoneGcConfig: AssetTombstoneGcConfig(
              maxCount: 1000,
              maxAgeDays: 365,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(
        find.byKey(const Key('asset_inflow_rules_button')),
      );
      await tester.tap(find.byKey(const Key('asset_inflow_rules_button')));
      await tester.pump(const Duration(milliseconds: 100));

      // 現在値が保持設定ボタンに出ている。
      expect(find.textContaining('保持設定 (1000件/365日)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('asset_tombstone_gc_edit')));
      await tester.pump(const Duration(milliseconds: 100));

      await tester.enterText(
        find.byKey(const Key('asset_tombstone_gc_maxcount')),
        '50',
      );
      await tester.enterText(
        find.byKey(const Key('asset_tombstone_gc_maxage')),
        '90',
      );
      await tester.tap(find.byKey(const Key('asset_tombstone_gc_save')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      // SnackBar で更新を通知し、ボタンラベルも新値へ更新される。
      expect(find.textContaining('最大50件 / 90日'), findsOneWidget);
      expect(find.textContaining('保持設定 (50件/90日)'), findsOneWidget);

      // ローカルにも保存される。
      expect(
        (await AssetExpectedInflowStore.loadGcConfig()).maxCount,
        50,
      );

      await _unmount(tester);
    });

    testWidgets('manual prune button cleans expired tombstones', (
      tester,
    ) async {
      const debtRaw =
          '[{"id":"unknown-owner","at":"2020-01-01T00:00:00.000Z"}]';
      SharedPreferences.setMockInitialValues(<String, Object>{
        'debt_payment_day_override_deleted_v1': debtRaw,
        'asset_expected_inflow_rules_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'seeded_rule',
            'day_of_month': 25,
            'amount': 280000,
            'label': '給料',
          },
        ]),
        // 2020 年の古い削除記録 → inflow は maxAgeDays:10、override は既定365日で
        // どちらも期限切れ → 一括掃除で 2 件 (#part292)。
        'asset_expected_inflow_deleted_ids_v1':
            jsonEncode(<Map<String, String>>[
          <String, String>{'id': 'old1', 'at': '2020-01-01T00:00:00.000Z'},
        ]),
        'asset_management_section_override_deleted_v1':
            jsonEncode(<Map<String, String>>[
          <String, String>{'id': 'chart', 'at': '2020-01-01T00:00:00.000Z'},
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: AssetManagementPage(
            debugTombstoneGcConfig: AssetTombstoneGcConfig(
              maxCount: 1000,
              maxAgeDays: 10,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(
        find.byKey(const Key('asset_inflow_rules_button')),
      );
      await tester.tap(find.byKey(const Key('asset_inflow_rules_button')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const Key('asset_tombstone_gc_edit')));
      await tester.pump(const Duration(milliseconds: 100));

      final preferences = await SharedPreferences.getInstance();
      // 起動時の一括掃除は、帰属未確認の元データを変更しない。
      expect(
        preferences.getString('debt_payment_day_override_deleted_v1'),
        debtRaw,
      );
      final inflowAfterBoot =
          preferences.getString('asset_expected_inflow_deleted_ids_v1');
      expect(inflowAfterBoot, isNotNull);
      expect(inflowAfterBoot, isNot(contains('old1')));
      // 起動後に別ドメインの古い記録を追加し、手動掃除を個別に確認する。
      await preferences.setString(
        'asset_expected_inflow_deleted_ids_v1',
        jsonEncode(<Map<String, String>>[
          <String, String>{
            'id': 'manual-old',
            'at': '2020-01-01T00:00:00.000Z',
          },
        ]),
      );
      await tester.tap(find.byKey(const Key('asset_tombstone_gc_prune')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        preferences.getString('debt_payment_day_override_deleted_v1'),
        debtRaw,
      );
      final inflowAfterManual =
          preferences.getString('asset_expected_inflow_deleted_ids_v1');
      expect(inflowAfterManual, isNotNull);
      expect(inflowAfterManual, isNot(contains('manual-old')));
      expect(find.textContaining('古い削除記録を1件 掃除しました'), findsOneWidget);
      expect(find.textContaining('今回の一括掃除では対象外'), findsOneWidget);

      // 操作案内の既存文言も維持する。上で追加した1件は手動で掃除済み。
      expect(find.textContaining('件 掃除しました'), findsOneWidget);

      await _unmount(tester);
    });

    testWidgets('boot auto-prune physically drops expired tombstones', (
      tester,
    ) async {
      final now = DateTime.now();
      SharedPreferences.setMockInitialValues(<String, Object>{
        // 期限切れ(2020) + 期限内(現在) を混在させる。
        'asset_expected_inflow_deleted_ids_v1':
            jsonEncode(<Map<String, String>>[
          <String, String>{'id': 'old1', 'at': '2020-01-01T00:00:00.000Z'},
          <String, String>{
            'id': 'recent',
            'at': now.toUtc().toIso8601String(),
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpAssetPage(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // boot 自動 prune が期限切れ(old1)を物理削除し、期限内(recent)は残す。
      final raw = (await SharedPreferences.getInstance())
          .getString('asset_expected_inflow_deleted_ids_v1');
      expect(raw, isNotNull);
      expect(raw!.contains('old1'), isFalse);
      expect(raw.contains('recent'), isTrue);

      await _unmount(tester);
    });

    testWidgets('remote section-override tombstone removes local override', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_management_section_overrides_v1': jsonEncode(
          <String, String>{'chart': 'hidden'},
        ),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 他端末で chart の上書きを削除した状態をミラー注入。
      await tester.pumpWidget(
        const MaterialApp(
          home: AssetManagementPage(
            debugSectionOverrideDeletedMirror: <String, dynamic>{
              'ids': <String>['chart'],
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      // カスタマイズダイアログを開き、chart の上書きが「自動」に戻ったことを確認。
      await _expandDiagnosticsSettingsGroup(tester);
      await tester.ensureVisible(
        find.byKey(const Key('asset_section_customize_button')),
      );
      await tester.tap(find.byKey(const Key('asset_section_customize_button')));
      await tester.pump(const Duration(milliseconds: 200));

      final dropdown = tester
          .widget<DropdownButton<AssetManagementSectionVisibilityOverride>>(
        find.byKey(const Key('asset_section_override_chart')),
      );
      expect(dropdown.value, AssetManagementSectionVisibilityOverride.auto);

      await _unmount(tester);
    });

    testWidgets('remote debt-override tombstone removes it via fake repo', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // fake repo が debt_1/debt_2 の支払日上書きを返す。他端末が debt_1 を削除した
      // 状態をミラー注入 → boot pull + ロード除外で debt_1 が消え、repo へ保存される。
      final repo = _FakeDebtOverrideRepository(<String, int>{
        'debt_1': 27,
        'debt_2': 5,
      });

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            assetLiabilityRepository: repo,
            debugDebtOverrideDeletedMirror: const <String, dynamic>{
              'ids': <String>['debt_1'],
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // 削除伝播の結果が repo へ保存される(debt_1 除外 / debt_2 維持)。
      expect(repo.savedDebtOverrides, isNotNull);
      expect(repo.savedDebtOverrides!.containsKey('debt_1'), isFalse);
      expect(repo.savedDebtOverrides!['debt_2'], 5);

      await _unmount(tester);
    });

    testWidgets('revolving config syncs from server mirror on a fresh device', (
      tester,
    ) async {
      // 端末A が保存したリボ設定を集約ミラー値へエンコードする(端末A の upload 相当)。
      final mirrorValue = AssetRevolvingCreditConfigStore.encodeMirrorValue(
        <String, AssetLiabilityRevolvingCreditConfig>{
          'aupay': const AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 10000,
            creditLimit: 500000,
          ),
        },
      );

      // 端末B はローカル空(別ブラウザ/別ログイン)で起動する。
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugRevolvingConfigsMirror: mirrorValue,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // 起動時にミラーから復元され、端末B のローカルにも書き戻される。
      final synced = await const AssetRevolvingCreditConfigStore().load();
      expect(synced.keys, contains('aupay'));
      expect(synced['aupay']!.monthlyAmount, 10000);
      expect(synced['aupay']!.creditLimit, 500000);

      await _unmount(tester);
    });

    testWidgets('local revolving config is not clobbered by the mirror', (
      tester,
    ) async {
      // 端末B が既にローカル設定を持つ場合、ミラーは上書きしない(安全側)。
      SharedPreferences.setMockInitialValues(<String, Object>{
        AssetRevolvingCreditConfigStore.prefsKey: jsonEncode(
          AssetRevolvingCreditConfigStore.encodeMirrorValue(
            <String, AssetLiabilityRevolvingCreditConfig>{
              'aupay': const AssetLiabilityRevolvingCreditConfig(
                monthlyAmount: 3000,
                creditLimit: 100000,
              ),
            },
          ),
        ),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugRevolvingConfigsMirror:
                AssetRevolvingCreditConfigStore.encodeMirrorValue(
              <String, AssetLiabilityRevolvingCreditConfig>{
                'aupay': const AssetLiabilityRevolvingCreditConfig(
                  monthlyAmount: 99999,
                  creditLimit: 999999,
                ),
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // ローカル値(3000)が維持され、ミラー値(99999)では上書きされない。
      final local = await const AssetRevolvingCreditConfigStore().load();
      expect(local['aupay']!.monthlyAmount, 3000);

      await _unmount(tester);
    });

    testWidgets('main account syncs from server mirror on a fresh device', (
      tester,
    ) async {
      // 端末B はローカル空(別ブラウザ/別ログイン)で起動する。
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: AssetManagementPage(
            debugMainAccountMirror: <String, dynamic>{'id': 'smbc_otsuka'},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // 端末A のメイン口座IDが起動時に復元され、ローカルへも書き戻される。
      expect(
        await const AssetManagementMainAccountStore().load(),
        'smbc_otsuka',
      );

      await _unmount(tester);
    });

    testWidgets('watchlist syncs from server mirror on a fresh device', (
      tester,
    ) async {
      // 端末A が保存したウォッチリストを集約ミラー値へエンコードする。
      final mirrorValue = AssetWatchlistService.encodeMirrorValue(
        <AssetWatchlistEntry>[
          AssetWatchlistEntry(
            assetType: 'gold',
            group: 'invest',
            memo: 'hedge',
            addedAt: DateTime.utc(2026, 6, 14),
          ),
        ],
      );

      // 端末B はローカル空で起動する。
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugWatchlistMirror: mirrorValue,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // 起動時にミラーから復元され、端末B のローカルにも書き戻される。
      final synced = await const AssetWatchlistService().loadEntries();
      expect(synced.map((e) => e.assetType), contains('gold'));

      await _unmount(tester);
    });

    testWidgets('remote inflow tombstone removes the matching local chip', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_expected_inflows_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'keep_me',
            'date': DateTime(2026, 7, 10).toUtc().toIso8601String(),
            'amount': 5000,
            'label': '残す入金',
          },
          <String, dynamic>{
            'id': 'delete_me',
            'date': DateTime(2026, 7, 12).toUtc().toIso8601String(),
            'amount': 8000,
            'label': '他端末で削除',
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 他端末が delete_me を削除した状態をミラー経由で注入。
      // サイクル窓 6/25〜7/24 に seed 日付が入るよう「今日」を固定する。
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInflowDeletedIdsMirror: const <String, dynamic>{
              'ids': <String>['delete_me'],
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(
        find.byKey(const Key('asset_inflow_chip_keep_me')),
      );
      expect(
        find.byKey(const Key('asset_inflow_chip_keep_me')),
        findsOneWidget,
      );
      // 削除トゥームストーンが伝播し、該当チップは消えている。
      expect(
        find.byKey(const Key('asset_inflow_chip_delete_me')),
        findsNothing,
      );

      await _unmount(tester);
    });

    testWidgets('hidden override removes an essential section', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_management_section_overrides_v1': jsonEncode(
          <String, String>{'calendar': 'hidden'},
        ),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpAssetPage(tester);
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('asset_calendar_prev_month')), findsNothing);

      await _unmount(tester);
    });

    testWidgets('bulk payment-source assign clears all missing sources', (
      tester,
    ) async {
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      await tester.binding.setSurfaceSize(const Size(1200, 3200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 預金1口座 + 原資未設定の負債2件 → 一括設定ボタンが出る。
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '三井住友銀行大塚支店': 500000,
                'モビット': -300000,
                'アコムカードローン': -200000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await _expandAlertsCard(tester);

      final bulkButton = find.byKey(
        const Key('asset_payment_source_bulk_assign'),
      );
      expect(bulkButton, findsOneWidget);

      await tester.ensureVisible(bulkButton);
      await tester.tap(bulkButton);
      // モーダルボトムシートの表示アニメーション (有限) を確実に完了させる。
      // ページに常駐アニメーションがあり pumpAndSettle はタイムアウトするため固定 pump。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // プレビューシート → 「今月だけ設定」で確定。
      final applyMonthly = find.byKey(
        const Key('asset_payment_source_bulk_apply_monthly'),
      );
      expect(applyMonthly, findsOneWidget);
      await tester.tap(applyMonthly);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // 適用が実行されたことを SnackBar で確認。
      expect(find.textContaining('原資口座を設定しました'), findsOneWidget);
      // 適用後は全件原資が設定され、一括設定ボタンが消える。
      expect(
        find.byKey(const Key('asset_payment_source_bulk_assign')),
        findsNothing,
      );

      // SnackBar の自動消滅タイマー (既定4秒) を drain してから unmount しないと、
      // 保留タイマーが後続テストの FakeAsync zone へ漏れて "did not complete" になる。
      await tester.pump(const Duration(seconds: 5));
      await _unmount(tester);
    });

    testWidgets('zero-yen payment is shown only in the gray review section', (
      tester,
    ) async {
      final dateKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final repo = _FakeDebtOverrideRepository(
        const <String, int>{},
        monthlyState: const AssetLiabilityMonthlyState(
          paymentOverrides: <String, double>{
            AssetLiabilityPlanningService.jibunBankCardLoanAccountId: 0,
            'paypay_card': 5000,
          },
        ),
      );
      await tester.binding.setSurfaceSize(const Size(1200, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            assetLiabilityRepository: repo,
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 50000,
                'じぶん銀行カードローン': -100000,
                'PayPayカード': -10000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      final actionSection =
          find.byKey(const Key('asset_payment_risk_action_section'));
      final reviewSection =
          find.byKey(const Key('asset_payment_risk_review_only_section'));
      expect(actionSection, findsOneWidget);
      expect(reviewSection, findsOneWidget);
      expect(
        find.descendant(
          of: actionSection,
          matching: find.text('PayPayカード'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: actionSection,
          matching: find.text('じぶん銀行カードローン'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: reviewSection,
          matching: find.text('じぶん銀行カードローン'),
        ),
        findsOneWidget,
      );

      final reviewBadge = find.byKey(
        const Key('asset_payment_risk_status_review_27'),
      );
      expect(reviewBadge, findsOneWidget);
      final reviewBadgeText = tester.widget<Text>(
        find.descendant(
          of: reviewBadge,
          matching: find.text('確認のみ'),
        ),
      );
      expect(reviewBadgeText.style?.color, const Color(0xFF64748B));

      await _unmount(tester);
    });

    for (final width in <double>[1200, 390]) {
      testWidgets('forecast search reaches its visible card at $width',
          (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.standard.storageId,
        });
        await tester.binding.setSurfaceSize(Size(width, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugNow: DateTime(2026, 6, 20),
              debugCalendarNow: DateTime(2026, 6, 20),
              debugInitialAssetData: const {
                '2026-06-20': {'synthetic cash': 10000.0},
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(
          find.byKey(const Key('asset_section_search_appbar_button')),
        );
        await tester.pump(const Duration(milliseconds: 400));
        final search = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.hintText?.startsWith('カード名・項目名') == true,
        );
        await tester.enterText(search, '将来');
        await tester.pump(const Duration(milliseconds: 100));
        final result = find.text('将来残高予測');
        expect(result, findsOneWidget);
        await tester.tap(result);
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(search, findsNothing);
        final title = find.textContaining('将来残高予測(今後');
        expect(title, findsOneWidget);
        final rect = tester.getRect(title);
        expect(rect.bottom, greaterThan(0));
        expect(rect.top, lessThan(844));
        expect(tester.takeException(), isNull);
        await _unmount(tester);
      });
    }

    testWidgets('forecast search omits the card when there is no data',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_management_display_mode_v1':
            AssetManagementDisplayMode.standard.storageId,
      });
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugNow: DateTime(2026, 6, 20),
            debugCalendarNow: DateTime(2026, 6, 20),
            debugInitialAssetData: const {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('将来残高予測(今後'), findsNothing);
      await tester.tap(
        find.byKey(const Key('asset_section_search_appbar_button')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final search = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText?.startsWith('カード名・項目名') == true,
      );
      await tester.enterText(search, '将来');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('将来残高予測'), findsNothing);
      expect(find.textContaining('一致するカード・項目がありません'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });

    testWidgets('shortfall warning appears and clears via expected inflow', (
      tester,
    ) async {
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 10000,
                'モビット': -300000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // サイクル窓 6/25〜7/24 / 今日=7/10: モビット既定支払日15日(7/15)の
      // 予定額が現金1万を超え、ショート警告が出る。
      await tester.ensureVisible(
        find.byKey(const Key('asset_calendar_add_inflow_button')),
      );
      expect(find.textContaining('期間内の最大不足:'), findsOneWidget);
      expect(
        find.byKey(const Key('asset_shift_payment_mobit')),
        findsOneWidget,
      );

      // 回避ライン額がプリフィルされた入金予定を登録すると警告が消える。
      await tester.tap(
        find.byKey(const Key('asset_calendar_add_inflow_button')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('追加'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const Key('asset_calendar_add_inflow_button')),
        findsNothing,
      );
      expect(find.textContaining('期間内の最大不足:'), findsNothing);

      await _unmount(tester);
    });

    testWidgets('recurring inflow before payday prevents the shortfall', (
      tester,
    ) async {
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_expected_inflow_rules_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'r_cover',
            'day_of_month': 14,
            'amount': 100000,
            'label': '給料前入金',
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 10000,
                'モビット': -300000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // 14日(7/14)の繰り返し入金が15日(7/15)のモビット返済を覆い、警告は出ない。
      expect(
        find.byKey(const Key('asset_calendar_add_inflow_button')),
        findsNothing,
      );
      expect(find.textContaining('期間内の最大不足:'), findsNothing);

      await _unmount(tester);
    });

    testWidgets(
        'account shortfall banner links a transfer task and clears on create',
        (tester) async {
      // 全体では黒字(三井住友 500000)でも、モビットの支払原資に割り当てた
      // 現金だけが不足する。先読みバナー→移動タスク作成→見込み残高へ即時
      // 反映されてバナーが解消するまでを検証する。
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      SharedPreferences.setMockInitialValues(<String, Object>{
        AssetLiabilityMonthlyStateStore.defaultPaymentSourcePrefsKey:
            jsonEncode(<String, String>{'mobit': 'wallet_cash'}),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 1000,
                '三井住友銀行大塚支店': 500000,
                'モビット': -45000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await _expandAlertsCard(tester);

      expect(
        find.byKey(const Key('asset_account_shortfall_banner')),
        findsOneWidget,
      );

      // 三井住友→現金の移動提案がタスク化ボタン付きで表示される。
      final createButton = find.byKey(
        const Key('asset_account_shortfall_create_task_wallet_cash'),
      );
      expect(createButton, findsOneWidget);

      await tester.tap(createButton);
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Transfer task created.'), findsOneWidget);
      // 保留中の口座移動が見込み残高に反映され、バナーが解消される。
      expect(
        find.byKey(const Key('asset_account_shortfall_banner')),
        findsNothing,
      );

      await _unmount(tester);
    });

    testWidgets(
        'reconciliation uses confirmed date and keeps revolving settings', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_management_display_mode_v1': 'full',
      });
      final now = DateTime(2026, 10, 11);
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      final mirrorValue = AssetRevolvingCreditConfigStore.encodeMirrorValue(
        <String, AssetLiabilityRevolvingCreditConfig>{
          'aupay_card': const AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 10000,
            creditLimit: 500000,
          ),
        },
      );
      await tester.binding.setSurfaceSize(const Size(1200, 3200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugNow: now,
            debugRevolvingConfigsMirror: mirrorValue,
            assetLiabilityRepository: _FakeDebtOverrideRepository(
              <String, int>{},
              monthlyState: AssetLiabilityMonthlyState(
                paymentOverrides: const <String, double>{'aupay_card': 77541},
                confirmedPaymentDays: const <String, double>{'aupay_card': 13},
                billingConfirmedAccountIds: const <String>{'aupay_card'},
                cardStatementLines: <AssetLiabilityCardStatementLine>[
                  AssetLiabilityCardStatementLine(
                    id: 'confirmed_bill_line',
                    billingAccountId: 'aupay_card',
                    billingAccountName: 'auPayカード',
                    description: 'Synthetic statement',
                    amount: 1000,
                    postedAt: DateTime(2026, 9, 11),
                  ),
                ],
              ),
            ),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 50000,
                'auPayカード': -100000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await _expandBoardGroups(tester);
      expect(find.text('カード明細取り込み・照合'), findsOneWidget);
      expect(find.textContaining('今回の返済予定: 13日 ¥77,541。'), findsOneWidget);
      expect(find.textContaining('25日の返済予定'), findsNothing);
      expect(find.textContaining('返済日: 毎月25日'), findsOneWidget);
      expect(find.textContaining('リボ設定: 最低返済 ¥10,000'), findsOneWidget);
      await _unmount(tester);
    });
    testWidgets('revolving payoff chip and payday rule appear on debt cards', (
      tester,
    ) async {
      // auPayカードに返済ルール設定 → 概算期間と返済日の内訳が出る。
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      final mirrorValue = AssetRevolvingCreditConfigStore.encodeMirrorValue(
        <String, AssetLiabilityRevolvingCreditConfig>{
          'aupay_card': const AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 10000,
            newUsageAmount: 20000,
            creditLimit: 500000,
          ),
        },
      );
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugRevolvingConfigsMirror: mirrorValue,
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 50000,
                'auPayカード': -100000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await _expandBoardGroups(tester);

      expect(
        find.byKey(const Key('asset_revolving_payoff_chip_aupay_card')),
        findsOneWidget,
      );
      expect(find.textContaining('リボ: 概算残り'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('revolving:aupay_card:新規利用額')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('revolving:aupay_card:利用限度額')),
        findsOneWidget,
      );
      expect(find.textContaining('返済日: 毎月25日'), findsOneWidget);
      expect(find.textContaining('新規利用分は返済日に全額返済'), findsWidgets);

      await _unmount(tester);
    });

    testWidgets(
        'revolving inline chips show months, principal estimate, and tooltip only for revolving debt',
        (tester) async {
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      final mirrorValue = AssetRevolvingCreditConfigStore.encodeMirrorValue(
        <String, AssetLiabilityRevolvingCreditConfig>{
          'aupay_card': const AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 10000,
            newUsageAmount: 20000,
            creditLimit: 500000,
          ),
        },
      );
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugRevolvingConfigsMirror: mirrorValue,
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 50000,
                'auPayカード': -100000,
                'モビット': -80000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      final payoffTooltipFinder = find.byKey(
        const Key('asset_revolving_payoff_chip_aupay_card'),
      );
      final principalTooltipFinder = find.byKey(
        const Key('asset_revolving_principal_chip_aupay_card'),
      );
      expect(payoffTooltipFinder, findsOneWidget);
      expect(principalTooltipFinder, findsOneWidget);
      expect(find.textContaining('リボ: 概算残り'), findsOneWidget);
      expect(find.textContaining('今月元金 '), findsOneWidget);

      final payoffTooltip = tester.widget<Tooltip>(payoffTooltipFinder);
      final principalTooltip = tester.widget<Tooltip>(principalTooltipFinder);
      expect(payoffTooltip.message, contains('概算'));
      expect(payoffTooltip.message, contains('請求=リボ設定額'));
      expect(principalTooltip.message, contains('概算'));
      expect(principalTooltip.message, contains('請求=リボ設定額'));

      expect(find.text('モビット'), findsWidgets);
      expect(
        find.byKey(const Key('asset_revolving_payoff_chip_mobit')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('asset_revolving_principal_chip_mobit')),
        findsNothing,
      );

      await _unmount(tester);
    });

    testWidgets(
        'typed revolving field values survive the rebuild their own '
        'onChanged triggers', (tester) async {
      // 最低返済額/新規利用額/利用限度額はTextFormField(initialValue:)ではなく
      // 永続的なTextEditingControllerを使う（他の支払入力欄と同じパターン）。
      // 複数回の入力の後も直前の値が表示され続けることを確認する。
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      final mirrorValue = AssetRevolvingCreditConfigStore.encodeMirrorValue(
        <String, AssetLiabilityRevolvingCreditConfig>{
          'aupay_card': const AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 0,
            newUsageAmount: 0,
            creditLimit: 0,
          ),
        },
      );
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugRevolvingConfigsMirror: mirrorValue,
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 50000,
                'auPayカード': -100000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      final minimumPaymentField =
          find.byKey(const ValueKey('revolving:aupay_card:最低返済額'));
      expect(minimumPaymentField, findsOneWidget);

      // 1文字ずつ入力し、onChangedのたびにsetStateで再構築が起きても
      // それまでに入力した文字が消えないことを確認する（実機での再現条件）。
      await tester.enterText(minimumPaymentField, '1');
      await tester.pump();
      await tester.enterText(minimumPaymentField, '15');
      await tester.pump();
      await tester.enterText(minimumPaymentField, '150');
      await tester.pump();
      await tester.enterText(minimumPaymentField, '15000');
      await tester.pump();

      expect(find.text('15000'), findsOneWidget);

      await _unmount(tester);
    });

    testWidgets('safety balance setting persists and updates availability', (
      tester,
    ) async {
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{'財布(現金)': 50000},
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await _expandBoardGroups(tester);

      final field = find.byKey(const Key('asset_safety_balance_field'));
      await tester.ensureVisible(field);
      await tester.enterText(field, '30000');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 200));

      final store = await SharedPreferences.getInstance();
      expect(store.getDouble('asset_minimum_safety_balance_v1'), 30000);
      // 使用可能額カードの安全余裕表示にも反映される。
      expect(find.textContaining('安全余裕 ¥30,000'), findsWidgets);

      await _unmount(tester);
    });

    testWidgets(
        'safety balance below 5,000 shows and hides low reserve warning',
        (tester) async {
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{'財布(現金)': 50000},
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await _expandBoardGroups(tester);

      expect(
        find.byKey(const Key('asset_safety_balance_low_warning')),
        findsNothing,
      );

      final field = find.byKey(const Key('asset_safety_balance_field'));
      await tester.ensureVisible(field);
      await tester.enterText(field, '3000');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const Key('asset_safety_balance_low_warning')),
        findsOneWidget,
      );

      await tester.enterText(field, '10000');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const Key('asset_safety_balance_low_warning')),
        findsNothing,
      );

      await _unmount(tester);
    });

    testWidgets('living expense priority toggle immediately reorders actions', (
      tester,
    ) async {
      // The action list displays only its first eight entries. Keep the
      // fixture date stable so later overdue payments cannot displace it.
      final now = DateTime(2026, 9, 2);
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 3200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Isolate the two actions under test from date-dependent default bills.
      // The page only renders eight actions; unrelated bills must not decide
      // whether either target action is present in this ordering test.
      final defaultBills = const AssetLiabilityPlanningService().buildWorkbook(
        latestSnapshot: const <String, double>{},
        baseDate: now,
        includeDefaultFixedPayments: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugNow: now,
            assetLiabilityRepository: _FakeDebtOverrideRepository(
              <String, int>{'mobit': now.day - 1},
              monthlyState: AssetLiabilityMonthlyState(
                paidAccountNames: <String>{
                  for (final row in defaultBills.cashflowRows) row.accountName,
                },
              ),
            ),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 1000,
                'モビット': -300000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await _expandBoardGroups(tester);

      final toggle = find.byKey(
        const Key('asset_living_expense_priority_toggle'),
      );
      final livingExpense = find.text('本日の生活費が不足しています');
      final overdue = find.text('モビットが期限超過です');
      expect(toggle, findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(livingExpense, findsOneWidget);
      expect(overdue, findsOneWidget);
      expect(
        tester.getTopLeft(overdue).dy,
        lessThan(tester.getTopLeft(livingExpense).dy),
      );

      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(livingExpense, findsOneWidget);
      expect(overdue, findsOneWidget);
      expect(
        tester.getTopLeft(livingExpense).dy,
        lessThan(tester.getTopLeft(overdue).dy),
      );

      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(overdue, findsOneWidget);
      expect(
        tester.getTopLeft(overdue).dy,
        lessThan(tester.getTopLeft(livingExpense).dy),
      );

      await _unmount(tester);
    });

    testWidgets('repayment shortfall shows a discipline violation', (
      tester,
    ) async {
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      final monthKey =
          AssetLiabilityMonthlyStateStore.formatSalaryCycleMonthKey(now);
      final mirrorValue = AssetRevolvingCreditConfigStore.encodeMirrorValue(
        <String, AssetLiabilityRevolvingCreditConfig>{
          'famipay_card': const AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 5000,
            newUsageAmount: 30000,
          ),
        },
      );
      SharedPreferences.setMockInitialValues(<String, Object>{
        AssetLiabilityMonthlyStateStore.actualPaymentPrefsKey: jsonEncode(
          <String, Map<String, double>>{
            monthKey: <String, double>{'famipay_card': 5000},
          },
        ),
        AssetLiabilityMonthlyStateStore.paidPrefsKey: jsonEncode(
          <String, List<String>>{
            monthKey: <String>['famipay_card'],
          },
        ),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugRevolvingConfigsMirror: mirrorValue,
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 50000,
                'ファミペイ': -100000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await _expandBoardGroups(tester);

      expect(
        find.byKey(const Key('asset_discipline_violation_badge')),
        findsOneWidget,
      );
      expect(find.textContaining('不足30,000円'), findsWidgets);
      expect(
        find.byKey(const Key('asset_discipline_apply_escape_famipay_card')),
        findsNothing,
      );

      await _unmount(tester);
    });

    testWidgets(
      'revolving debt renders total interest warning and opens simulator',
      (tester) async {
        final now = DateTime.now();
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        final monthKey =
            AssetLiabilityMonthlyStateStore.formatSalaryCycleMonthKey(now);
        final mirrorValue = AssetRevolvingCreditConfigStore.encodeMirrorValue(
          <String, AssetLiabilityRevolvingCreditConfig>{
            'famipay_card': const AssetLiabilityRevolvingCreditConfig(
              monthlyAmount: 5000,
              newUsageAmount: 30000,
            ),
          },
        );
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetLiabilityMonthlyStateStore.actualPaymentPrefsKey: jsonEncode(
            <String, Map<String, double>>{
              monthKey: <String, double>{'famipay_card': 5000},
            },
          ),
          AssetLiabilityMonthlyStateStore.paidPrefsKey: jsonEncode(
            <String, List<String>>{
              monthKey: <String>['famipay_card'],
            },
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 3200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugCalendarNow: DateTime(2026, 7, 10),
              debugRevolvingConfigsMirror: mirrorValue,
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 50000,
                  'ファミペイ': -250000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await _expandBoardGroups(tester);

        expect(
          find.byKey(const Key('asset_discipline_total_interest_famipay_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_debt_trend_total_interest_famipay_card')),
          findsOneWidget,
        );
        expect(find.textContaining('24ヶ月完済ライン'), findsWidgets);
        expect(
          find.byKey(
            const Key('asset_debt_trend_interest_warning_famipay_card'),
          ),
          findsOneWidget,
        );

        final simulateButton = find.byKey(
          const Key('asset_debt_trend_simulate_famipay_card'),
        );
        expect(simulateButton, findsOneWidget);
        await tester.ensureVisible(simulateButton);
        await tester.tap(simulateButton);
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('revolving_extra_payment_input')),
          findsOneWidget,
        );
        await tester.tap(find.text('閉じる'));
        await tester.pump(const Duration(milliseconds: 200));

        await _unmount(tester);
      },
    );

    testWidgets(
      'overdue bulk confirm dialog marks selected overdue debts paid',
      (tester) async {
        final now = DateTime(2026, 9, 5);
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 3200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final defaultBills =
            const AssetLiabilityPlanningService().buildWorkbook(
          latestSnapshot: const <String, double>{},
          baseDate: now,
          includeDefaultFixedPayments: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugNow: now,
              assetLiabilityRepository: _FakeDebtOverrideRepository(
                const <String, int>{
                  'mobit': 1,
                  'acom_card_loan': 2,
                },
                monthlyState: AssetLiabilityMonthlyState(
                  paidAccountNames: <String>{
                    for (final row in defaultBills.cashflowRows) row.accountId,
                    for (final row in defaultBills.cashflowRows)
                      row.accountName,
                  },
                ),
              ),
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 500000,
                  'モビット': -100000,
                  'アコムカードローン': -80000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        final openButton = find.byKey(
          const Key('asset_overdue_bulk_confirm_button'),
        );
        expect(openButton, findsOneWidget);
        expect(find.text('超過未払いをまとめて確認 (2件)'), findsOneWidget);

        await tester.ensureVisible(openButton);
        await tester.tap(openButton);
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_overdue_bulk_confirm_dialog')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('overdue_bulk_item_mobit')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('overdue_bulk_item_acom_card_loan')),
          findsOneWidget,
        );
        expect(find.text('選択した2件を支払済みにする'), findsOneWidget);

        await tester
            .tap(find.byKey(const Key('overdue_bulk_clear_all_button')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('asset_overdue_bulk_apply_button')),
              )
              .onPressed,
          isNull,
        );

        await tester.tap(
          find.byKey(const Key('overdue_bulk_select_all_button')),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(
          find.byKey(const Key('overdue_bulk_item_acom_card_loan')),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('選択した1件を支払済みにする'), findsOneWidget);

        final applyButton = find.byKey(
          const Key('asset_overdue_bulk_apply_button'),
        );
        await tester.ensureVisible(applyButton);
        await tester.tap(applyButton);
        // Allow the dialog dismissal animation and async state persistence to finish.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_overdue_bulk_confirm_dialog')),
          findsNothing,
        );
        expect(find.text('✅ 超過未払い1件を支払済みにしました'), findsOneWidget);
        expect(find.text('超過未払いをまとめて確認 (1件)'), findsOneWidget);

        await tester.ensureVisible(openButton);
        await tester.tap(openButton);
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const Key('overdue_bulk_item_mobit')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('overdue_bulk_item_acom_card_loan')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('overdue_bulk_cancel_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await _unmount(tester);
      },
    );

    testWidgets('triage guide card shows staged first steps in crisis', (
      tester,
    ) async {
      // 現金1,000円 + 負債 → 「まず、これだけ」カードが生活費確保を最優先で出す。
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 1000,
                '三井住友銀行大塚支店': 500000,
                'モビット': -3200000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await _expandBoardGroups(tester);

      expect(
        find.byKey(const Key('asset_triage_guide_card')),
        findsOneWidget,
      );
      expect(find.textContaining('まず、これだけ'), findsWidgets);
      expect(find.textContaining('食費・移動費を確保する'), findsOneWidget);
      // 負債 320万 ≥ 300万 → 専門窓口の案内も出る。
      expect(find.textContaining('一人で抱えないでください'), findsOneWidget);

      await _unmount(tester);
    });

    testWidgets('payment source missing banner lists unset payment sources', (
      tester,
    ) async {
      // PayPay の支払原資口座が未設定 → 最上部バナーで件数・金額と、残高付きの
      // 設定候補口座 + 原資未設定一覧へのジャンプ導線を出す。
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 1000,
                '三井住友銀行大塚支店': 500000,
                'PayPay': -20000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await _expandAlertsCard(tester);
      await _expandBoardGroups(tester);

      expect(
        find.byKey(const Key('asset_payment_source_missing_banner')),
        findsOneWidget,
      );
      expect(
        find.textContaining('支払原資口座が未設定の支払い'),
        findsOneWidget,
      );
      // 残高最大の三井住友大塚支店が候補として提示される (現在残高付き)。
      // 本番経路ではデフォルト固定費 (家賃等) も原資未設定になるため複数行出る。
      expect(
        find.textContaining('候補: 三井住友銀行大塚支店（現在 ¥500,000'),
        findsWidgets,
      );
      expect(
        find.byKey(const Key('asset_payment_source_missing_jump')),
        findsOneWidget,
      );

      await _unmount(tester);
    });

    testWidgets('card reconciliation shows fix actions for mismatches', (
      tester,
    ) async {
      // KDDI(5764) を PayPay カード請求に含めるが、PayPay の請求額は 20000 →
      // 設定内訳の不一致と明細未取込の両方の解消アクションが出る。
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      SharedPreferences.setMockInitialValues(<String, Object>{
        AssetLiabilityMonthlyStateStore.defaultCardBillingPrefsKey: jsonEncode(
          <String, String>{'kddi_provider': 'paypay_card'},
        ),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 50000,
                'KDDI': -5764,
                'PayPay': -20000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await _expandBoardGroups(tester);

      final breakdownFix = find.byKey(
        const Key(
          'asset_card_recon_fix_adjustConfiguredBreakdown_paypay_card',
        ),
      );
      await tester.ensureVisible(breakdownFix);
      expect(breakdownFix, findsOneWidget);

      final importFix = find.byKey(
        const Key('asset_card_recon_fix_importStatement_paypay_card'),
      );
      expect(importFix, findsOneWidget);

      // 設定内訳合計(KDDI 5,764)のセルは不一致ハイライト(琥珀色)になる。
      final configuredCells = tester.widgetList<Text>(find.text('¥5,764'));
      expect(
        configuredCells.any(
          (text) => text.style?.color == const Color(0xFFD97706),
        ),
        isTrue,
      );

      // 取り込みアクションのタップで初めて選択案内メッセージが出る
      // (説明文の常時表示と区別するため、タップ前は無いことを先に確認)。
      expect(find.textContaining('を選択しました'), findsNothing);
      await tester.ensureVisible(importFix);
      await tester.tap(importFix);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('を選択しました'), findsOneWidget);

      await _unmount(tester);
    });

    testWidgets('salary inflow suggestion registers a monthly rule in one tap',
        (tester) async {
      // 給与明細/salary_incomes でのみ給料を管理していると入金予定ルールが
      // 未登録になり、asOf 起点カレンダーでは次サイクル頭の見込み残高が細く
      // 見える (#3799)。最新給与額のワンタップ登録導線を検証する。
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialPayslipSalaryIncomes: const <Map<String, dynamic>>[
              <String, dynamic>{'pay_date': '2026-05-25', 'amount': 400000},
              <String, dynamic>{'pay_date': '2026-06-25', 'amount': 452815},
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(
        find.byKey(const Key('asset_salary_inflow_suggestion')),
      );
      // 最新 (6/25) の手取りが提示される。
      expect(
        find.textContaining('給料 ¥452,815 を毎月25日に登録'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('asset_salary_inflow_register')));
      await tester.pump(const Duration(milliseconds: 200));

      // 登録後は導線が消え、サイクル窓内 (6/25) の給料チップとして反映される。
      expect(
        find.byKey(const Key('asset_salary_inflow_suggestion')),
        findsNothing,
      );
      expect(find.textContaining('6/25 給料 ¥452,815'), findsOneWidget);

      await _unmount(tester);
    });

    testWidgets('salary suggestion stays hidden when a salary rule exists',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_expected_inflow_rules_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'r_salary',
            'day_of_month': 25,
            'amount': 450000,
            'label': '給料',
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialPayslipSalaryIncomes: const <Map<String, dynamic>>[
              <String, dynamic>{'pay_date': '2026-06-25', 'amount': 452815},
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const Key('asset_salary_inflow_suggestion')),
        findsNothing,
      );

      await _unmount(tester);
    });

    testWidgets('dismissing the salary suggestion persists to prefs',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialPayslipSalaryIncomes: const <Map<String, dynamic>>[
              <String, dynamic>{'pay_date': '2026-06-25', 'amount': 452815},
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(
        find.byKey(const Key('asset_salary_inflow_dismiss')),
      );
      await tester.tap(find.byKey(const Key('asset_salary_inflow_dismiss')));
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const Key('asset_salary_inflow_suggestion')),
        findsNothing,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool('asset_salary_inflow_prompt_dismissed_v1'),
        isTrue,
      );

      await _unmount(tester);
    });

    testWidgets('post-payday inflow keeps warning but shift previews clear', (
      tester,
    ) async {
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_expected_inflow_rules_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'r_late',
            'day_of_month': 20,
            'amount': 100000,
            'label': '後半入金',
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugCalendarNow: DateTime(2026, 7, 10),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 10000,
                'モビット': -300000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // 入金(7/20)が返済日(7/15)より後ろなので警告は残る。
      await tester.ensureVisible(
        find.byKey(const Key('asset_calendar_add_inflow_button')),
      );
      expect(find.textContaining('期間内の最大不足:'), findsOneWidget);
      // ただし26日へ移せば次回支払は 7/26 = 次サイクル(給料日後)扱いになり、
      // 当サイクルの支払が消えるため事前判定が「回避できます」。
      expect(find.textContaining('の設定を26日へ(試算上の不足なし)'), findsOneWidget);

      await _unmount(tester);
    });

    testWidgets('revolving balance growth surfaces the monthly debt trend card',
        (tester) async {
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      final priorMonth = DateTime(now.year, now.month - 1, 1);
      final priorKey = '${priorMonth.year.toString().padLeft(4, '0')}-'
          '${priorMonth.month.toString().padLeft(2, '0')}';
      // 前月末のモビット残高 3 万円を履歴に仕込み、今月 30 万へ増加させる。
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_account_balance_history_v1': jsonEncode(<String, dynamic>{
          priorKey: <String, dynamic>{'mobit': 30000},
        }),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 500000,
                'モビット': -300000,
              },
            },
          ),
        ),
      );
      // 履歴の非同期ロード → setState → 再描画を待つ。
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await _expandBoardGroups(tester);

      expect(
        find.textContaining('家計トラッカー（給料日サイクル / 負債トレンド）'),
        findsOneWidget,
      );
      expect(find.textContaining('残高が先月より増加'), findsWidgets);

      await _unmount(tester);
    });

    testWidgets(
        'an existing revolving balance complies when the payday rule is scheduled',
        (tester) async {
      final now = DateTime.now();
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      // 既存残高は一括返済を求めず、新規利用分を返済日に全額上乗せする。
      final mirrorValue = AssetRevolvingCreditConfigStore.encodeMirrorValue(
        <String, AssetLiabilityRevolvingCreditConfig>{
          'famipay_card': const AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 5000,
            newUsageAmount: 30000,
          ),
        },
      );
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 3000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugRevolvingConfigsMirror: mirrorValue,
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '財布(現金)': 500000,
                'ファミペイ': -100000,
              },
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await _expandBoardGroups(tester);

      expect(find.textContaining('借金しない宣言モニター'), findsOneWidget);
      expect(find.textContaining('新規利用分は返済日に全額返済: 検出なし（未照合）'), findsWidgets);
      expect(find.textContaining('カードは全額一括'), findsNothing);

      await _unmount(tester);
    });
    testWidgets(
      'completed one-shot policy restores its memo and suppresses setup advice',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetCardUsagePolicyStore.prefsKey: jsonEncode(<String, dynamic>{
            'famipay_card': <String, dynamic>{
              'enforce_one_shot': true,
              'changed_at': '2026-08-29T06:18:55.608Z',
              'memo': '受付 ABC123 / 8月29日 電話',
            },
          }),
        });
        final dateKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
        await tester.binding.setSurfaceSize(const Size(1200, 3600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 500000,
                  'ファミペイ': -100000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
        await _expandBoardGroups(tester);

        final checkbox = tester.widget<CheckboxListTile>(
          find.byKey(const Key('asset_card_one_shot_completed_famipay_card')),
        );
        expect(checkbox.value, isTrue);
        expect(find.text('受付 ABC123 / 8月29日 電話'), findsOneWidget);
        expect(find.textContaining('リボ/分割の設定解除を電話する'), findsNothing);
        expect(find.textContaining('設定を解除し'), findsNothing);

        await _unmount(tester);
      },
    );

    testWidgets('mirror update notice offers and applies remote prefs', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_management_display_mode_v1': 'minimum',
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugMirrorPrefsRows: <Map<String, dynamic>>[
              <String, dynamic>{
                'pref_key': 'display_mode',
                'value': const <String, dynamic>{'mode': 'standard'},
                'updated_at': DateTime.now()
                    .add(const Duration(hours: 1))
                    .toUtc()
                    .toIso8601String(),
              },
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('他端末で表示設定が更新されています'), findsOneWidget);
      // 表示モードのチップは「診断・設定」グループ (初期折りたたみ) の中にあるため、
      // 状態を読む前にグループを展開する (折りたたみ中は子がツリーに無い)。
      await _expandDiagnosticsSettingsGroup(tester);
      expect(
        tester
            .widget<ChoiceChip>(
              find.byKey(const Key('asset_display_mode_minimum')),
            )
            .selected,
        isTrue,
      );

      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('取り込む'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      // 取り込み前に「旧 → 新」差分プレビューで確認させる。
      expect(find.text('表示設定の取り込みプレビュー'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('表示モード: ミニマム → 標準'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('asset_mirror_diff_apply')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        tester
            .widget<ChoiceChip>(
              find.byKey(const Key('asset_display_mode_standard')),
            )
            .selected,
        isTrue,
      );

      await _unmount(tester);
    });

    testWidgets(
      'display-prefs restore does not re-propose a deleted section override',
      (tester) async {
        // ローカルは表示設定なし (= restore 経路: !hadStored && overrides.isEmpty)
        // だが、'chart' セクション上書きを過去に削除した削除トゥームストーンを持つ。
        // サーバには 'chart' の上書きがまだ残っている状態を注入する。
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_section_override_deleted_v1': jsonEncode(
            <String>['chart'],
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: AssetManagementPage(
              debugMirrorPrefsRows: <Map<String, dynamic>>[
                <String, dynamic>{
                  'pref_key': 'section_overrides',
                  'value': <String, dynamic>{'chart': 'hidden'},
                },
              ],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // 削除済みの上書きしか無いので、復元提案ダイアログは出ない
        // (修正前はトゥームストーンを参照せず復活提案していた)。
        expect(find.text('表示設定のバックアップ'), findsNothing);

        await _unmount(tester);
      },
    );

    testWidgets('sync status banner shows logged-out state', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpAssetPage(tester);
      await tester.pump(const Duration(milliseconds: 300));

      // 未ログイン (スモークは未認証) → 全体バナーが「この端末のみ」を明示。
      await _expandDiagnosticsSettingsGroup(tester);
      await tester.ensureVisible(
        find.byKey(const Key('asset_sync_status_chip')),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('asset_sync_status_chip')),
          matching: find.textContaining('この端末にのみ保存'),
        ),
        findsOneWidget,
      );

      await _unmount(tester);
    });

    testWidgets('unsynced badge appears for local-only watchlist', (
      tester,
    ) async {
      // ローカルにのみウォッチリストがある (未認証 = サーバ未同期) 状態。
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_watchlist_entries_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'assetType': 'gold',
            'group': 'invest',
            'memo': 'hedge',
            'addedAt': DateTime.utc(2026, 6, 14).toIso8601String(),
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpAssetPage(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // ウォッチリストが localOnly → 未同期バッジが出る。
      await _expandDiagnosticsSettingsGroup(tester);
      await tester.ensureVisible(
        find.byKey(const Key('asset_unsynced_badge_row')),
      );
      expect(
        find.byKey(const Key('asset_unsynced_badge_watchlist')),
        findsOneWidget,
      );
      expect(find.textContaining('ウォッチリスト 未同期'), findsOneWidget);

      await _unmount(tester);
    });

    testWidgets('Phase B flag on: same-key conflict adopts server (LWW)', (
      tester,
    ) async {
      // ローカルに gold(group=old / ミラーより古い更新時刻) があり、サーバに同じ
      // gold(group=new) がある衝突状態。union マージでは衝突キーの採否のみフラグで変わる。
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_watchlist_entries_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'assetType': 'gold',
            'group': 'old',
            'memo': '',
            'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
          },
        ]),
        AssetSyncTimestampStore.prefsKey: _olderLocalTimestamps(
          'watchlist_entries',
        ),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugMirrorReadsAuthoritative: true,
            debugWatchlistMirror: AssetWatchlistService.encodeMirrorValue(
              <AssetWatchlistEntry>[
                AssetWatchlistEntry(
                  assetType: 'gold',
                  group: 'new',
                  memo: '',
                  addedAt: DateTime.utc(2026, 6, 14),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // フラグ ON: 衝突キー gold はサーバ値 (group=new) が採用される。
      final synced = await const AssetWatchlistService().loadEntries();
      final gold = synced.firstWhere((e) => e.assetType == 'gold');
      expect(gold.group, 'new');

      await _unmount(tester);
    });

    testWidgets(
      'Phase B flag on: dirty watchlist key keeps local, clean key adopts '
      'server (#3415 per-key guard)',
      (tester) async {
        // gold はローカル編集済み(dirty) / silver は未編集。サーバは両方別値。
        // フラグ ON でも dirty な gold は巻き添え上書きされず、silver のみ採用。
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_watchlist_entries_v1': jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'assetType': 'gold',
              'group': 'local_gold',
              'memo': '',
              'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
            },
            <String, dynamic>{
              'assetType': 'silver',
              'group': 'local_silver',
              'memo': '',
              'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
            },
          ]),
          'asset_sync_dirty_keys_v1': jsonEncode(<String, dynamic>{
            'watchlist_entries': <String>['gold'],
          }),
          AssetSyncTimestampStore.prefsKey: _olderLocalTimestamps(
            'watchlist_entries',
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugMirrorReadsAuthoritative: true,
              debugWatchlistMirror: AssetWatchlistService.encodeMirrorValue(
                <AssetWatchlistEntry>[
                  AssetWatchlistEntry(
                    assetType: 'gold',
                    group: 'server_gold',
                    memo: '',
                    addedAt: DateTime.utc(2026, 6, 14),
                  ),
                  AssetWatchlistEntry(
                    assetType: 'silver',
                    group: 'server_silver',
                    memo: '',
                    addedAt: DateTime.utc(2026, 6, 14),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final synced = await const AssetWatchlistService().loadEntries();
        final gold = synced.firstWhere((e) => e.assetType == 'gold');
        final silver = synced.firstWhere((e) => e.assetType == 'silver');
        expect(gold.group, 'local_gold'); // dirty → 保護
        expect(silver.group, 'server_silver'); // clean → サーバ採用

        await _unmount(tester);
      },
    );

    testWidgets(
      'Phase B flag on: dirty revolving key keeps local, clean key adopts '
      'server (#3415 per-key guard)',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetRevolvingCreditConfigStore.prefsKey: jsonEncode(
            AssetRevolvingCreditConfigStore.encodeMirrorValue(
              <String, AssetLiabilityRevolvingCreditConfig>{
                'dirty_card': const AssetLiabilityRevolvingCreditConfig(
                  monthlyAmount: 1000,
                  creditLimit: 500000,
                ),
                'clean_card': const AssetLiabilityRevolvingCreditConfig(
                  monthlyAmount: 2000,
                  creditLimit: 500000,
                ),
              },
            ),
          ),
          'asset_sync_dirty_keys_v1': jsonEncode(<String, dynamic>{
            'revolving_credit_configs': <String>['dirty_card'],
          }),
          AssetSyncTimestampStore.prefsKey: _olderLocalTimestamps(
            'revolving_credit_configs',
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugMirrorReadsAuthoritative: true,
              debugRevolvingConfigsMirror:
                  AssetRevolvingCreditConfigStore.encodeMirrorValue(
                <String, AssetLiabilityRevolvingCreditConfig>{
                  'dirty_card': const AssetLiabilityRevolvingCreditConfig(
                    monthlyAmount: 9000,
                    creditLimit: 500000,
                  ),
                  'clean_card': const AssetLiabilityRevolvingCreditConfig(
                    monthlyAmount: 8000,
                    creditLimit: 500000,
                  ),
                },
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final local = await const AssetRevolvingCreditConfigStore().load();
        expect(local['dirty_card']!.monthlyAmount, 1000); // dirty → 保護
        expect(local['clean_card']!.monthlyAmount, 8000); // clean → サーバ採用

        await _unmount(tester);
      },
    );

    testWidgets(
      'Phase B flag on: dirty debt-override key keeps local, clean key adopts '
      'server (#3415 per-key guard)',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_sync_dirty_keys_v1': jsonEncode(<String, dynamic>{
            'debt_payment_day_overrides': <String>['dirty_debt'],
          }),
          AssetSyncTimestampStore.prefsKey: _olderLocalTimestamps(
            'debt_payment_day_overrides',
          ),
        });
        final repo = _FakeDebtOverrideRepository(<String, int>{
          'dirty_debt': 10,
          'clean_debt': 11,
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              assetLiabilityRepository: repo,
              debugMirrorReadsAuthoritative: true,
              debugDebtOverridesMirror: const <String, dynamic>{
                'dirty_debt': 20,
                'clean_debt': 21,
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(repo.savedDebtOverrides, isNotNull);
        expect(repo.savedDebtOverrides!['dirty_debt'], 10); // dirty → 保護
        expect(repo.savedDebtOverrides!['clean_debt'], 21); // clean → サーバ採用

        await _unmount(tester);
      },
    );

    testWidgets('Phase B legacy debt union saves locally without uploading', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final repo = _FakeDebtOverrideRepository({'shared': 10, 'local': 11});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            assetLiabilityRepository: repo,
            debugMirrorReadsAuthoritative: true,
            debugDebtOverridesMirror: const {'shared': 20, 'remote': 21},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        repo.savedDebtOverrides,
        {'shared': 10, 'local': 11, 'remote': 21},
      );
      // _mirrorDebtPaymentDayOverrides marks the timestamp even when logged out.
      expect(
        await const AssetSyncTimestampStore().loadTimestamp(
          'debt_payment_day_overrides',
        ),
        isNull,
      );
      await _unmount(tester);
    });

    testWidgets(
      'Phase B flag on: untimestamped legacy local keeps local and stays '
      'untimestamped',
      (tester) async {
        // 更新時刻の無い旧ローカル値は LWW 判定できないため保護する。ミラーにだけ
        // ある silver は追加されるが、旧値に時刻を付与して「比較済み」にはしない
        // (付与すると次回以降の書き戻しで旧値がサーバへ送られ得る)。
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_watchlist_entries_v1': jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'assetType': 'gold',
              'group': 'legacy_gold',
              'memo': '',
              'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
            },
          ]),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugMirrorReadsAuthoritative: true,
              debugWatchlistMirror: AssetWatchlistService.encodeMirrorValue(
                <AssetWatchlistEntry>[
                  AssetWatchlistEntry(
                    assetType: 'gold',
                    group: 'server_gold',
                    memo: '',
                    addedAt: DateTime.utc(2026, 6, 14),
                  ),
                  AssetWatchlistEntry(
                    assetType: 'silver',
                    group: 'server_silver',
                    memo: '',
                    addedAt: DateTime.utc(2026, 6, 14),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final synced = await const AssetWatchlistService().loadEntries();
        expect(
          synced.firstWhere((e) => e.assetType == 'gold').group,
          'legacy_gold',
        );
        expect(
          synced.firstWhere((e) => e.assetType == 'silver').group,
          'server_silver',
        );
        expect(
          await const AssetSyncTimestampStore().loadTimestamp(
            'watchlist_entries',
          ),
          isNull,
        );

        await _unmount(tester);
      },
    );

    testWidgets('Phase B flag off (rollback): same-key conflict keeps local', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_watchlist_entries_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'assetType': 'gold',
            'group': 'old',
            'memo': '',
            'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            // dart-define=false 相当 (ロールバック時の挙動)。
            debugMirrorReadsAuthoritative: false,
            debugWatchlistMirror: AssetWatchlistService.encodeMirrorValue(
              <AssetWatchlistEntry>[
                AssetWatchlistEntry(
                  assetType: 'gold',
                  group: 'new',
                  memo: '',
                  addedAt: DateTime.utc(2026, 6, 14),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // フラグ OFF: 衝突キー gold はローカル値 (group=old) を維持。
      final local = await const AssetWatchlistService().loadEntries();
      final gold = local.firstWhere((e) => e.assetType == 'gold');
      expect(gold.group, 'old');

      await _unmount(tester);
    });

    testWidgets('revolving union-merge: server card fills in, local card kept',
        (
      tester,
    ) async {
      // 端末B はローカルに別カードのリボ設定だけ持つ (auPAY は未設定)。
      SharedPreferences.setMockInitialValues(<String, Object>{
        AssetRevolvingCreditConfigStore.prefsKey: jsonEncode(
          AssetRevolvingCreditConfigStore.encodeMirrorValue(
            <String, AssetLiabilityRevolvingCreditConfig>{
              'other_card': const AssetLiabilityRevolvingCreditConfig(
                monthlyAmount: 3000,
                creditLimit: 100000,
              ),
            },
          ),
        ),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 端末A が auPAY のリボ設定をサーバへ保存済みの状態をミラー注入。
      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugRevolvingConfigsMirror:
                AssetRevolvingCreditConfigStore.encodeMirrorValue(
              <String, AssetLiabilityRevolvingCreditConfig>{
                'aupay_card': const AssetLiabilityRevolvingCreditConfig(
                  monthlyAmount: 10000,
                  creditLimit: 500000,
                ),
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // union マージ: サーバの auPAY が反映され、かつローカルの別カードも維持。
      final merged = await const AssetRevolvingCreditConfigStore().load();
      expect(merged.keys, containsAll(<String>['other_card', 'aupay_card']));
      expect(merged['aupay_card']!.monthlyAmount, 10000);
      expect(merged['aupay_card']!.creditLimit, 500000);
      expect(merged['other_card']!.monthlyAmount, 3000);

      await _unmount(tester);
    });

    testWidgets('watchlist union-merge: server entry fills in, local kept', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_watchlist_entries_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'assetType': 'local_only',
            'group': '',
            'memo': '',
            'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugWatchlistMirror: AssetWatchlistService.encodeMirrorValue(
              <AssetWatchlistEntry>[
                AssetWatchlistEntry(
                  assetType: 'server_only',
                  group: 'invest',
                  memo: '',
                  addedAt: DateTime.utc(2026, 6, 14),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      final merged = await const AssetWatchlistService().loadEntries();
      expect(
        merged.map((e) => e.assetType),
        containsAll(<String>['local_only', 'server_only']),
      );

      await _unmount(tester);
    });

    testWidgets('debt-override union-merge: server day fills in, local kept', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // ローカルは debt_a の支払日上書きを持ち、サーバは debt_b を持つ状態。
      final repo = _FakeDebtOverrideRepository(<String, int>{'debt_a': 27});

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            assetLiabilityRepository: repo,
            debugDebtOverridesMirror: const <String, dynamic>{'debt_b': 5},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // union マージ: ローカルの debt_a を維持しつつサーバの debt_b を取り込み、repo へ保存。
      expect(repo.savedDebtOverrides, isNotNull);
      expect(repo.savedDebtOverrides!['debt_a'], 27);
      expect(repo.savedDebtOverrides!['debt_b'], 5);

      await _unmount(tester);
    });

    testWidgets('revolving deletion tombstone removes local config', (
      tester,
    ) async {
      // ローカルに aupay_card / keep_card のリボ設定がある。
      SharedPreferences.setMockInitialValues(<String, Object>{
        AssetRevolvingCreditConfigStore.prefsKey: jsonEncode(
          AssetRevolvingCreditConfigStore.encodeMirrorValue(
            <String, AssetLiabilityRevolvingCreditConfig>{
              'aupay_card': const AssetLiabilityRevolvingCreditConfig(
                monthlyAmount: 10000,
                creditLimit: 500000,
              ),
              'keep_card': const AssetLiabilityRevolvingCreditConfig(
                monthlyAmount: 3000,
                creditLimit: 100000,
              ),
            },
          ),
        ),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 他端末で aupay_card を削除した状態を削除トゥームストーンで注入。
      await tester.pumpWidget(
        const MaterialApp(
          home: AssetManagementPage(
            debugRevolvingDeletedMirror: <String, dynamic>{
              'ids': <String>['aupay_card'],
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // 削除が伝播し aupay_card はローカルから消え、keep_card は残る。
      final local = await const AssetRevolvingCreditConfigStore().load();
      expect(local.keys, isNot(contains('aupay_card')));
      expect(local.keys, contains('keep_card'));

      await _unmount(tester);
    });

    testWidgets(
      'recurring fixed cost deletion tombstone removes local cost',
      (tester) async {
        // ローカルに電気代 / Netflix の定期固定費がある。
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetRecurringFixedCostStore.prefsKey: jsonEncode(
            AssetRecurringFixedCostStore.encodeMirrorValue(
              const <AssetRecurringFixedCost>[
                AssetRecurringFixedCost(
                  id: 'fc_denki',
                  name: '電気代',
                  amount: 8000,
                  paymentDay: 27,
                ),
                AssetRecurringFixedCost(
                  id: 'fc_netflix',
                  name: 'Netflix',
                  amount: 1980,
                  paymentDay: 5,
                ),
              ],
            ),
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 他端末で fc_denki を削除した状態を削除トゥームストーンで注入。
        await tester.pumpWidget(
          const MaterialApp(
            home: AssetManagementPage(
              debugRecurringFixedCostsDeletedMirror: <String, dynamic>{
                'ids': <String>['fc_denki'],
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // 削除が伝播し fc_denki はローカルから消え、fc_netflix は残る。
        final local = await const AssetRecurringFixedCostStore().load();
        expect(local.map((c) => c.id), isNot(contains('fc_denki')));
        expect(local.map((c) => c.id), contains('fc_netflix'));

        await _unmount(tester);
      },
    );

    testWidgets(
      'subscription delete confirms history retention and records tombstone',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetRecurringFixedCostStore.prefsKey: jsonEncode(
            AssetRecurringFixedCostStore.encodeMirrorValue(
              const <AssetRecurringFixedCost>[
                AssetRecurringFixedCost(
                  id: 'sub_xbox',
                  name: 'Xbox Game Pass',
                  amount: 1550,
                  paymentDay: 7,
                  category: AssetRecurringFixedCostCategory.subscription,
                ),
              ],
            ),
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 3000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await _pumpAssetPage(tester);
        final deleteButton = find.byTooltip('Xbox Game Pass を削除');
        expect(deleteButton, findsOneWidget);
        await tester.ensureVisible(deleteButton);
        await tester.tap(deleteButton);
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('サブスクを削除'), findsOneWidget);
        expect(find.textContaining('月額 ¥1,550'), findsOneWidget);
        expect(find.textContaining('過去の月次履歴・取引履歴は残ります'), findsOneWidget);
        await tester.tap(
          find.widgetWithText(TextButton, 'キャンセル'),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('サブスクを削除'), findsNothing);
        final afterCancel = await const AssetRecurringFixedCostStore().load();
        expect(
          afterCancel.map((cost) => cost.id),
          contains('sub_xbox'),
        );

        await tester.ensureVisible(deleteButton);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(deleteButton.hitTestable());
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('サブスクを削除'), findsOneWidget);
        final confirmDelete = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, '削除'),
        );
        confirmDelete.onPressed!();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('サブスクを削除'), findsNothing);
        for (var attempt = 0; attempt < 50; attempt++) {
          await tester.pump(const Duration(milliseconds: 100));
          final persisted = await const AssetRecurringFixedCostStore().load();
          if (persisted.every((cost) => cost.id != 'sub_xbox')) break;
        }

        final afterDelete = await const AssetRecurringFixedCostStore().load();
        final preferences = await SharedPreferences.getInstance();
        const tombstones = MirrorTombstoneStore(
          storageKey: 'recurring_fixed_costs_deleted_v1',
        );
        final activeTombstones = tombstones.activeIds(preferences);
        final pendingSync = await const AssetSyncDirtyKeysStore().loadDirty(
          'recurring_fixed_costs_deleted',
          prefs: preferences,
        );
        expect(
          afterDelete.map((cost) => cost.id),
          isNot(contains('sub_xbox')),
          reason: 'tombstones=$activeTombstones pending=$pendingSync',
        );
        expect(activeTombstones, contains('sub_xbox'));

        await _unmount(tester);
      },
    );

    testWidgets(
      'failed subscription re-add save restores pending and tombstone state',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetRecurringFixedCostStore.prefsKey: jsonEncode(
            AssetRecurringFixedCostStore.encodeMirrorValue(
              const <AssetRecurringFixedCost>[
                AssetRecurringFixedCost(
                  id: 'sub_xbox',
                  name: 'Xbox Game Pass',
                  amount: 1550,
                  paymentDay: 7,
                  category: AssetRecurringFixedCostCategory.subscription,
                ),
              ],
            ),
          ),
        });
        AssetSyncDirtyKeysStore.resetWriteLockForTest();
        AssetRecurringTombstoneSyncService.resetSharedForTest();
        await tester.binding.setSurfaceSize(const Size(1200, 3000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: AssetManagementPage(
              debugRecurringFixedCostStore: _ThrowingRecurringFixedCostStore(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        final preferences = await SharedPreferences.getInstance();
        const tombstones = MirrorTombstoneStore(
          storageKey: 'recurring_fixed_costs_deleted_v1',
        );
        await tombstones.addId(preferences, 'sub_xbox');
        await const AssetSyncDirtyKeysStore().updateDirty(
          'recurring_fixed_costs_deleted',
          addKeys: <String>['add:sub_xbox'],
          prefs: preferences,
        );

        final reviewMenu = find.byKey(
          const Key('subscription_review_sub_xbox'),
        );
        await tester.ensureVisible(reviewMenu);
        await tester.tap(reviewMenu);
        await tester.pump(const Duration(milliseconds: 500));
        final keepLabel = find.text('残す').last;
        expect(keepLabel, findsOneWidget);
        Navigator.of(tester.element(keepLabel)).pop(
          AssetSubscriptionReviewDecision.keep,
        );
        await tester.pump(const Duration(milliseconds: 500));

        final persisted = await const AssetRecurringFixedCostStore().load(
          prefs: preferences,
        );
        expect(
          persisted.single.subscriptionReviewDecision,
          AssetSubscriptionReviewDecision.unreviewed,
        );
        expect(tombstones.activeIds(preferences), contains('sub_xbox'));
        expect(
          await const AssetSyncDirtyKeysStore().loadDirty(
            'recurring_fixed_costs_deleted',
            prefs: preferences,
          ),
          contains('add:sub_xbox'),
        );
        expect(find.textContaining('元の状態を保持'), findsOneWidget);

        await _unmount(tester);
      },
    );

    testWidgets(
      'tombstoned recurring fixed cost is not resurfaced when the server '
      'mirror still contains it',
      (tester) async {
        // ローカルに電気代 / Netflix。サーバ集約ミラーは依然 fc_denki を含む状態でも、
        // 削除トゥームストーンを先に取込む (pull→restore 直列化) ので、union マージが
        // fc_denki を復活させない。
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetRecurringFixedCostStore.prefsKey: jsonEncode(
            AssetRecurringFixedCostStore.encodeMirrorValue(
              const <AssetRecurringFixedCost>[
                AssetRecurringFixedCost(
                  id: 'fc_denki',
                  name: '電気代',
                  amount: 8000,
                  paymentDay: 27,
                ),
                AssetRecurringFixedCost(
                  id: 'fc_netflix',
                  name: 'Netflix',
                  amount: 1980,
                  paymentDay: 5,
                ),
              ],
            ),
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              // サーバミラーはまだ fc_denki を持つ (復活ベクタ)。
              debugRecurringFixedCostsMirror:
                  AssetRecurringFixedCostStore.encodeMirrorValue(
                const <AssetRecurringFixedCost>[
                  AssetRecurringFixedCost(
                    id: 'fc_denki',
                    name: '電気代',
                    amount: 8000,
                    paymentDay: 27,
                  ),
                  AssetRecurringFixedCost(
                    id: 'fc_netflix',
                    name: 'Netflix',
                    amount: 1980,
                    paymentDay: 5,
                  ),
                ],
              ),
              // 同時に fc_denki の削除トゥームストーンが届く。
              debugRecurringFixedCostsDeletedMirror: const <String, dynamic>{
                'ids': <String>['fc_denki'],
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final local = await const AssetRecurringFixedCostStore().load();
        expect(local.map((c) => c.id), isNot(contains('fc_denki')));
        expect(local.map((c) => c.id), contains('fc_netflix'));

        await _unmount(tester);
      },
    );

    testWidgets(
      'pending tombstone removal preserves a deliberately re-added subscription',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetRecurringFixedCostStore.prefsKey: jsonEncode(
            AssetRecurringFixedCostStore.encodeMirrorValue(
              const <AssetRecurringFixedCost>[
                AssetRecurringFixedCost(
                  id: 'sub_xbox',
                  name: 'Xbox Game Pass',
                  amount: 1550,
                  paymentDay: 7,
                  category: AssetRecurringFixedCostCategory.subscription,
                ),
              ],
            ),
          ),
          'recurring_fixed_costs_deleted_v1': jsonEncode(
            const <Map<String, String>>[
              <String, String>{
                'id': 'sub_xbox',
                'at': '2026-08-27T00:00:00.000Z',
              },
            ],
          ),
          AssetSyncDirtyKeysStore.prefsKey: jsonEncode(
            const <String, List<String>>{
              'recurring_fixed_costs_deleted': <String>['remove:sub_xbox'],
            },
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: AssetManagementPage(
              debugRecurringFixedCostsDeletedMirror: <String, dynamic>{
                'ids': <String>[],
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final local = await const AssetRecurringFixedCostStore().load();
        expect(local.map((cost) => cost.id), contains('sub_xbox'));
        final preferences = await SharedPreferences.getInstance();
        const tombstones = MirrorTombstoneStore(
          storageKey: 'recurring_fixed_costs_deleted_v1',
        );
        expect(tombstones.activeIds(preferences), isNot(contains('sub_xbox')));

        await _unmount(tester);
      },
    );

    testWidgets(
      'legacy local tombstone is journaled before remote-authoritative boot',
      (tester) async {
        AssetSyncDirtyKeysStore.resetWriteLockForTest();
        AssetRecurringTombstoneSyncService.resetSharedForTest();
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetRecurringFixedCostStore.prefsKey: jsonEncode(
            AssetRecurringFixedCostStore.encodeMirrorValue(
              const <AssetRecurringFixedCost>[
                AssetRecurringFixedCost(
                  id: 'sub_legacy_deleted',
                  name: 'Legacy deleted subscription',
                  amount: 980,
                  paymentDay: 8,
                  category: AssetRecurringFixedCostCategory.subscription,
                ),
              ],
            ),
          ),
          'recurring_fixed_costs_deleted_v1': jsonEncode(
            const <String>['sub_legacy_deleted'],
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: AssetManagementPage(
              debugRecurringFixedCostsDeletedMirror: <String, dynamic>{
                'ids': <String>[],
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        for (var attempt = 0; attempt < 30; attempt++) {
          final preferences = await SharedPreferences.getInstance();
          if (preferences.getBool(
                'recurring_fixed_cost_tombstone_pending_v2_migrated',
              ) ==
              true) {
            break;
          }
          await tester.pump(const Duration(milliseconds: 100));
        }

        final preferences = await SharedPreferences.getInstance();
        const tombstones = MirrorTombstoneStore(
          storageKey: 'recurring_fixed_costs_deleted_v1',
        );
        final activeTombstones = tombstones.activeIds(preferences);
        final pendingSync = await const AssetSyncDirtyKeysStore().loadDirty(
          'recurring_fixed_costs_deleted',
          prefs: preferences,
        );
        final local = await const AssetRecurringFixedCostStore().load();
        expect(
          local.map((cost) => cost.id),
          isNot(contains('sub_legacy_deleted')),
          reason: 'tombstones=$activeTombstones pending=$pendingSync',
        );
        expect(
          pendingSync,
          contains('add:sub_legacy_deleted'),
        );
        expect(
          preferences.getBool(
            'recurring_fixed_cost_tombstone_pending_v2_migrated',
          ),
          isTrue,
        );

        await _unmount(tester);
      },
    );

    testWidgets(
      'recurring fixed cost merges additively from the server mirror',
      (tester) async {
        // ローカルは fc_denki のみ。サーバは fc_denki + fc_gym を持つので、
        // additive union で fc_gym が反映され fc_denki も維持される (フラグ OFF)。
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetRecurringFixedCostStore.prefsKey: jsonEncode(
            AssetRecurringFixedCostStore.encodeMirrorValue(
              const <AssetRecurringFixedCost>[
                AssetRecurringFixedCost(
                  id: 'fc_denki',
                  name: '電気代',
                  amount: 8000,
                  paymentDay: 27,
                ),
              ],
            ),
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugRecurringFixedCostsMirror:
                  AssetRecurringFixedCostStore.encodeMirrorValue(
                const <AssetRecurringFixedCost>[
                  AssetRecurringFixedCost(
                    id: 'fc_denki',
                    name: '電気代',
                    amount: 8000,
                    paymentDay: 27,
                  ),
                  AssetRecurringFixedCost(
                    id: 'fc_gym',
                    name: 'ジム',
                    amount: 7000,
                    paymentDay: 1,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final local = await const AssetRecurringFixedCostStore().load();
        expect(
          local.map((c) => c.id),
          containsAll(<String>['fc_denki', 'fc_gym']),
        );

        await _unmount(tester);
      },
    );

    testWidgets(
      'subscription audit syncs check state from the server mirror',
      (tester) async {
        // ローカルは空。新端末がサーバミラーから確認状況を取り込む。
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugSubscriptionAuditMirror:
                  AssetSubscriptionAuditStore.encodeMirrorValue(
                <String, DateTime>{'apple_id': DateTime.utc(2026, 6, 1)},
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final state = await const AssetSubscriptionAuditStore().load();
        expect(state['apple_id'], DateTime.utc(2026, 6, 1));

        await _unmount(tester);
      },
    );

    testWidgets(
      'subscription audit MAX-merges and never clobbers a newer check',
      (tester) async {
        // apple_id: local 古 + mirror 新 → 新。au_kantan: local 新 + mirror 古 → 新。
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetSubscriptionAuditStore.prefsKey: jsonEncode(
            AssetSubscriptionAuditStore.encodeMirrorValue(
              <String, DateTime>{
                'apple_id': DateTime.utc(2026, 6, 1),
                'au_kantan': DateTime.utc(2026, 6, 10),
              },
            ),
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugSubscriptionAuditMirror:
                  AssetSubscriptionAuditStore.encodeMirrorValue(
                <String, DateTime>{
                  'apple_id': DateTime.utc(2026, 6, 10),
                  'au_kantan': DateTime.utc(2026, 6, 1),
                },
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final state = await const AssetSubscriptionAuditStore().load();
        // どちらの方向でも新しい確認が残る (MAX マージ)。
        expect(state['apple_id'], DateTime.utc(2026, 6, 10));
        expect(state['au_kantan'], DateTime.utc(2026, 6, 10));

        await _unmount(tester);
      },
    );

    testWidgets(
      'recurring fixed cost card survives hiding the salary-breakdown section',
      (tester) async {
        // 給与内訳セクションを hidden にしても、固定費カードは専用セクションとして
        // 残る (salaryBreakdown 相乗りの解消 = 候補#5)。
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.standard.storageId,
          'asset_management_section_overrides_v1': jsonEncode(<String, String>{
            AssetManagementSectionId.salaryBreakdown.storageId:
                AssetManagementSectionVisibilityOverride.hidden.storageId,
          }),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(home: AssetManagementPage()),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(RecurringFixedCostCard), findsOneWidget);

        await _unmount(tester);
      },
    );

    testWidgets(
      'proposal cards survive hiding the salary-breakdown section',
      (tester) async {
        // 給与内訳セクションを hidden にしても、定期取引/定期収入の自動検出
        // (提案カード) は専用 proposals セクションとして残る (相乗り解消 = 候補#2)。
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.standard.storageId,
          'asset_management_section_overrides_v1': jsonEncode(<String, String>{
            AssetManagementSectionId.salaryBreakdown.storageId:
                AssetManagementSectionVisibilityOverride.hidden.storageId,
          }),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(home: AssetManagementPage()),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // 検出データが無くてもカード widget 自体は構築される (内部で shrink)。
        expect(
          find.byType(AssetRecurringTransactionSuggestionCard),
          findsWidgets,
        );

        await _unmount(tester);
      },
    );

    testWidgets('watchlist deletion tombstone removes local entry', (
      tester,
    ) async {
      // ローカルに gold / btc のウォッチリスト項目がある。
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_watchlist_entries_v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'assetType': 'gold',
            'group': '',
            'memo': '',
            'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
          },
          <String, dynamic>{
            'assetType': 'btc',
            'group': '',
            'memo': '',
            'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
          },
        ]),
      });
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 他端末で gold を削除した状態を削除トゥームストーンで注入。
      await tester.pumpWidget(
        const MaterialApp(
          home: AssetManagementPage(
            debugWatchlistDeletedMirror: <String, dynamic>{
              'ids': <String>['gold'],
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // 削除が伝播し gold はローカルから消え、btc は残る。
      final local = await const AssetWatchlistService().loadEntries();
      expect(local.map((e) => e.assetType), isNot(contains('gold')));
      expect(local.map((e) => e.assetType), contains('btc'));

      await _unmount(tester);
    });

    testWidgets(
      'tombstoned entry is not resurfaced when the server mirror still '
      'contains it (review #1)',
      (tester) async {
        // ローカルに gold / btc。サーバ集約ミラーは依然 gold を含む状態でも、
        // 削除トゥームストーンを先に取込む (pull→restore 直列化) ので、union
        // マージが gold を復活させないことを保証する。
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_watchlist_entries_v1': jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'assetType': 'gold',
              'group': '',
              'memo': '',
              'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
            },
            <String, dynamic>{
              'assetType': 'btc',
              'group': '',
              'memo': '',
              'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
            },
          ]),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              // サーバミラーはまだ gold を持つ (復活ベクタ)。
              debugWatchlistMirror: AssetWatchlistService.encodeMirrorValue(
                <AssetWatchlistEntry>[
                  AssetWatchlistEntry(
                    assetType: 'gold',
                    group: '',
                    memo: '',
                    addedAt: DateTime.utc(2026, 1, 1),
                  ),
                  AssetWatchlistEntry(
                    assetType: 'btc',
                    group: '',
                    memo: '',
                    addedAt: DateTime.utc(2026, 1, 1),
                  ),
                ],
              ),
              // 同時に gold の削除トゥームストーンが届く。
              debugWatchlistDeletedMirror: const <String, dynamic>{
                'ids': <String>['gold'],
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final local = await const AssetWatchlistService().loadEntries();
        expect(local.map((e) => e.assetType), isNot(contains('gold')));
        expect(local.map((e) => e.assetType), contains('btc'));

        await _unmount(tester);
      },
    );

    testWidgets(
      'additive merge realigns the local LWW timestamp even with flag off '
      '(review #2)',
      (tester) async {
        // ローカルは 'shared' のみ。サーバは 'shared' + 'extra' を持つので、
        // additive 追加のみ (localHasExtra=false → バックフィル無し) になる。
        // この経路は旧実装だと adoptConflicts=false で markChanged されず、
        // ローカル更新時刻が null のまま据え置かれていた。
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_watchlist_entries_v1': jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'assetType': 'shared',
              'group': '',
              'memo': '',
              'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
            },
          ]),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugMirrorReadsAuthoritative: false,
              debugWatchlistMirror: AssetWatchlistService.encodeMirrorValue(
                <AssetWatchlistEntry>[
                  AssetWatchlistEntry(
                    assetType: 'shared',
                    group: '',
                    memo: '',
                    addedAt: DateTime.utc(2026, 1, 1),
                  ),
                  AssetWatchlistEntry(
                    assetType: 'extra',
                    group: 'invest',
                    memo: '',
                    addedAt: DateTime.utc(2026, 6, 14),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // additive マージでもローカル更新時刻が整合される。
        final ts = await const AssetSyncTimestampStore().loadTimestamp(
          'watchlist_entries',
        );
        expect(ts, isNotNull);

        await _unmount(tester);
      },
    );

    testWidgets(
      'restore tolerates a failing local save without crashing (review medium)',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // ローカルは 'gold' のみ。サーバは 'gold' + 'extra' なので additive
        // マージ → replaceAll 保存が走るが、その保存を必ず失敗させる。
        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              watchlistService: _ThrowingWatchlistService(
                <AssetWatchlistEntry>[
                  AssetWatchlistEntry(
                    assetType: 'gold',
                    group: '',
                    memo: '',
                    addedAt: DateTime.utc(2026, 1, 1),
                  ),
                ],
              ),
              debugWatchlistMirror: AssetWatchlistService.encodeMirrorValue(
                <AssetWatchlistEntry>[
                  AssetWatchlistEntry(
                    assetType: 'gold',
                    group: '',
                    memo: '',
                    addedAt: DateTime.utc(2026, 1, 1),
                  ),
                  AssetWatchlistEntry(
                    assetType: 'extra',
                    group: 'invest',
                    memo: '',
                    addedAt: DateTime.utc(2026, 6, 14),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // 保存 future の失敗は catchError でログのみ → 未捕捉例外でクラッシュしない。
        expect(tester.takeException(), isNull);

        await _unmount(tester);
      },
    );

    testWidgets(
      'three-month overview includes current recurring subscription costs',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.standard.storageId,
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: AssetManagementPage(
              debugInitialRecurringFixedCosts: <AssetRecurringFixedCost>[
                AssetRecurringFixedCost(
                  id: 'subscription_total_regression',
                  name: 'AI・クラウドサブスク',
                  amount: 104648,
                  paymentDay: 15,
                  category: AssetRecurringFixedCostCategory.subscription,
                ),
              ],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('3ヶ月俯瞰（先月・今月・来月）'), findsOneWidget);
        expect(find.text('固定費: ¥104,648'), findsNWidgets(3));
        expect(
          find.textContaining('来月の実績・将来残高予測ではありません。'),
          findsOneWidget,
        );

        await _unmount(tester);
      },
    );

    testWidgets(
      'missing asset data does not claim debt release or payoff',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.minimum.storageId,
        });
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(home: AssetManagementPage()),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('判定不可'), findsOneWidget);
        expect(
          find.text('資産・負債が未登録のため、完済状態を判定できません。まず残高を登録してください。'),
          findsOneWidget,
        );
        expect(find.text('釈放'), findsNothing);
        expect(
          find.text('借金は完済済みです。収監モードは解除されました。'),
          findsNothing,
        );

        expect(find.byKey(const Key('legacy-meal-rule-history')), findsNothing);
        expect(find.textContaining('獄中食'), findsNothing);
        await _unmount(tester);
      },
    );

    testWidgets(
      'registered asset-only zero does not prove full repayment',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'asset_management_display_mode_v1':
              AssetManagementDisplayMode.minimum.storageId,
        });
        final dateKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
        await tester.binding.setSurfaceSize(const Size(1200, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{'財布(現金)': 10000},
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('判定不可'), findsNothing);
        expect(find.text('釈放'), findsNothing);
        expect(find.text('登録残高0円'), findsOneWidget);
        expect(
          find.text('登録済み負債の合計は0円です。未登録の負債がないか確認してください。'),
          findsOneWidget,
        );
        expect(
          find.text('借金は完済済みです。収監モードは解除されました。'),
          findsNothing,
        );

        expect(find.byKey(const Key('legacy-meal-rule-history')), findsNothing);
        expect(find.textContaining('獄中食'), findsNothing);
        await _unmount(tester);
      },
    );

    testWidgets(
      'subscription audit lists アコムショッピング枠 (shoppingDebt) as a source',
      (tester) async {
        final now = DateTime.now();
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        await tester.binding.setSurfaceSize(const Size(1200, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 10000,
                  // 名前に「アコム」「ショッピング」を含むと shoppingDebt に分類される。
                  'アコムショッピング枠': -50000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // サブスク棚卸しカードが描画され、ショッピング枠が請求先候補として
        // 棚卸し対象に含まれる (クレジットカードに加え shoppingDebt も対象)。
        final auditCard = find.byType(SubscriptionAuditCard);
        expect(auditCard, findsOneWidget);
        final card = tester.widget<SubscriptionAuditCard>(auditCard);
        final sourceNames = card.sources.map((s) => s.name).toList();
        expect(sourceNames, contains('アコムショッピング枠'));

        await _unmount(tester);
      },
    );

    testWidgets(
      'Issue #5187: card reconciliation table renders without RenderBox layout exception',
      (tester) async {
        final now = DateTime.now();
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        await tester.binding.setSurfaceSize(const Size(1200, 4000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 50000,
                  '三井住友カード': -120000,
                  'PayPayカード': -45000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // カード請求内訳レビュー / 管理ボードおよび資産負債全容把握カードが正常に描画される
        expect(
          find.byKey(const Key('asset_liability_workbook_board')),
          findsOneWidget,
        );
        // クイックジャンプのチップにも同名ラベルがあるため、見出しは
        // 文字サイズで特定する (ボード見出し=18 / 資産・負債見出し=19)。
        expect(
          find.byWidgetPredicate(
            (w) => w is Text && w.data == '資産・負債ボード' && w.style?.fontSize == 18,
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (w) => w is Text && w.data == '資産・負債' && w.style?.fontSize == 19,
          ),
          findsOneWidget,
        );

        await _unmount(tester);
      },
    );

    testWidgets(
      'Issue #3623: missing card statement shows critical action item and direct import jump',
      (tester) async {
        final now = DateTime(2026, 9, 2);
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 3200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final defaultBills =
            const AssetLiabilityPlanningService().buildWorkbook(
          latestSnapshot: const <String, double>{},
          baseDate: now,
          includeDefaultFixedPayments: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugNow: now,
              assetLiabilityRepository: _FakeDebtOverrideRepository(
                const <String, int>{'paypay_card': 2},
                monthlyState: AssetLiabilityMonthlyState(
                  paidAccountNames: <String>{
                    for (final row in defaultBills.cashflowRows)
                      row.accountName,
                  },
                  paymentOverrides: const <String, double>{
                    'paypay_card': 20000,
                    AssetLiabilityPlanningService.kddiProviderAccountId: 5764,
                  },
                  paymentSourceAccountIds: const <String, String>{
                    'paypay_card': 'wallet_cash',
                  },
                  cardBillingAccountIds: const <String, String>{
                    AssetLiabilityPlanningService.kddiProviderAccountId:
                        'paypay_card',
                  },
                ),
              ),
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 500000,
                  'PayPayカード': -20000,
                  'KDDI': -5764,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        await _expandBoardGroups(tester);

        expect(
          find.text('要確認：PayPayカードのカード明細の取り込みが必要です'),
          findsOneWidget,
        );
        final importActionBtn = find.byKey(
          const Key('asset_action_import_statement_paypay_card'),
        );
        expect(importActionBtn, findsOneWidget);
        expect(find.textContaining('を選択しました'), findsNothing);

        await tester.ensureVisible(importActionBtn);
        await tester.tap(importActionBtn);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.textContaining(
            'PayPayカードを選択しました。カード明細を貼り付けて「明細を取り込む」を押してください。',
          ),
          findsOneWidget,
        );

        await _unmount(tester);
      },
    );
    testWidgets(
      'subscription excess alert card renders active list and jumps on tap',
      (tester) async {
        final now = DateTime.now();
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 3200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{'財布(現金)': 50000},
              },
              debugInitialRecurringFixedCosts: const <AssetRecurringFixedCost>[
                AssetRecurringFixedCost(
                  id: 'sub_1',
                  name: 'Claude',
                  amount: 3000,
                  paymentDay: 10,
                  category: AssetRecurringFixedCostCategory.subscription,
                ),
                AssetRecurringFixedCost(
                  id: 'sub_2',
                  name: 'Notion',
                  amount: 2000,
                  paymentDay: 12,
                  category: AssetRecurringFixedCostCategory.subscription,
                ),
                AssetRecurringFixedCost(
                  id: 'sub_3',
                  name: 'Netflix',
                  amount: 1500,
                  paymentDay: 15,
                  category: AssetRecurringFixedCostCategory.subscription,
                ),
                AssetRecurringFixedCost(
                  id: 'sub_4',
                  name: 'iCloud+',
                  amount: 1300,
                  paymentDay: 18,
                  category: AssetRecurringFixedCostCategory.subscription,
                ),
                AssetRecurringFixedCost(
                  id: 'sub_5',
                  name: 'Google AI Pro',
                  amount: 8000,
                  paymentDay: 20,
                  category: AssetRecurringFixedCostCategory.subscription,
                ),
              ],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        await _expandBoardGroups(tester);

        final card = find.byKey(
          const Key('asset_subscription_excess_alert_card'),
        );
        expect(card, findsOneWidget);
        expect(find.textContaining('サブスクリプション過多アラート（5件）'), findsOneWidget);
        expect(find.textContaining('Google AI Pro'), findsWidgets);

        final reviewButton = find.byKey(
          const Key('asset_subscription_excess_review_button'),
        );
        expect(reviewButton, findsOneWidget);
        await tester.ensureVisible(reviewButton);
        await tester.tap(reviewButton);
        await tester.pump(const Duration(milliseconds: 400));

        expect(tester.takeException(), isNull);
        await _unmount(tester);
      },
    );

    testWidgets(
      'Issue #3308: payment flag inconsistency section fixes R3 row via actual payment dialog',
      (tester) async {
        final now = DateTime(2026, 9, 2);
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 3600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugNow: now,
              assetLiabilityRepository: _FakeDebtOverrideRepository(
                const <String, int>{'mobit': 1},
                monthlyState: const AssetLiabilityMonthlyState(
                  paidAccountNames: <String>{'mobit'},
                  paymentOverrides: <String, double>{'mobit': 15000},
                  paymentSourceAccountIds: <String, String>{
                    'mobit': 'wallet_cash',
                  },
                ),
              ),
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 500000,
                  'モビット': -300000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final section = find.byKey(
          const Key('asset_payment_inconsistency_section'),
        );
        expect(section, findsOneWidget);
        expect(find.text('支払記録の不整合（1件）'), findsOneWidget);
        expect(
          find.byKey(const Key('asset_inconsistency_row_mobit')),
          findsOneWidget,
        );

        final editBtn = find.byKey(
          const Key('asset_inconsistency_edit_actual_mobit'),
        );
        await tester.ensureVisible(editBtn);
        await tester.pump();
        await tester.tap(editBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_inconsistency_fix_dialog')),
          findsOneWidget,
        );
        final useScheduledBtn = find.byKey(
          const Key('asset_inconsistency_use_scheduled_button'),
        );
        expect(useScheduledBtn, findsOneWidget);
        await tester.tap(useScheduledBtn);
        await tester.pump();

        final saveBtn = find.byKey(
          const Key('asset_inconsistency_save_button'),
        );
        await tester.tap(saveBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_inconsistency_fix_dialog')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('asset_payment_inconsistency_section')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        await _unmount(tester);
      },
    );

    testWidgets(
      'Issue #3309: highlights high interest debts, shows header interest total, and toggles sort mode',
      (tester) async {
        final now = DateTime(2026, 9, 2);
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        const jibunId =
            AssetLiabilityPlanningService.jibunBankCardLoanAccountId;
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 4800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugNow: now,
              assetLiabilityRepository: _FakeDebtOverrideRepository(
                const <String, int>{
                  'mobit': 20,
                  'yokohama_bank': 5,
                  jibunId: 3,
                },
                monthlyState: const AssetLiabilityMonthlyState(
                  annualRateOverrides: <String, double>{
                    'mobit': 0.18,
                    'yokohama_bank': 0.145,
                    jibunId: 0.05,
                  },
                  paymentOverrides: <String, double>{
                    'mobit': 15000,
                    'yokohama_bank': 10000,
                    jibunId: 5000,
                  },
                  paymentSourceAccountIds: <String, String>{
                    'mobit': 'wallet_cash',
                    'yokohama_bank': 'wallet_cash',
                    jibunId: 'wallet_cash',
                  },
                ),
              ),
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 500000,
                  'モビット': -300000,
                  '横浜銀行': -200000,
                  'じぶん銀行カードローン': -100000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('負債マスタ（高金利優先）'), findsOneWidget);
        final interestChip = find.byKey(
          const Key('asset_debt_monthly_interest_header_chip'),
        );
        expect(interestChip, findsOneWidget);
        expect(
          find.descendant(
            of: interestChip,
            matching: find.textContaining('今月の金利負担（概算）:'),
          ),
          findsOneWidget,
        );

        final mobitBadge = find.byKey(
          const Key('asset_debt_high_rate_badge_mobit'),
        );
        final yokohamaBadge = find.byKey(
          const Key('asset_debt_high_rate_badge_yokohama_bank'),
        );
        expect(mobitBadge, findsOneWidget);
        expect(yokohamaBadge, findsOneWidget);
        expect(
          find.descendant(of: mobitBadge, matching: find.text('高金利 18.0%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: yokohamaBadge, matching: find.text('要注意 14.5%')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_debt_high_rate_badge_$jibunId')),
          findsNothing,
        );

        expect(
          find.byKey(const Key('asset_payment_risk_rate_badge_20')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_payment_risk_rate_badge_5')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_payment_risk_rate_badge_3')),
          findsNothing,
        );

        final mobitTitle =
            find.byKey(const Key('asset_debt_master_title_mobit'));
        final yokohamaTitle = find.byKey(
          const Key('asset_debt_master_title_yokohama_bank'),
        );
        final jibunTitle = find.byKey(
          const Key('asset_debt_master_title_$jibunId'),
        );
        expect(
          tester.getTopLeft(mobitTitle).dy,
          lessThan(tester.getTopLeft(yokohamaTitle).dy),
        );
        expect(
          tester.getTopLeft(yokohamaTitle).dy,
          lessThan(tester.getTopLeft(jibunTitle).dy),
        );

        final paymentDayChip = find.byKey(
          const Key('asset_debt_sort_payment_day'),
        );
        await tester.ensureVisible(paymentDayChip);
        await tester.pump();
        await tester.tap(paymentDayChip);
        await tester.pump();

        expect(find.text('負債マスタ（支払日順）'), findsOneWidget);
        expect(
          tester.getTopLeft(jibunTitle).dy,
          lessThan(tester.getTopLeft(yokohamaTitle).dy),
        );
        expect(
          tester.getTopLeft(yokohamaTitle).dy,
          lessThan(tester.getTopLeft(mobitTitle).dy),
        );

        final highInterestChip = find.byKey(
          const Key('asset_debt_sort_high_interest'),
        );
        await tester.ensureVisible(highInterestChip);
        await tester.pump();
        await tester.tap(highInterestChip);
        await tester.pump();

        expect(find.text('負債マスタ（高金利優先）'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _unmount(tester);
      },
    );

    testWidgets(
      'Issue #3290: displays top 5 monthly interest card, total badge matching Dart calculation, and copy shortcut',
      (tester) async {
        String? copiedClipboard;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<dynamic, dynamic>?;
              copiedClipboard = args?['text'] as String?;
              return null;
            }
            if (call.method == 'Clipboard.getData') {
              if (copiedClipboard == null) return null;
              return <String, dynamic>{'text': copiedClipboard};
            }
            return null;
          },
        );
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });
        final now = DateTime(2026, 9, 2);
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        const jibunId =
            AssetLiabilityPlanningService.jibunBankCardLoanAccountId;
        const acomShopId = AssetLiabilityPlanningService.acomShoppingAccountId;
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 5600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugNow: now,
              assetLiabilityRepository: _FakeDebtOverrideRepository(
                const <String, int>{},
                monthlyState: const AssetLiabilityMonthlyState(
                  annualRateOverrides: <String, double>{
                    'mobit': 0.18,
                    acomShopId: 0.16,
                    'acom_card_loan': 0.15,
                    'yokohama_bank': 0.145,
                    'smbc_card_loan': 0.145,
                    jibunId: 0.05,
                  },
                ),
              ),
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 500000,
                  'モビット': -800000,
                  'アコムショッピング': -600000,
                  'アコムカードローン': -500000,
                  '横浜銀行': -400000,
                  '三井住友銀行CL': -300000,
                  'じぶん銀行カードローン': -100000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_top_monthly_interest_card')),
          findsOneWidget,
        );
        expect(find.text('今月の利息トップ5'), findsOneWidget);

        final totalBadge = find.byKey(
          const Key('asset_top_interest_total_badge'),
        );
        expect(totalBadge, findsOneWidget);
        expect(
          find.descendant(
            of: totalBadge,
            matching: find.textContaining('今月の利息合計（概算）:'),
          ),
          findsOneWidget,
        );

        final headerInterestText = tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(
                  const Key('asset_debt_monthly_interest_header_chip'),
                ),
                matching: find.byType(Text),
              ),
            )
            .data!;
        final totalBadgeText = tester
            .widget<Text>(
              find.descendant(of: totalBadge, matching: find.byType(Text)),
            )
            .data!;
        final expectedAmountSuffix = headerInterestText.split(': ').last;
        expect(totalBadgeText, endsWith(expectedAmountSuffix));

        expect(
          find.byKey(const Key('asset_top_interest_row_mobit')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_top_interest_row_$acomShopId')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_top_interest_row_acom_card_loan')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_top_interest_row_yokohama_bank')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_top_interest_row_smbc_card_loan')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_top_interest_row_$jibunId')),
          findsNothing,
        );

        final consultBtn = find.byKey(
          const Key('asset_top_interest_consult_mobit'),
        );
        await tester.ensureVisible(consultBtn);
        await tester.pump();
        await tester.tap(consultBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(copiedClipboard, contains('モビット'));
        expect(find.text('モビットへの相談文をコピーしました。'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _unmount(tester);
      },
    );

    testWidgets(
      'Issue #3330 & #3368: displays discrepancy highlight, syncs scheduled payment with reason, and supports undo',
      (tester) async {
        final now = DateTime(2026, 9, 2);
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 4200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugNow: now,
              assetLiabilityRepository: _FakeDebtOverrideRepository(
                const <String, int>{'yokohama_bank': 15},
                monthlyState: const AssetLiabilityMonthlyState(
                  paidAccountNames: <String>{'yokohama_bank'},
                  paymentOverrides: <String, double>{'yokohama_bank': 0},
                  actualPaymentAmounts: <String, double>{'yokohama_bank': 5146},
                  paymentSourceAccountIds: <String, String>{
                    'yokohama_bank': 'wallet_cash',
                  },
                ),
              ),
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 500000,
                  '横浜銀行': -171547,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_payment_discrepancy_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_discrepancy_row_yokohama_bank')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_debt_diff_badge_yokohama_bank')),
          findsOneWidget,
        );
        expect(find.text('差分あり'), findsWidgets);

        final fixBtn = find.byKey(
          const Key('asset_discrepancy_fix_yokohama_bank'),
        );
        await tester.ensureVisible(fixBtn);
        await tester.pump();
        await tester.tap(fixBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_discrepancy_fix_dialog')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('asset_discrepancy_reason_field')),
          '引落実額に確定',
        );
        await tester.tap(
          find.byKey(const Key('asset_discrepancy_sync_confirm_button')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_discrepancy_fix_dialog')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('asset_payment_discrepancy_card')),
          findsNothing,
        );

        final undoFinder = find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('元に戻す'),
        );
        expect(undoFinder, findsOneWidget);

        await tester.tap(undoFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_payment_discrepancy_card')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await _unmount(tester);
      },
    );

    testWidgets(
      'Issue #3406, #3358 & #3375: displays principal/interest efficiency, consultation copy template, and dynamic priority list amounts',
      (tester) async {
        String? copiedClipboard;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<dynamic, dynamic>?;
              copiedClipboard = args?['text'] as String?;
              return null;
            }
            if (call.method == 'Clipboard.getData') {
              if (copiedClipboard == null) return null;
              return <String, dynamic>{'text': copiedClipboard};
            }
            return null;
          },
        );
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        final now = DateTime(2026, 9, 2);
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 5600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugNow: now,
              assetLiabilityRepository: _FakeDebtOverrideRepository(
                const <String, int>{'mobit': 1, 'yokohama_bank': 15},
                monthlyState: const AssetLiabilityMonthlyState(
                  paymentOverrides: <String, double>{
                    'mobit': 25000,
                    'yokohama_bank': 15000,
                  },
                  annualRateOverrides: <String, double>{
                    'mobit': 0.18,
                    'yokohama_bank': 0.145,
                  },
                  paymentSourceAccountIds: <String, String>{
                    'mobit': 'wallet_cash',
                    'yokohama_bank': 'wallet_cash',
                  },
                ),
              ),
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 500000,
                  'モビット': -1500000,
                  '横浜銀行': -100000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        await _expandBoardGroups(tester);

        // #3406: 元金・利息内訳チップと元金充当率低警告
        final mobitPi = find.byKey(
          const Key('asset_debt_principal_interest_mobit'),
        );
        final yokohamaPi = find.byKey(
          const Key('asset_debt_principal_interest_yokohama_bank'),
        );
        expect(mobitPi, findsOneWidget);
        expect(yokohamaPi, findsOneWidget);
        expect(
          find.descendant(of: mobitPi, matching: find.textContaining('元金')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: mobitPi, matching: find.textContaining('利息')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_debt_low_principal_warning_mobit')),
          findsOneWidget,
        );
        expect(
          find.byKey(
            const Key('asset_debt_low_principal_warning_yokohama_bank'),
          ),
          findsNothing,
        );

        // #3375: 返済優先リストに利率・残高順＋予定額・月利息・上乗せ目安
        final mobitPriority = find.byKey(
          const Key('asset_repayment_priority_row_mobit'),
        );
        final yokohamaPriority = find.byKey(
          const Key('asset_repayment_priority_row_yokohama_bank'),
        );
        expect(mobitPriority, findsOneWidget);
        expect(yokohamaPriority, findsOneWidget);
        expect(
          tester.getTopLeft(mobitPriority).dy,
          lessThan(tester.getTopLeft(yokohamaPriority).dy),
        );
        expect(
          find.descendant(
            of: mobitPriority,
            matching: find.textContaining('推奨上乗せ目安 +¥5,000'),
          ),
          findsOneWidget,
        );

        // #3358: 支払相談優先先のワンクリックコピーテンプレ
        final copyConsultBtn = find.byKey(
          const Key('asset_payment_consultation_copy_mobit'),
        );
        await tester.ensureVisible(copyConsultBtn);
        await tester.pump();
        await tester.tap(copyConsultBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(copiedClipboard, contains('モビット'));
        expect(copiedClipboard, contains('支払予定日: 2026/09/01'));
        expect(copiedClipboard, contains('推定最低支払額:'));
        expect(copiedClipboard, contains('年利: 18.0%'));
        expect(find.text('モビットへの相談文をコピーしました。'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _unmount(tester);
      },
    );

    testWidgets(
      'Issue #4103 & #4086: displays red AppBar discipline badge, modal roadmap, confirmed schedule override, and task creation',
      (tester) async {
        final now = DateTime.now();
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        final monthKey =
            AssetLiabilityMonthlyStateStore.formatSalaryCycleMonthKey(now);
        final mirrorValue = AssetRevolvingCreditConfigStore.encodeMirrorValue(
          <String, AssetLiabilityRevolvingCreditConfig>{
            'famipay_card': const AssetLiabilityRevolvingCreditConfig(
              monthlyAmount: 5000,
              newUsageAmount: 30000,
            ),
          },
        );
        SharedPreferences.setMockInitialValues(<String, Object>{
          AssetLiabilityMonthlyStateStore.actualPaymentPrefsKey: jsonEncode(
            <String, Map<String, double>>{
              monthKey: <String, double>{'famipay_card': 5000},
            },
          ),
          AssetLiabilityMonthlyStateStore.paidPrefsKey: jsonEncode(
            <String, List<String>>{
              monthKey: <String>['famipay_card'],
            },
          ),
        });
        await tester.binding.setSurfaceSize(const Size(1200, 3200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugCalendarNow: DateTime(2026, 7, 10),
              debugRevolvingConfigsMirror: mirrorValue,
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 50000,
                  'ファミペイ': -100000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final headerBadge = find.byKey(
          const Key('asset_discipline_header_badge'),
        );
        expect(headerBadge, findsOneWidget);
        expect(
          find.descendant(of: headerBadge, matching: find.text('未照合 1件')),
          findsOneWidget,
        );

        await tester.tap(headerBadge);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('asset_discipline_violations_modal')),
          findsOneWidget,
        );
        expect(
          find.byKey(
            const Key('asset_discipline_modal_escape_plan_famipay_card'),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('解消目標: 12ヶ月以内に毎月'),
          findsOneWidget,
        );

        final applyPlanBtn = find.byKey(
          const Key('asset_discipline_apply_plan_famipay_card'),
        );
        expect(applyPlanBtn, findsOneWidget);
        await tester.tap(applyPlanBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('asset_discipline_apply_plan_confirm_dialog')),
          findsOneWidget,
        );
        expect(find.text('上乗せ目安額: +¥30,000'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('asset_discipline_confirm_apply_famipay_card')),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('ファミペイの支払予定額を'), findsOneWidget);

        final createTaskBtn = find.byKey(
          const Key('asset_discipline_create_task_famipay_card'),
        );
        await tester.tap(createTaskBtn);
        await tester.pumpAndSettle();
        expect(find.text('ファミペイの返済タスクを作成しました'), findsOneWidget);

        final closeModalBtn = find.descendant(
          of: find.byKey(const Key('asset_discipline_violations_modal')),
          matching: find.text('閉じる'),
        );
        await tester.tap(closeModalBtn);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('ファミペイ 解消計画: 12ヶ月以内に毎月'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await _unmount(tester);
      },
    );

    testWidgets(
      'Issue #3342 & #3442: displays overdue late-fee alerts and payment-day shortage fire-drill recalculation',
      (tester) async {
        String? copiedClipboard;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<dynamic, dynamic>?;
              copiedClipboard = args?['text'] as String?;
              return null;
            }
            if (call.method == 'Clipboard.getData') {
              if (copiedClipboard == null) return null;
              return <String, dynamic>{'text': copiedClipboard};
            }
            return null;
          },
        );
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        final now = DateTime(2026, 9, 15);
        final dateKey = DateFormat('yyyy-MM-dd').format(now);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.binding.setSurfaceSize(const Size(1200, 5600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: AssetManagementPage(
              debugNow: now,
              assetLiabilityRepository: _FakeDebtOverrideRepository(
                const <String, int>{'mobit': 5},
                monthlyState: const AssetLiabilityMonthlyState(
                  paymentOverrides: <String, double>{'mobit': 5000},
                  annualRateOverrides: <String, double>{'mobit': 0.18},
                  paymentSourceAccountIds: <String, String>{
                    'mobit': 'wallet_cash',
                  },
                ),
              ),
              debugInitialAssetData: <String, Map<String, double>>{
                dateKey: const <String, double>{
                  '財布(現金)': 200000,
                  'モビット': -500000,
                },
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // #3442: 遅延損害金・延滞金バナー、支払日リスクチップ、負債個別チップ表示
        final lateFeeBanner = find.byKey(
          const Key('asset_overdue_late_fee_alert_banner'),
        );
        expect(lateFeeBanner, findsOneWidget);
        expect(
          find.descendant(
            of: lateFeeBanner,
            matching: find.textContaining('元の負債残高に加算されます'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_payment_risk_late_fee_5')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('asset_debt_late_fee_mobit')),
          findsOneWidget,
        );

        // #3342: 不足額バナーと 3 即応アクション
        final shortageBanner = find.byKey(
          const Key('asset_payment_risk_shortage_banner_5'),
        );
        expect(shortageBanner, findsOneWidget);
        expect(
          find.descendant(
            of: shortageBanner,
            matching: find.textContaining('不足: ¥15,000'),
          ),
          findsOneWidget,
        );
        final increaseBtn = find.byKey(
          const Key('asset_payment_risk_increase_btn_5'),
        );
        final sourceBtn = find.byKey(
          const Key('asset_payment_risk_source_btn_5'),
        );
        final contactBtn = find.byKey(
          const Key('asset_payment_risk_contact_btn_5'),
        );
        expect(increaseBtn, findsOneWidget);
        expect(sourceBtn, findsOneWidget);
        expect(contactBtn, findsOneWidget);

        await tester.ensureVisible(contactBtn);
        await tester.pump();
        await tester.tap(contactBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(copiedClipboard, contains('モビット'));
        expect(copiedClipboard, contains('支払予定日: 2026/09/05'));
        expect(
          find.text('5日の債権者連絡メモを起票し相談文をコピーしました'),
          findsOneWidget,
        );

        await tester.ensureVisible(increaseBtn);
        await tester.pump();
        await tester.tap(increaseBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_payment_risk_increase_dialog_5')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('asset_payment_risk_increase_save_5')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const Key('asset_payment_risk_shortage_banner_5')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        await _unmount(tester);
      },
    );
  });
  testWidgets(
    'anonymous unconfirmed read never claims empty income or offers empty CTA',
    (tester) async {
      // This isolate starts anonymous and its setUp resets shared write locks.
      // No auth transition is awaited inside the widget FakeAsync zone.
      expect(Supabase.instance.client.auth.currentUser, isNull);
      await tester.binding.setSurfaceSize(const Size(1200, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      debugPrint('SYNTHETIC_ANONYMOUS before widget');
      await tester.pumpWidget(
        const MaterialApp(
          home: AssetManagementPage(
            assetLiabilityRepository:
                SharedPreferencesAssetLiabilityRepository(),
            debugInitialAssetData: {},
            debugInitialRecentFlows: [],
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      debugPrint('SYNTHETIC_ANONYMOUS widget ready');
      final card = find.byKey(const Key('asset_monthly_flow_priority_card'));
      expect(card, findsOneWidget);
      expect(
        find.byKey(const Key('asset_monthly_flow_income_cta')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('収入の読み取りを確認できないため未計算'),
        ),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester);
      debugPrint('SYNTHETIC_ANONYMOUS unmounted');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Issue #3289, #3395 & #3298: toggles emergency defense mode, renders AI history diff, and resolves reverse transfer conflicts',
    (tester) async {
      final now = DateTime(2026, 6, 25);
      final dateKey = DateFormat('yyyy-MM-dd').format(now);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1200, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: AssetManagementPage(
            debugNow: now,
            assetLiabilityRepository: _FakeDebtOverrideRepository(
              const <String, int>{'mobit': 26},
              monthlyState: AssetLiabilityMonthlyState(
                paidAccountNames: const <String>{'家賃'},
                paymentOverrides: const <String, double>{'mobit': 120000},
                paymentSourceAccountIds: const <String, String>{
                  'mobit': 'smbc_otsuka_branch',
                },
                transferTasks: <AssetLiabilityTransferTask>[
                  AssetLiabilityTransferTask(
                    id: 'conflict-task-smoke',
                    fromAccountId: 'smbc_otsuka_branch',
                    fromAccountName: '三井住友銀行大塚支店',
                    toAccountId: 'jibun_bank',
                    toAccountName: 'じぶん銀行',
                    amount: 80000,
                    dueDate: DateTime(2026, 6, 26),
                  ),
                ],
              ),
            ),
            debugInitialAssetData: <String, Map<String, double>>{
              dateKey: const <String, double>{
                '三井住友銀行大塚支店': 100000,
                'じぶん銀行': 150000,
                'モビット': -500000,
              },
            },
            debugInitialAiSummaryReferencedHistory: <AssetManagementAiAnalysisHistoryEntry>[
              AssetManagementAiAnalysisHistoryEntry(
                id: 'hist-prev-1',
                requestFingerprint: 'fp-prev-1',
                summaryText: '前回要約: 負債削減と支払期日前の残高移動を優先しましょう。',
                status: 'success',
                source: 'gemini',
                generatedAt: DateTime(2026, 6, 10, 12, 0),
                createdAt: DateTime(2026, 6, 10, 12, 0),
                reportBaseDate: DateTime(2026, 6, 10),
                providerChoiceReason: 'smoke',
                providerRoute: const <String, dynamic>{},
                inputPayload: const <String, dynamic>{
                  'workbook': <String, dynamic>{
                    'totals': <String, dynamic>{
                      'liability_total': -650000,
                      'cash_like_total': 120000,
                      'cash_after_scheduled_payments': -10000,
                      'monthly_unpaid_payment_total': 90000,
                    },
                  },
                },
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await _expandBoardGroups(tester);

      // #3395: 過去AI分析履歴との比較 UI が3セクションを表示する
      final historyCard = find.byKey(
        const Key('asset_ai_history_comparison_card'),
      );
      expect(historyCard, findsOneWidget);
      expect(
        find.descendant(
          of: historyCard,
          matching: find.text('前回からの改善点'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: historyCard,
          matching: find.text('前回から悪化した点'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: historyCard,
          matching: find.text('前回から未解決のままの事項'),
        ),
        findsOneWidget,
      );

      // #3289: 生活防衛モードトグルで必須支出のみ表示＆OFFで復元
      final toggleChip = find.byKey(
        const Key('asset_emergency_defense_mode_toggle'),
      );
      expect(toggleChip, findsOneWidget);
      expect(
        find.byKey(const Key('asset_emergency_defense_summary')),
        findsNothing,
      );

      await tester.ensureVisible(toggleChip);
      await tester.pump();
      await tester.tap(toggleChip);
      await tester.pumpAndSettle();

      final summaryBox = find.byKey(
        const Key('asset_emergency_defense_summary'),
      );
      expect(summaryBox, findsOneWidget);
      expect(
        find.descendant(
          of: summaryBox,
          matching: find.textContaining('今月の必要最低限合計'),
        ),
        findsOneWidget,
      );

      await tester.tap(toggleChip);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('asset_emergency_defense_summary')),
        findsNothing,
      );

      // #3298: 逆方向資金移動の衝突バナーと解消ダイアログ
      final conflictBanner = find.byKey(
        const Key('asset_transfer_conflict_banner'),
      );
      expect(conflictBanner, findsOneWidget);

      final resolveBtn = find.byKey(
        const Key('asset_transfer_conflict_resolve_button_0'),
      );
      await tester.ensureVisible(resolveBtn);
      await tester.pump();
      await tester.tap(resolveBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('asset_transfer_conflict_dialog')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('asset_transfer_conflict_postpone_button')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('asset_transfer_conflict_banner')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      await _unmount(tester);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

/// LWW テスト用: [prefKey] のローカル更新時刻をミラー (テスト注入時は現在時刻)
/// より古い時刻で記録した `AssetSyncTimestampStore` の保存値。
String _olderLocalTimestamps(String prefKey) {
  return jsonEncode(<String, String>{
    prefKey: DateTime.utc(2026, 1, 1).toIso8601String(),
  });
}
