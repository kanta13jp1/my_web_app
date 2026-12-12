/// 資産記録時の残高減少を「使途不明金」支出として自動記録するかの判定ルール。
/// asset_management_page から切り出した pure logic (UI / Supabase 非依存)。
class AssetUnknownExpenseRuleService {
  const AssetUnknownExpenseRuleService._();

  /// 与信（あと払い）取引を示す語。プリペイド系ブランドと同名でも、
  /// これらが付く口座は残高悪化＝借入であり支出の自動記録対象にしない。
  static const List<String> postPayKeywords = <String>[
    '翌月払い',
    '翌月ばらい',
    'あと払い',
    '後払い',
    'あとばらい',
    'スマート払い',
    'リボ',
    '分割払い',
    'deferred',
    'postpay',
    'post pay',
  ];

  /// 現金系タイプ。マイナス残高(立替・前借り等)でも減少分を支出として扱う。
  static bool isCashLikeType(String assetType) {
    final key = assetType.toLowerCase();
    return key.contains('現金') || key.contains('cash');
  }

  /// プリペイド/電子マネー/QR決済の残高タイプ。ファミペイのように
  /// 残高がマイナス(あと払い・チャージ不足)へさらに進む=支出なので、
  /// 現金系と同様にマイナス圏の減少も自動記録の対象にする。
  /// ただしカード/ローン等の負債名は除外(残高悪化=借入で、カード請求側と
  /// 二重計上になるため)。
  static bool isPrepaidLikeType(String assetType) {
    final key = assetType.toLowerCase();
    if (key.contains('カード') ||
        key.contains('card') ||
        key.contains('ローン') ||
        key.contains('loan') ||
        key.contains('クレジット') ||
        key.contains('credit')) {
      return false;
    }
    // 同じブランド名でも「翌月払い」「あと払い」等は与信取引であり、
    // 残高悪化=借入。カード明細側と二重計上になるため除外する。
    for (final postPay in postPayKeywords) {
      if (key.contains(postPay)) {
        return false;
      }
    }
    const keywords = <String>[
      'ファミペイ',
      'famipay',
      'paypay',
      'ペイペイ',
      'aupay',
      'au pay',
      '楽天ペイ',
      'rakuten pay',
      'd払い',
      'linepay',
      'line pay',
      'ラインペイ',
      'メルペイ',
      'merpay',
      'suica',
      'スイカ',
      'pasmo',
      'パスモ',
      'icoca',
      'nanaco',
      'ナナコ',
      'waon',
      'ワオン',
      'edy',
      'エディ',
      '電子マネー',
      'プリペイド',
      'prepaid',
      'スマホ決済',
    ];
    for (final keyword in keywords) {
      if (key.contains(keyword)) {
        return true;
      }
    }
    return false;
  }

  /// 投資系タイプ。減少が評価損か出金か区別できないため自動記録の対象外。
  static bool isInvestmentLikeType(String assetType) {
    final key = assetType.toLowerCase();
    return key.contains('証券') ||
        key.contains('株') ||
        key.contains('投資') ||
        key.contains('nisa') ||
        key.contains('securities') ||
        key.contains('stock') ||
        key.contains('crypto') ||
        key.contains('coincheck') ||
        key.contains('bitflyer');
  }

  /// 支払済みの支払いのうち、支払元が [accountName] に一致するものの合計額。
  ///
  /// 残高減少が「この口座から支払った負債の返済」で説明できる額を数える。
  /// 呼び出し側は支払済み行だけを [paidPayments] に渡す（支払元名は計画
  /// サービスが口座 ID から解決した名前）。名前の前後空白は無視する。
  static double sumPaidPaymentsFromAccount({
    required String accountName,
    required Iterable<({String? sourceAccountName, double amount})>
        paidPayments,
  }) {
    final target = accountName.trim();
    if (target.isEmpty) {
      return 0;
    }
    var total = 0.0;
    for (final payment in paidPayments) {
      if (payment.amount > 0 && payment.sourceAccountName?.trim() == target) {
        total += payment.amount;
      }
    }
    return total;
  }

  /// 記録済みの支出・振替のうち、入出金元が [accountName] に一致するものの
  /// 合計額。
  ///
  /// 残高減少が「家計簿に記録済みの支出や、他口座への振替・ATM 出金」で
  /// 説明できる額を数える。呼び出し側は対象期間（前回記録日より後・今回
  /// 記録日まで）の支出・振替フローだけを [recordedOutflows] に渡す
  /// （名前の照合規則は [sumPaidPaymentsFromAccount] と同じ）。
  static double sumRecordedOutflowsFromAccount({
    required String accountName,
    required Iterable<({String? sourceAccountName, double amount})>
        recordedOutflows,
  }) {
    final target = accountName.trim();
    if (target.isEmpty) {
      return 0;
    }
    var total = 0.0;
    for (final flow in recordedOutflows) {
      if (flow.amount > 0 && flow.sourceAccountName?.trim() == target) {
        total += flow.amount;
      }
    }
    return total;
  }

  /// 支払済みの返済と記録済みの支出・振替で説明できる分を差し引いた
  /// 「未説明の減少額」。
  ///
  /// 残高減少のうち [explainedByPaidPayments] は負債側で既に計上された
  /// 返済、[explainedByRecordedFlows] は家計簿に記録済みの支出・振替であり、
  /// どちらも支出として自動記録すると二重計上になる。負にはならない。
  static double unexplainedDropAmount({
    required double previousAmount,
    required double currentAmount,
    double explainedByPaidPayments = 0,
    double explainedByRecordedFlows = 0,
  }) {
    final drop = previousAmount -
        currentAmount -
        explainedByPaidPayments -
        explainedByRecordedFlows;
    return drop > 0 ? drop : 0;
  }

  /// 自動記録の条件:
  /// - 未説明の減少幅が 1 円以上
  /// - 投資系タイプは対象外
  /// - 負債マスタで返済管理されている口座は対象外
  /// - 残高がマイナス圏 (previousAmount <= 0) のときは現金系・プリペイド系
  ///   (ファミペイ等の電子マネー残高) のみ対象。負の値で記録する負債系
  ///   タイプの残高悪化を使途不明金と誤認しないため。
  ///
  /// [isManagedLiability] は、その口座が負債マスタ（返済スケジュールを持つ
  /// 債務）として管理されているかどうか。名前がプリペイド系ブランドでも、
  /// 実体が与信取引（例: FamiPay翌月払い）の場合はこちらで除外する。
  /// 残高悪化は借入であり、実際の購入はカード明細側から取り込まれるため、
  /// 支出として自動記録すると二重計上になる。
  ///
  /// [explainedByPaidPayments] は、この口座を支払元とする支払済みの返済で
  /// 説明できる減少額（[sumPaidPaymentsFromAccount] で集計）。減少が返済で
  /// 全て説明できる場合は自動記録せず、一部だけ説明できる場合は未説明分
  /// のみが記録対象になる（記録額は [unexplainedDropAmount] で算出する）。
  ///
  /// [explainedByRecordedFlows] は、この口座を入出金元とする記録済みの
  /// 支出・振替で説明できる減少額（[sumRecordedOutflowsFromAccount] で
  /// 集計）。返済と同じく、減少が記録済み流出で全て説明できる場合は
  /// 自動記録せず、一部だけ説明できる場合は未説明分のみが記録対象になる。
  static bool shouldAutoRecordFromAssetDrop({
    required String assetType,
    required double previousAmount,
    required double currentAmount,
    bool isManagedLiability = false,
    double explainedByPaidPayments = 0,
    double explainedByRecordedFlows = 0,
  }) {
    final drop = unexplainedDropAmount(
      previousAmount: previousAmount,
      currentAmount: currentAmount,
      explainedByPaidPayments: explainedByPaidPayments,
      explainedByRecordedFlows: explainedByRecordedFlows,
    );
    if (drop < 1) {
      return false;
    }
    if (isManagedLiability) {
      return false;
    }
    if (previousAmount <= 0 &&
        !isCashLikeType(assetType) &&
        !isPrepaidLikeType(assetType)) {
      return false;
    }
    if (isInvestmentLikeType(assetType)) {
      return false;
    }
    return true;
  }
}
