import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_liability_monthly_state_store.dart';
import 'package:my_web_app/services/asset_liability_planning_service.dart';
import 'package:my_web_app/services/asset_liability_repository.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _date = DateTime(2026, 9, 1);

class _RecordingRepository extends SharedPreferencesAssetLiabilityRepository {
  _RecordingRepository() {
    final defaults = const AssetLiabilityPlanningService().buildWorkbook(
      latestSnapshot: const <String, double>{},
      baseDate: _date,
    );
    current = AssetLiabilityMonthlyState(
      paidAccountNames: defaults.debtMasterRows.map((row) => row.id).toSet(),
    );
  }
  late AssetLiabilityMonthlyState current;
  bool failSave = false;
  Completer<void>? saveGate;
  @override
  Future<AssetLiabilityMonthlyState> loadMonth(DateTime month) async => current;
  @override
  Future<void> saveMonth({
    required DateTime month,
    required AssetLiabilityMonthlyState state,
  }) async {
    final gate = saveGate;
    if (gate != null) await gate.future;
    if (failSave) throw StateError('synthetic storage failure');
    current = state;
  }
}

Future<void> _pump(
  WidgetTester tester,
  _RecordingRepository repository, {
  double bank = 500000,
}) async {
  AssetSyncDirtyKeysStore.resetWriteLockForTest();
  AssetRecurringTombstoneSyncService.resetSharedForTest();
  await tester.pumpWidget(
    MaterialApp(
      home: AssetManagementPage(
        debugNow: _date,
        debugCalendarNow: _date,
        assetLiabilityRepository: repository,
        debugInitialAssetData: <String, Map<String, double>>{
          '2026-09-01': <String, double>{'財布(現金)': 1000, '三井住友銀行': bank},
        },
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
  await _expandBoardHistoryGroup(tester);
}

/// トリアージガイドカードは AI アシスタント節の中にあり、管理ボードの
/// 「履歴とレポート」グループ (初期折りたたみ) へ節ごと移ったため、
/// 対話前にグループを展開する。
Future<void> _expandBoardHistoryGroup(WidgetTester tester) async {
  final tile = find.byKey(const Key('asset_board_group_history'));
  if (tile.evaluate().isEmpty) return;
  final controller = tester.widget<ExpansionTile>(tile).controller;
  if (controller != null && controller.isExpanded) return;
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
}

Future<void> _tapAmount(WidgetTester tester, int amount) async {
  final button = find.byKey(Key('triage_withdrawal_template_$amount'));
  expect(button, findsOneWidget);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _captureEvidence(
  WidgetTester tester,
  Future<void> Function(WidgetTester, String, Finder)? capture,
  String name, {
  bool task = false,
}) async {
  if (capture == null) return;
  final target = task
      ? find.textContaining('三井住友銀行 -> 財布(現金)')
      : find.byKey(const Key('triage_withdrawal_template_10000'));
  expect(target, findsOneWidget);
  await Scrollable.ensureVisible(
    tester.element(target),
    alignment: 0.5,
  );
  await capture(tester, name, target);
}

void main({
  Size? evidenceViewport,
  Future<void> Function(WidgetTester, String, Finder)? captureEvidence,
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
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets(
      'triage amounts save once, recalculate and survive page recreation',
      (tester) async {
    await tester.binding
        .setSurfaceSize(evidenceViewport ?? const Size(1200, 3200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final amount in [10000, 20000]) {
      final repository = _RecordingRepository();
      await _pump(tester, repository);
      expect(find.textContaining('生活費は専用財布へ'), findsWidgets);
      await _captureEvidence(tester, captureEvidence, 'before-$amount');
      repository.saveGate = Completer<void>();
      await _tapAmount(tester, amount);
      expect(repository.current.transferTasks, isEmpty);
      for (final pendingAmount in [10000, 20000]) {
        final button = tester.widget<OutlinedButton>(
          find.byKey(Key('triage_withdrawal_template_$pendingAmount')),
        );
        expect(button.onPressed, isNull);
      }
      repository.saveGate!.complete();
      repository.saveGate = null;
      await tester.pump(const Duration(milliseconds: 500));
      expect(repository.current.transferTasks, hasLength(1));
      final task = repository.current.transferTasks.single;
      expect(task.amount, amount.toDouble());
      expect(task.fromAccountName, '三井住友銀行');
      expect(task.toAccountName, '財布(現金)');
      expect(task.dueDate, _date);
      expect(task.completed, isFalse);
      final projected = amount == 10000 ? '¥490,000' : '¥480,000';
      expect(find.textContaining(projected), findsWidgets);
      await _captureEvidence(
        tester,
        captureEvidence,
        'saved-$amount',
        task: true,
      );
      await _tapAmount(tester, amount);
      expect(repository.current.transferTasks, hasLength(1));
      await _unmount(tester);
      await _pump(tester, repository);
      expect(find.textContaining(projected), findsWidgets);
      await _tapAmount(tester, amount);
      expect(repository.current.transferTasks, hasLength(1));
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    }
  });

  testWidgets('pending withdrawal removes unaffordable templates',
      (tester) async {
    await tester.binding
        .setSurfaceSize(evidenceViewport ?? const Size(1200, 3200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _RecordingRepository();
    await _pump(tester, repository, bank: 15000);
    expect(
      find.byKey(const Key('triage_withdrawal_template_20000')),
      findsNothing,
    );
    await _tapAmount(tester, 10000);
    expect(repository.current.transferTasks, hasLength(1));
    expect(
      find.byKey(const Key('triage_withdrawal_template_10000')),
      findsNothing,
    );
    expect(find.textContaining('¥5,000'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  testWidgets('failed storage rolls back and allows retry', (tester) async {
    await tester.binding
        .setSurfaceSize(evidenceViewport ?? const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _RecordingRepository();
    await _pump(tester, repository);
    repository.failSave = true;
    await _tapAmount(tester, 10000);
    expect(repository.current.transferTasks, isEmpty);
    expect(find.textContaining('出金タスクを保存できませんでした'), findsOneWidget);
    await _captureEvidence(tester, captureEvidence, 'save-failure');
    repository.failSave = false;
    await _tapAmount(tester, 10000);
    expect(repository.current.transferTasks, hasLength(1));
    await _captureEvidence(tester, captureEvidence, 'recovered', task: true);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });
}
