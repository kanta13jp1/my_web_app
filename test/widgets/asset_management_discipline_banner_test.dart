import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_account_balance_history_store.dart';
import 'package:my_web_app/services/asset_liability_monthly_state_store.dart';
import 'package:my_web_app/services/asset_revolving_credit_config_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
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

    expect(
      find.byKey(const Key('asset_discipline_violation_banner')),
      findsNothing,
    );

    await _unmount(tester);
  });

  testWidgets('違反詳細モーダルから実残高更新・照合済み・引落日固定カード登録で警告を解消できる', (
    tester,
  ) async {
    final now = DateTime(2026, 7, 10);
    final dateKey = DateFormat('yyyy-MM-dd').format(now);
    final monthKey =
        AssetLiabilityMonthlyStateStore.formatSalaryCycleMonthKey(now);
    final revolvingMirror = AssetRevolvingCreditConfigStore.encodeMirrorValue(
      <String, AssetLiabilityRevolvingCreditConfig>{
        'aupay_card': const AssetLiabilityRevolvingCreditConfig(
          monthlyAmount: 5000,
          newUsageAmount: 10000,
          paymentDay: 10,
        ),
      },
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      AssetAccountBalanceHistoryStore.prefsKey: jsonEncode(
        <String, Map<String, double>>{
          '2026-06': <String, double>{'jibun_bank_card_loan': 200000},
        },
      ),
      AssetLiabilityMonthlyStateStore.paymentPrefsKey: jsonEncode(
        <String, Map<String, double>>{
          monthKey: <String, double>{'jibun_bank_card_loan': 15000},
        },
      ),
      AssetLiabilityMonthlyStateStore.actualPaymentPrefsKey: jsonEncode(
        <String, Map<String, double>>{
          monthKey: <String, double>{
            'jibun_bank_card_loan': 15000,
            'aupay_card': 15000,
          },
        },
      ),
      AssetLiabilityMonthlyStateStore.paidPrefsKey: jsonEncode(
        <String, List<String>>{
          monthKey: <String>['jibun_bank_card_loan', 'aupay_card'],
        },
      ),
      AssetLiabilityMonthlyStateStore.debtPaymentDayPrefsKey: jsonEncode(
        <String, int>{'aupay_card': 10, 'jibun_bank_card_loan': 5},
      ),
      AssetLiabilityMonthlyStateStore.confirmedPaymentDaysPrefsKey: jsonEncode(
        <String, Map<String, double>>{
          monthKey: <String, double>{'aupay_card': 10},
        },
      ),
    });
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: now,
          debugCalendarNow: now,
          debugRevolvingConfigsMirror: revolvingMirror,
          debugInitialAssetData: <String, Map<String, double>>{
            dateKey: const <String, double>{
              '財布(現金)': 100000,
              'じぶんローン': -200000,
              'auPayカード': -100000,
            },
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    final openModalButton = find.byKey(
      const Key('asset_discipline_banner_open_modal_button'),
    );
    expect(openModalButton, findsOneWidget);
    await tester.ensureVisible(openModalButton);
    await tester.tap(openModalButton);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('asset_discipline_violations_modal')),
      findsOneWidget,
    );

    // 1. auPayカードを引落日固定カードとして登録し、25日ルール違反を解消
    final fixedDayBtn = find.byKey(
      const Key('asset_discipline_fixed_payment_day_aupay_card'),
    );
    expect(fixedDayBtn, findsOneWidget);
    await tester.ensureVisible(fixedDayBtn);
    await tester.tap(fixedDayBtn);
    await tester.pumpAndSettle();

    expect(fixedDayBtn, findsNothing);

    // 2. じぶんローンを「追加借入なし（照合済み）」として記録し、全件解消
    final reconcileBtn = find.byKey(
      const Key('asset_discipline_reconcile_no_borrowing_jibun_bank_card_loan'),
    );
    expect(reconcileBtn, findsOneWidget);
    await tester.ensureVisible(reconcileBtn);
    await tester.tap(reconcileBtn);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('asset_discipline_modal_all_resolved')),
      findsOneWidget,
    );

    await tester.tap(find.text('閉じる'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('asset_discipline_violation_banner')),
      findsNothing,
    );

    await _unmount(tester);
  });

  testWidgets('前月以前のまま残高未更新の返済済みローンは残高未更新案内になり実残高更新できる', (
    tester,
  ) async {
    final now = DateTime(2026, 7, 10);
    const staleDateKey = '2026-06-28';
    final monthKey =
        AssetLiabilityMonthlyStateStore.formatSalaryCycleMonthKey(now);
    SharedPreferences.setMockInitialValues(<String, Object>{
      AssetAccountBalanceHistoryStore.prefsKey: jsonEncode(
        <String, Map<String, double>>{
          '2026-06': <String, double>{'jibun_bank_card_loan': 200000},
        },
      ),
      AssetLiabilityMonthlyStateStore.paymentPrefsKey: jsonEncode(
        <String, Map<String, double>>{
          monthKey: <String, double>{'jibun_bank_card_loan': 15000},
        },
      ),
      AssetLiabilityMonthlyStateStore.actualPaymentPrefsKey: jsonEncode(
        <String, Map<String, double>>{
          monthKey: <String, double>{'jibun_bank_card_loan': 15000},
        },
      ),
      AssetLiabilityMonthlyStateStore.paidPrefsKey: jsonEncode(
        <String, List<String>>{
          monthKey: <String>['jibun_bank_card_loan'],
        },
      ),
      AssetLiabilityMonthlyStateStore.debtPaymentDayPrefsKey: jsonEncode(
        <String, int>{'jibun_bank_card_loan': 5},
      ),
    });
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: now,
          debugCalendarNow: now,
          debugInitialAssetData: const <String, Map<String, double>>{
            staleDateKey: <String, double>{
              '財布(現金)': 100000,
              'じぶんローン': -200000,
            },
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // 誤検知の赤バナーは出ず、モニター内に「残高未更新」案内が表示される
    expect(
      find.byKey(const Key('asset_discipline_violation_banner')),
      findsNothing,
    );
    final updateBtn = find.byKey(
      const Key('asset_discipline_stale_update_balance_jibun_bank_card_loan'),
    );
    expect(
      find.byKey(const Key('asset_discipline_stale_balance_section')),
      findsOneWidget,
    );
    expect(updateBtn, findsOneWidget);

    await tester.ensureVisible(updateBtn);
    await tester.tap(updateBtn);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('asset_discipline_balance_update_dialog')),
      findsOneWidget,
    );
    final saveBtn = find.byKey(
      const Key('asset_discipline_balance_update_save'),
    );
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('asset_discipline_stale_balance_section')),
      findsNothing,
    );

    await _unmount(tester);
  });
}
