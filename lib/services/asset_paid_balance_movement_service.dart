/// 支払済み化に伴う残高移動の計画ロジック。
/// asset_management_page から切り出した pure logic (UI / Supabase 非依存)。
///
/// 支払予定を「支払済み」にしても従来は予定の状態だけが変わり、負債残高と
/// 支払元口座の残高は手で記録し直すまで動かなかった。本サービスは、支払済み
/// への遷移時に「どの口座をいくらへ記録すべきか」を決める。実際の記録は
/// ページ側が既存の残高記録パスに委ねる。
class AssetPaidBalanceMovementService {
  const AssetPaidBalanceMovementService._();

  /// 口座名をキーに、その口座へ記録すべき新しい残高を返す。
  ///
  /// 移動のルール:
  /// - 支払額が 1 円未満の行は対象外。
  /// - 負債側: 記録済み残高があり、本日まだ更新されておらず、残高が
  ///   マイナス（負債の記録慣行）な場合のみ、残高 + 支払額 へ動かす。
  ///   本日更新済みの残高は「支払い反映済み」とみなして二重適用しない。
  /// - 支払元側: 支払元が設定され、記録済み残高があり、本日まだ更新
  ///   されていない場合のみ、残高 - 支払額 へ動かす。支払元未設定の
  ///   支払いは負債側だけが動く。
  /// - 同じ支払元を共有する複数行は、支払元側の減少を合算してから
  ///   1 回の記録にする（行ごとに最新残高から引くと上書きで消えるため）。
  /// - 支払元が負債自身を指す行は支払元側を動かさない。
  static Map<String, double> planMovements({
    required List<AssetPaidBalanceMovementInput> inputs,
    required String todayDateKey,
  }) {
    final latestAmounts = <String, double>{};
    final deltas = <String, double>{};
    void addDelta(String accountName, double delta) {
      deltas[accountName] = (deltas[accountName] ?? 0) + delta;
    }

    for (final input in inputs) {
      if (input.paymentAmount < 1) {
        continue;
      }
      final liabilityName = input.liabilityAccountName.trim();
      if (liabilityName.isNotEmpty &&
          input.liabilityLatestAmount != null &&
          input.liabilityLatestDateKey != null &&
          input.liabilityLatestDateKey != todayDateKey &&
          input.liabilityLatestAmount! < 0) {
        latestAmounts[liabilityName] = input.liabilityLatestAmount!;
        addDelta(liabilityName, input.paymentAmount);
      }
      final sourceName = input.sourceAccountName?.trim();
      if (sourceName != null &&
          sourceName.isNotEmpty &&
          sourceName != liabilityName &&
          input.sourceLatestAmount != null &&
          input.sourceLatestDateKey != null &&
          input.sourceLatestDateKey != todayDateKey) {
        latestAmounts[sourceName] = input.sourceLatestAmount!;
        addDelta(sourceName, -input.paymentAmount);
      }
    }

    final movements = <String, double>{};
    for (final entry in deltas.entries) {
      final latest = latestAmounts[entry.key];
      if (latest == null || entry.value == 0) {
        continue;
      }
      movements[entry.key] = latest + entry.value;
    }
    return movements;
  }
}

/// 支払済み化 1 件分の残高移動の入力。
///
/// 金額・日付はページ側が現在の状態（最新残高とその記録日）から解決して
/// 渡す。記録が無い口座は latest 系を null にする（その側は動かない）。
class AssetPaidBalanceMovementInput {
  final String liabilityAccountName;
  final double paymentAmount;
  final String? sourceAccountName;
  final double? liabilityLatestAmount;
  final String? liabilityLatestDateKey;
  final double? sourceLatestAmount;
  final String? sourceLatestDateKey;

  const AssetPaidBalanceMovementInput({
    required this.liabilityAccountName,
    required this.paymentAmount,
    this.sourceAccountName,
    this.liabilityLatestAmount,
    this.liabilityLatestDateKey,
    this.sourceLatestAmount,
    this.sourceLatestDateKey,
  });
}
