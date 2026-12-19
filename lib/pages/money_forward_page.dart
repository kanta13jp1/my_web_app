import 'package:flutter/material.dart';

import 'asset_management_page.dart';

/// MoneyForward 連携ページ (#6874 で退役)。
///
/// Legacy route kept for backward compatibility.
/// 実体は MoneyForwardSyncModule として資産管理ページ内の
/// 「MoneyForward同期詳細」セクションに統合され、このページは従来
/// ルート (/money-forward) から資産管理へ案内する導線としてのみ残る。
/// 同期詳細 (連携状態・総資産・口座内訳・取引履歴) は資産管理の
/// セクションで従来どおり使える。
class MoneyForwardPage extends StatelessWidget {
  const MoneyForwardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const AssetManagementPage(
      initialFocus: AssetManagementInitialFocus.assets,
      entryLabel: 'MoneyForward連携',
      entryDescription:
          '口座・証券・家計の確認は資産管理に統合しました。資産残高、収支、固定費、借金ロックダウン、浪費抑制AIを一つの画面で見られます。',
    );
  }
}
