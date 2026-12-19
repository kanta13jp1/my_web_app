import 'package:flutter/material.dart';

import '../widgets/budget_planner_module.dart';
import 'asset_management_page.dart';

/// 予算・財務プランナーページ (MoneyForward / Amazon Rufus 競合)
///
/// 実体は [BudgetPlannerModule] にモジュール化され (#6873)、資産管理ページ
/// 内の「予算プランナー」セクションと同一の実装を共有する。このページは
/// 従来ルート (/budget-financial-planner) のホストとして残り、タブの URL
/// 同期 (?tab=...) や月次予算・AI節約・シミュレーションの挙動は従来どおり
/// モジュール側が担う。
class BudgetFinancialPlannerPage extends StatelessWidget {
  const BudgetFinancialPlannerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('予算・財務プランナー'),
      ),
      body: BudgetPlannerModule(
        onOpenAssetManagement: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              settings: const RouteSettings(name: '/asset-management'),
              builder: (_) => const AssetManagementPage(
                initialFocus: AssetManagementInitialFocus.flow,
                emphasizeMonthlyFlow: true,
                entryLabel: '予算・財務プランナー',
                entryDescription:
                    '日々の予算管理と収支の判断は資産管理に統合しました。資産残高、固定費、借金ロックダウン、浪費抑制AIまで一つの画面で確認できます。',
              ),
            ),
          );
        },
      ),
    );
  }
}
