import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_alert.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/services/asset_alert_center_service.dart';
import 'package:my_web_app/services/asset_liability_payment_reminder_service.dart';
import 'package:my_web_app/services/asset_liability_planning_service.dart';

/// 資産ページ Round-3 P2 の回帰テスト。
///
/// - 期限超過の定義統一: カード原資のサブスク (資金繰りフラグでは
///   `overdue` にならない) も、アラートセンターでは期限超過として数える。
///   要約ストリップの件数はアラートセンター側に寄せたため、両者の
///   定義差をここで固定する。
/// - 支払元の解決: 部分一致フォールバックの廃止と、定期固定費マスタの
///   振替元 (実値) が汎用マップより優先されること。
void main() {
  const service = AssetLiabilityPlanningService();
  final base = DateTime(2026, 12, 9);

  group('期限超過の定義 (アラートセンターが正)', () {
    test('カード原資の期限超過サブスクがアラートセンターで数えられる', () {
      final workbook = service.buildWorkbook(
        latestSnapshot: const <String, double>{
          '現金': 6433,
          'じぶん銀行': 52603,
          'ファミマカード': -289658,
          'アコムショッピング': -2236573,
        },
        baseDate: base,
        salaryDay: 25,
        // アコムショッピング自体の今サイクル分は支払済み (期限超過の対象は
        // サブスク分だけにする)。
        paidAccountNames: const <String>{'acom_shopping'},
        recurringFixedCosts: const <AssetRecurringFixedCost>[
          AssetRecurringFixedCost(
            id: 'mf_sub',
            name: 'マネーフォワード',
            amount: 590,
            paymentDay: 5,
            category: AssetRecurringFixedCostCategory.subscription,
            sourceAccountId: 'acom_shopping',
          ),
        ],
      );

      // planner の row.overdue フラグはカード原資固定費を除外するため、
      // 資金繰り行ベースの件数は 0 (これが旧チップの「期限超過 0件」)。
      expect(workbook.overdueCashflowRows, isEmpty);

      // アラートセンター (リマインダー候補が単一の真実) では 1 件。
      const alertService = AssetAlertCenterService();
      final center = alertService.build(workbook: workbook, now: base);
      expect(center.overdueCount, 1);
      final overdueAlerts = center.alerts
          .where((a) => a.category == AssetAlertCategory.overduePayment)
          .toList();
      expect(overdueAlerts, hasLength(1));
      expect(overdueAlerts.single.title, contains('マネーフォワード'));
      expect(overdueAlerts.single.detail, contains('支払元: アコムショッピング'));

      // リマインダー候補の overdue 件数とも一致する。
      const reminderService = AssetLiabilityPaymentReminderService();
      final overdueCandidates = reminderService
          .buildCandidates(workbook: workbook, now: base)
          .where(
            (c) => c.status == AssetLiabilityPaymentReminderStatus.overdue,
          )
          .length;
      expect(center.overdueCount, overdueCandidates);
    });
  });

  group('支払元の解決', () {
    test('部分一致フォールバックは無関係な口座の設定を漏れ込ませない', () {
      final workbook = service.buildWorkbook(
        latestSnapshot: const <String, double>{
          'じぶん銀行': 52603,
          'アコムショッピング': -2236573,
          'au': -30757,
        },
        baseDate: base,
        salaryDay: 25,
        recurringFixedCosts: const <AssetRecurringFixedCost>[
          AssetRecurringFixedCost(
            id: 'claude_sub',
            name: 'Claude',
            amount: 3574,
            paymentDay: 3,
            category: AssetRecurringFixedCostCategory.subscription,
            // 振替元はマスタ未設定。
          ),
        ],
        // 'au' 向けの設定 ('claude' は部分文字列 'au' を含むため、
        // 旧実装の contains マッチでは Claude 行へ漏れ込んでいた)。
        paymentSourceAccountIds: const <String, String>{
          'au': 'acom_shopping',
        },
      );

      final row = workbook.debtMasterRows.firstWhere((r) => r.name == 'Claude');
      expect(row.paymentSourceAccountId, isNull);
      expect(row.paymentSourceAccountName, isNull);
    });

    test('定期固定費マスタの振替元が汎用マップの上書きより優先される', () {
      final probe = service.buildWorkbook(
        latestSnapshot: const <String, double>{
          'じぶん銀行': 52603,
          'ファミマカード': -289658,
          'アコムショッピング': -2236573,
        },
        baseDate: base,
        salaryDay: 25,
      );
      final famimaId = probe.accounts.firstWhere((a) => a.name == 'ファミマカード').id;

      final workbook = service.buildWorkbook(
        latestSnapshot: const <String, double>{
          'じぶん銀行': 52603,
          'ファミマカード': -289658,
          'アコムショッピング': -2236573,
        },
        baseDate: base,
        salaryDay: 25,
        recurringFixedCosts: <AssetRecurringFixedCost>[
          AssetRecurringFixedCost(
            id: 'claude_sub',
            name: 'Claude',
            amount: 3574,
            paymentDay: 3,
            category: AssetRecurringFixedCostCategory.subscription,
            sourceAccountId: famimaId,
          ),
        ],
        // 汎用マップ側に同じ口座 ID キーの別値があっても、マスタの
        // 実値 (ファミマカード) が正本として勝つ。
        paymentSourceAccountIds: const <String, String>{
          'custom_claude': 'acom_shopping',
        },
      );

      final row = workbook.debtMasterRows.firstWhere((r) => r.name == 'Claude');
      expect(row.paymentSourceAccountId, famimaId);
      expect(row.paymentSourceAccountName, 'ファミマカード');
    });

    test('名称キーで保存された設定は完全一致で従来どおり解決される', () {
      final workbook = service.buildWorkbook(
        latestSnapshot: const <String, double>{
          'じぶん銀行': 52603,
          'auPAYカード': -450399,
        },
        baseDate: base,
        salaryDay: 25,
        paymentSourceAccountIds: const <String, String>{
          'auPAYカード': 'jibun_bank',
        },
      );

      final row =
          workbook.debtMasterRows.firstWhere((r) => r.name == 'auPAYカード');
      expect(row.paymentSourceAccountId, 'jibun_bank');
      expect(row.paymentSourceAccountName, 'じぶん銀行');
    });

    test('記号・空白の表記ゆれは記号除去後の完全一致で解決される', () {
      final workbook = service.buildWorkbook(
        latestSnapshot: const <String, double>{
          'じぶん銀行': 52603,
          'auPAYカード': -450399,
        },
        baseDate: base,
        salaryDay: 25,
        paymentSourceAccountIds: const <String, String>{
          'auPAY-カード': 'jibun_bank',
        },
      );

      final row =
          workbook.debtMasterRows.firstWhere((r) => r.name == 'auPAYカード');
      expect(row.paymentSourceAccountId, 'jibun_bank');
    });
  });
}
