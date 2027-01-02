import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// DepartmentFinanceSummaryRepository のメソッド定義を参照できないため、
// CfoOfficePage のソースを読み込む契約テストで表示整理を検証する。
void main() {
  late String source;

  setUpAll(() {
    source = File('lib/pages/cfo_office_page.dart').readAsStringSync();
  });

  test('財務ハブのタイトルと説明カードを表示する', () {
    expect(source, contains("'財務ハブ（資産・家計）'"));
    expect(source, contains("'財務の入口をここにまとめています'"));
    expect(
      source,
      contains(
        '資産・家計管理を中心に、月次収支・予算・固定費・決済連携・決算レポートへ進めます。'
        '残高の記録や支払いは資産・家計管理で行います。',
      ),
    );
    expect(source, isNot(contains('CFO OFFICE (財務)')));
  });

  test('CFO 起動時プロンプトを生表示しない', () {
    expect(source, isNot(contains('AgentWorkspacePanel')));
    expect(source, isNot(contains('agent_workspace_panel')));
    expect(source, isNot(contains('agent_org_service')));
    expect(source, isNot(contains('agent_task')));
    expect(source, isNot(contains('CFO 起動時プロンプト')));
    expect(source, isNot(contains('identity')));
    expect(source, isNot(contains('Open Tasks')));
  });

  test('説明カード → 資産 → コスト → 表示モード → メニューの順に並ぶ', () {
    final body = source.substring(source.indexOf('children: <Widget>['));
    final order = <String>[
      '_buildIntroCard(context)',
      'CfoAssetSummaryCard(',
      'CfoCostSummaryCard(',
      'const DisplayModeExperimentCard()',
      '_buildMenuCard(',
    ].map(body.indexOf).toList();
    expect(order, everyElement(greaterThanOrEqualTo(0)));
    for (var i = 1; i < order.length; i++) {
      expect(order[i], greaterThan(order[i - 1]));
    }
  });

  test('資産・家計管理メニューに改名し、遷移先は維持する', () {
    expect(source, contains("'資産・家計管理'"));
    expect(source, contains("'口座・資産・負債・支払予定・月次収支を管理します。'"));
    expect(source, isNot(contains('資産管理闘争')));
    for (final route in <String>[
      "'/monthly-kpi-dashboard'",
      "'/budget-financial-planner'",
      "'/cfo-cost-ledger'",
      "'/asset-management'",
      "'/payment-channel-ledger'",
      "'/financial-report'",
    ]) {
      expect(source, contains(route));
    }
    expect(RegExp(r'_buildMenuCard\(\s*context,').allMatches(source).length, 6);
  });
}
