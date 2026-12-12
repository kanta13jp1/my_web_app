import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_paid_balance_movement_service.dart';

void main() {
  group('AssetPaidBalanceMovementService.planMovements', () {
    const today = '2026-12-11';
    const before = '2026-12-06';

    test('支払済み化で負債残高と支払元残高の両方が動く (実発生ケース)', () {
      // auPAYカード ¥40,000 を じぶん銀行 から支払ったケース。
      final movements = AssetPaidBalanceMovementService.planMovements(
        inputs: const [
          AssetPaidBalanceMovementInput(
            liabilityAccountName: 'auPAYカード',
            paymentAmount: 40000,
            sourceAccountName: 'じぶん銀行',
            liabilityLatestAmount: -450399,
            liabilityLatestDateKey: before,
            sourceLatestAmount: 52603,
            sourceLatestDateKey: before,
          ),
        ],
        todayDateKey: today,
      );
      expect(movements, {'auPAYカード': -410399.0, 'じぶん銀行': 12603.0});
    });

    test('支払元が未設定なら負債側だけが動く', () {
      final movements = AssetPaidBalanceMovementService.planMovements(
        inputs: const [
          AssetPaidBalanceMovementInput(
            liabilityAccountName: 'モビット',
            paymentAmount: 31000,
            liabilityLatestAmount: -1525808,
            liabilityLatestDateKey: before,
          ),
        ],
        todayDateKey: today,
      );
      expect(movements, {'モビット': -1494808.0});
    });

    test('負債側が本日更新済みならその側は動かさない (二重適用防止)', () {
      final movements = AssetPaidBalanceMovementService.planMovements(
        inputs: const [
          AssetPaidBalanceMovementInput(
            liabilityAccountName: 'auPAYカード',
            paymentAmount: 40000,
            sourceAccountName: 'じぶん銀行',
            liabilityLatestAmount: -410399,
            liabilityLatestDateKey: today,
            sourceLatestAmount: 52603,
            sourceLatestDateKey: before,
          ),
        ],
        todayDateKey: today,
      );
      expect(movements, {'じぶん銀行': 12603.0});
    });

    test('支払元が本日更新済みなら支払元側は動かさない', () {
      final movements = AssetPaidBalanceMovementService.planMovements(
        inputs: const [
          AssetPaidBalanceMovementInput(
            liabilityAccountName: 'auPAYカード',
            paymentAmount: 40000,
            sourceAccountName: 'じぶん銀行',
            liabilityLatestAmount: -450399,
            liabilityLatestDateKey: before,
            sourceLatestAmount: 12603,
            sourceLatestDateKey: today,
          ),
        ],
        todayDateKey: today,
      );
      expect(movements, {'auPAYカード': -410399.0});
    });

    test('支払額 0 円・残高履歴なし・プラス残高の負債は対象外', () {
      final movements = AssetPaidBalanceMovementService.planMovements(
        inputs: const [
          AssetPaidBalanceMovementInput(
            liabilityAccountName: 'ゼロ円カード',
            paymentAmount: 0,
            liabilityLatestAmount: -1000,
            liabilityLatestDateKey: before,
          ),
          AssetPaidBalanceMovementInput(
            liabilityAccountName: '履歴なしカード',
            paymentAmount: 5000,
          ),
          AssetPaidBalanceMovementInput(
            liabilityAccountName: 'プラス残高',
            paymentAmount: 5000,
            liabilityLatestAmount: 5000,
            liabilityLatestDateKey: before,
          ),
        ],
        todayDateKey: today,
      );
      expect(movements, isEmpty);
    });

    test('同じ支払元を共有する複数行は支払元側を合算して 1 回で動かす', () {
      final movements = AssetPaidBalanceMovementService.planMovements(
        inputs: const [
          AssetPaidBalanceMovementInput(
            liabilityAccountName: 'auPAYカード',
            paymentAmount: 40000,
            sourceAccountName: 'じぶん銀行',
            liabilityLatestAmount: -450399,
            liabilityLatestDateKey: before,
            sourceLatestAmount: 100000,
            sourceLatestDateKey: before,
          ),
          AssetPaidBalanceMovementInput(
            liabilityAccountName: 'じぶんローン',
            paymentAmount: 15000,
            sourceAccountName: 'じぶん銀行',
            liabilityLatestAmount: -990429,
            liabilityLatestDateKey: before,
            sourceLatestAmount: 100000,
            sourceLatestDateKey: before,
          ),
        ],
        todayDateKey: today,
      );
      expect(movements, {
        'auPAYカード': -410399.0,
        'じぶんローン': -975429.0,
        'じぶん銀行': 45000.0,
      });
    });

    test('支払元が負債自身を指す行は支払元側を動かさない', () {
      final movements = AssetPaidBalanceMovementService.planMovements(
        inputs: const [
          AssetPaidBalanceMovementInput(
            liabilityAccountName: '自己参照カード',
            paymentAmount: 5000,
            sourceAccountName: '自己参照カード',
            liabilityLatestAmount: -20000,
            liabilityLatestDateKey: before,
            sourceLatestAmount: -20000,
            sourceLatestDateKey: before,
          ),
        ],
        todayDateKey: today,
      );
      expect(movements, {'自己参照カード': -15000.0});
    });
  });
}
