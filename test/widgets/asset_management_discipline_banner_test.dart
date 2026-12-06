import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_liability_monthly_state_store.dart';
import 'package:my_web_app/services/asset_revolving_credit_config_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
}

/// 宣言違反の月次バナーは管理ボードの「明細と照合」グループ
/// (初期折りたたみ) の中へ移ったため、バナーを確認する前に
/// グループを展開する。
Future<void> _expandBoardDetailsGroup(WidgetTester tester) async {
  final tile = find.byKey(const Key('asset_board_group_details'));
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'http://127.0.0.1:9999',
      publishableKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });

  testWidgets('借金しない宣言違反がある月は上部赤バナーが表示され、停止ToDo作成で使用停止中タグが付く (#4217)', (
    tester,
  ) async {
    final now = DateTime.now();
    final dateKey = DateFormat('yyyy-MM-dd').format(now);
    const fn = AssetLiabilityMonthlyStateStore.formatSalaryCycleMonthKey;
    final monthKey = fn(now);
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

    // 1. 違反あり: バナーが表示され、停止ToDo作成で対象口座に使用停止中タグが付く
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugCalendarNow: DateTime(2026, 7, 10),
          debugRevolvingConfigsMirror: mirrorValue,
          debugInitialAssetData: <String, Map<String, double>>{
            dateKey: const <String, double>{'財布(現金)': 50000, 'ファミペイ': -100000},
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    await _expandBoardDetailsGroup(tester);

    expect(
      find.byKey(const Key('asset_discipline_violation_banner')),
      findsOneWidget,
    );
    final suspendButton = find.byKey(
      const Key('discipline_banner_suspend_todo_famipay_card'),
    );
    expect(suspendButton, findsOneWidget);

    await tester.ensureVisible(suspendButton);
    await tester.tap(suspendButton);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('debt_suspended_tag_famipay_card')),
      findsOneWidget,
    );

    await _unmount(tester);

    // 2. 違反なし: バナーは表示されない
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugCalendarNow: DateTime(2026, 7, 10),
          debugInitialAssetData: <String, Map<String, double>>{
            dateKey: const <String, double>{'財布(現金)': 200000, 'ファミペイ': 0},
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // 折りたたみの内側に隠れて見えないだけ、にならないよう展開してから
    // バナーが本当に無いことを確認する。
    await _expandBoardDetailsGroup(tester);

    expect(
      find.byKey(const Key('asset_discipline_violation_banner')),
      findsNothing,
    );

    await _unmount(tester);
  });
}
