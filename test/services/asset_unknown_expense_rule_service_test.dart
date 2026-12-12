import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_unknown_expense_rule_service.dart';

void main() {
  group('AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop', () {
    test('プラス残高からの減少は対象 (従来動作)', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'みずほ銀行',
          previousAmount: 50000,
          currentAmount: 48000,
        ),
        isTrue,
      );
    });

    test('減少幅 1 円未満・増加は対象外', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '現金',
          previousAmount: 10000,
          currentAmount: 10000,
        ),
        isFalse,
      );
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '現金',
          previousAmount: 1000,
          currentAmount: 5000,
        ),
        isFalse,
      );
    });

    test('投資系タイプの減少は対象外 (評価損と区別できない)', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '証券口座',
          previousAmount: 100000,
          currentAmount: 90000,
        ),
        isFalse,
      );
    });

    test('現金: プラスからマイナスへ跨ぐ減少は対象 (従来動作)', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '現金',
          previousAmount: 500,
          currentAmount: -200,
        ),
        isTrue,
      );
    });

    test('現金: 残高 0 からマイナスへの減少も対象 (新規)', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '現金',
          previousAmount: 0,
          currentAmount: -3000,
        ),
        isTrue,
      );
    });

    test('現金: マイナス圏からさらに減少も対象 (新規)', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '現金',
          previousAmount: -3000,
          currentAmount: -8000,
        ),
        isTrue,
      );
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '手元現金',
          previousAmount: -100,
          currentAmount: -1100,
        ),
        isTrue,
      );
    });

    test('現金: マイナス圏での増加 (返済・補充) は対象外', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '現金',
          previousAmount: -8000,
          currentAmount: -2000,
        ),
        isFalse,
      );
    });

    test('現金以外: マイナス圏の減少は従来どおり対象外 (負債系の誤記録防止)', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'カード未払',
          previousAmount: -50000,
          currentAmount: -80000,
        ),
        isFalse,
      );
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '銀行口座',
          previousAmount: 0,
          currentAmount: -1000,
        ),
        isFalse,
      );
    });

    test('英語表記 cash も現金系として扱う', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'Cash Wallet',
          previousAmount: -100,
          currentAmount: -200,
        ),
        isTrue,
      );
    });

    test('ファミペイ: マイナス圏からさらに減少も支出として記録 (新規)', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'ファミペイ',
          previousAmount: -1000,
          currentAmount: -3000,
        ),
        isTrue,
      );
    });

    test('プリペイド: 0 からマイナスへの減少も対象', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'PayPay残高',
          previousAmount: 0,
          currentAmount: -500,
        ),
        isTrue,
      );
    });

    test('ファミペイカード: 負債名はマイナス圏の減少を記録しない (二重計上防止)', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'ファミペイカード',
          previousAmount: -1000,
          currentAmount: -3000,
        ),
        isFalse,
      );
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'auPAYカード',
          previousAmount: -50000,
          currentAmount: -90000,
        ),
        isFalse,
      );
    });

    test('プリペイド: マイナス圏での増加 (チャージ) は対象外', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'ファミペイ',
          previousAmount: -3000,
          currentAmount: -500,
        ),
        isFalse,
      );
    });
  });

  group('type 判定ヘルパー', () {
    test('isCashLikeType', () {
      expect(AssetUnknownExpenseRuleService.isCashLikeType('現金'), isTrue);
      expect(AssetUnknownExpenseRuleService.isCashLikeType('手元現金'), isTrue);
      expect(AssetUnknownExpenseRuleService.isCashLikeType('Cash'), isTrue);
      expect(AssetUnknownExpenseRuleService.isCashLikeType('みずほ銀行'), isFalse);
    });

    test('isInvestmentLikeType', () {
      expect(
        AssetUnknownExpenseRuleService.isInvestmentLikeType('証券口座'),
        isTrue,
      );
      expect(
        AssetUnknownExpenseRuleService.isInvestmentLikeType('NISA'),
        isTrue,
      );
      expect(
        AssetUnknownExpenseRuleService.isInvestmentLikeType('現金'),
        isFalse,
      );
    });

    test('isPrepaidLikeType', () {
      expect(
        AssetUnknownExpenseRuleService.isPrepaidLikeType('ファミペイ'),
        isTrue,
      );
      expect(
        AssetUnknownExpenseRuleService.isPrepaidLikeType('PayPay残高'),
        isTrue,
      );
      expect(AssetUnknownExpenseRuleService.isPrepaidLikeType('Suica'), isTrue);
      // カード/ローン等の負債名は除外。
      expect(
        AssetUnknownExpenseRuleService.isPrepaidLikeType('ファミペイカード'),
        isFalse,
      );
      expect(
        AssetUnknownExpenseRuleService.isPrepaidLikeType('PayPayカード'),
        isFalse,
      );
      expect(
        AssetUnknownExpenseRuleService.isPrepaidLikeType('三井住友銀行'),
        isFalse,
      );
    });
  });

  group('与信（あと払い）口座の二重計上防止', () {
    test('翌月払い等の与信名はプリペイド扱いにしない', () {
      for (final name in <String>[
        'FamiPay翌月払い',
        'ファミペイ あと払い',
        'PayPayあと払い',
        'メルペイスマート払い',
        'ファミペイ後払い',
        'PayPay残高リボ',
      ]) {
        expect(
          AssetUnknownExpenseRuleService.isPrepaidLikeType(name),
          isFalse,
          reason: '$name は与信取引なので支出の自動記録対象にしない',
        );
      }
    });

    test('負債マスタ管理下の口座は残高悪化を支出として記録しない', () {
      // 実際に起きた不具合: 口座名は「ファミペイ」だが実体は FamiPay翌月払い。
      // リボ残高への組み入れ 1,994 円が使途不明金として二重計上されていた。
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'ファミペイ',
          previousAmount: -287851,
          currentAmount: -289845,
          isManagedLiability: true,
        ),
        isFalse,
      );
    });

    test('負債マスタ管理下でなければ従来どおりプリペイドとして記録する', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'ファミペイ',
          previousAmount: -1000,
          currentAmount: -3000,
          isManagedLiability: false,
        ),
        isTrue,
      );
    });

    test('負債マスタ管理下でも現金の減少は従来どおり記録する', () {
      // 現金は返済スケジュールを持たないため isManagedLiability は立たない想定だが、
      // 万一立っても支出計上を止める副作用が現金へ及ばないことを明示する。
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '現金',
          previousAmount: 30000,
          currentAmount: 28000,
          isManagedLiability: false,
        ),
        isTrue,
      );
    });
  });

  group('支払済み返済で説明できる減少の二重計上防止', () {
    test('支払元が一致する支払済み返済だけを合計する', () {
      final total = AssetUnknownExpenseRuleService.sumPaidPaymentsFromAccount(
        accountName: 'じぶん銀行',
        paidPayments: [
          (sourceAccountName: 'じぶん銀行', amount: 40000.0),
          (sourceAccountName: '三井住友銀行', amount: 15000.0),
          (sourceAccountName: null, amount: 9000.0),
          (sourceAccountName: ' じぶん銀行 ', amount: 1000.0),
          (sourceAccountName: 'じぶん銀行', amount: 0.0),
        ],
      );
      expect(total, 41000);
    });

    test('支払元が一致しなければ説明額は 0 (口座違いは相殺しない)', () {
      final total = AssetUnknownExpenseRuleService.sumPaidPaymentsFromAccount(
        accountName: 'じぶん銀行',
        paidPayments: [
          (sourceAccountName: '三井住友銀行', amount: 40000.0),
        ],
      );
      expect(total, 0);
      // 説明が無ければ従来どおり記録対象。
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'じぶん銀行',
          previousAmount: 52603,
          currentAmount: 12603,
          explainedByPaidPayments: total,
        ),
        isTrue,
      );
    });

    test('減少と同額の返済で説明できる場合は記録しない (実発生ケース)', () {
      // 実際に起きた不具合: じぶん銀行 52,603 → 12,603 の減少 40,000 円は
      // auPAYカードの引き落としだったのに、使途不明金として二重計上された。
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'じぶん銀行',
          previousAmount: 52603,
          currentAmount: 12603,
          explainedByPaidPayments: 40000,
        ),
        isFalse,
      );
      expect(
        AssetUnknownExpenseRuleService.unexplainedDropAmount(
          previousAmount: 52603,
          currentAmount: 12603,
          explainedByPaidPayments: 40000,
        ),
        0,
      );
    });

    test('一部だけ説明できる場合は未説明分のみ記録対象になる', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'じぶん銀行',
          previousAmount: 100000,
          currentAmount: 50000,
          explainedByPaidPayments: 40000,
        ),
        isTrue,
      );
      expect(
        AssetUnknownExpenseRuleService.unexplainedDropAmount(
          previousAmount: 100000,
          currentAmount: 50000,
          explainedByPaidPayments: 40000,
        ),
        10000,
      );
    });

    test('説明額が減少を上回っても未説明分は負にならない', () {
      expect(
        AssetUnknownExpenseRuleService.unexplainedDropAmount(
          previousAmount: 30000,
          currentAmount: 20000,
          explainedByPaidPayments: 40000,
        ),
        0,
      );
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'じぶん銀行',
          previousAmount: 30000,
          currentAmount: 20000,
          explainedByPaidPayments: 40000,
        ),
        isFalse,
      );
    });
  });

  group('記録済み支出・振替で説明できる減少の二重計上防止', () {
    test('入出金元が一致する記録済み流出だけを合計する', () {
      final total =
          AssetUnknownExpenseRuleService.sumRecordedOutflowsFromAccount(
        accountName: '三井住友銀行大塚支店',
        recordedOutflows: [
          (sourceAccountName: '三井住友銀行大塚支店', amount: 63000.0),
          (sourceAccountName: 'じぶん銀行', amount: 60000.0),
          (sourceAccountName: null, amount: 9000.0),
          (sourceAccountName: ' 三井住友銀行大塚支店 ', amount: 1100.0),
          (sourceAccountName: '三井住友銀行大塚支店', amount: 0.0),
        ],
      );
      expect(total, 64100);
    });

    test('記録済み流出で一部だけ説明できる場合は未説明分のみ記録対象 (実発生ケース)', () {
      // 実際に起きた不具合: 三井住友銀行大塚支店 425,452 → 2,936 の減少
      // 422,516 円がそのまま使途不明金として自動記録されたが、その間の
      // 家賃・手数料・振替 254,100 円は家計簿に記録済みだった。
      expect(
        AssetUnknownExpenseRuleService.unexplainedDropAmount(
          previousAmount: 425452,
          currentAmount: 2936,
          explainedByRecordedFlows: 254100,
        ),
        168416,
      );
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '三井住友銀行大塚支店',
          previousAmount: 425452,
          currentAmount: 2936,
          explainedByRecordedFlows: 254100,
        ),
        isTrue,
      );
    });

    test('記録済み流出で全て説明できる場合は記録しない', () {
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: '三井住友銀行大塚支店',
          previousAmount: 100000,
          currentAmount: 40000,
          explainedByRecordedFlows: 60000,
        ),
        isFalse,
      );
      expect(
        AssetUnknownExpenseRuleService.unexplainedDropAmount(
          previousAmount: 100000,
          currentAmount: 40000,
          explainedByRecordedFlows: 60000,
        ),
        0,
      );
    });

    test('支払済み返済と記録済み流出は合算して差し引く', () {
      expect(
        AssetUnknownExpenseRuleService.unexplainedDropAmount(
          previousAmount: 100000,
          currentAmount: 20000,
          explainedByPaidPayments: 40000,
          explainedByRecordedFlows: 40000,
        ),
        0,
      );
      expect(
        AssetUnknownExpenseRuleService.shouldAutoRecordFromAssetDrop(
          assetType: 'じぶん銀行',
          previousAmount: 100000,
          currentAmount: 20000,
          explainedByPaidPayments: 40000,
          explainedByRecordedFlows: 40000,
        ),
        isFalse,
      );
      // 合算しても説明しきれない分は記録対象のまま。
      expect(
        AssetUnknownExpenseRuleService.unexplainedDropAmount(
          previousAmount: 100000,
          currentAmount: 20000,
          explainedByPaidPayments: 30000,
          explainedByRecordedFlows: 40000,
        ),
        10000,
      );
    });
  });
}
