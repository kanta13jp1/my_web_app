import 'salary_spending_breakdown_service.dart';

/// 副業アプリ開発・株式投資の月次収支報告 (2026-12-27 ユーザー定義)。
///
/// 副業は「副業アプリ開発」と「株式投資」の2区分で定義する。
/// 既存の収支エントリ (カード明細・収支履歴・受取済み収入計画・給与明細
/// 由来の [SalarySpendingEntry] / [SalaryIncomeEntry]) を説明文キーワードで
/// 分類し、月ごとに収入・支出・収支 (収入−支出)・件数を集計する。
/// 新しい保存形式は作らない。分類できないエントリは含めない
/// (推測で副業収支に混ぜない)。
///
/// 株式の評価額増減は現金収支ではないため、証券評価額と前月比は
/// 収支とは別掲する。株式の購入代金そのものは資産の振替であり、
/// 支出として記録された場合も本報告では説明文分類の結果をそのまま
/// 示す (定義変更はしない)。
enum AssetSideBusinessSegment {
  appDevelopment('副業アプリ開発'),
  stockInvestment('株式投資');

  const AssetSideBusinessSegment(this.label);
  final String label;
}

class AssetSideBusinessMonth {
  final String monthKey;
  final double appIncome;
  final double appExpense;
  final int appCount;
  final double stockIncome;
  final double stockExpense;
  final int stockCount;

  /// 月末時点の証券評価額 (未追跡は null)。現金収支には含めない。
  final double? securitiesTotal;

  /// 証券評価額の前月比 (前月・当月とも追跡済みのときのみ)。
  final double? securitiesDelta;

  const AssetSideBusinessMonth({
    required this.monthKey,
    required this.appIncome,
    required this.appExpense,
    required this.appCount,
    required this.stockIncome,
    required this.stockExpense,
    required this.stockCount,
    this.securitiesTotal,
    this.securitiesDelta,
  });

  double get appNet => appIncome - appExpense;
  double get stockNet => stockIncome - stockExpense;
  double get totalIncome => appIncome + stockIncome;
  double get totalExpense => appExpense + stockExpense;
  double get totalNet => totalIncome - totalExpense;
  bool get hasRecord => appCount > 0 || stockCount > 0;
}

class AssetSideBusinessMonthlyReport {
  final int year;
  final List<AssetSideBusinessMonth> months;

  const AssetSideBusinessMonthlyReport({
    required this.year,
    required this.months,
  });

  double get appIncomeYearToDate =>
      months.fold(0, (sum, m) => sum + m.appIncome);
  double get appExpenseYearToDate =>
      months.fold(0, (sum, m) => sum + m.appExpense);
  double get appNetYearToDate => appIncomeYearToDate - appExpenseYearToDate;
  double get stockIncomeYearToDate =>
      months.fold(0, (sum, m) => sum + m.stockIncome);
  double get stockExpenseYearToDate =>
      months.fold(0, (sum, m) => sum + m.stockExpense);
  double get stockNetYearToDate =>
      stockIncomeYearToDate - stockExpenseYearToDate;
  double get totalNetYearToDate => appNetYearToDate + stockNetYearToDate;
  bool get hasAnyRecord => months.any((m) => m.hasRecord);
}

class AssetSideBusinessMonthlyReportService {
  const AssetSideBusinessMonthlyReportService();

  /// 株式投資に分類するキーワード (説明文・出所・カテゴリ本文)。
  static const List<String> stockKeywords = [
    '株式',
    '証券',
    'プチ株',
    '配当',
    '売却益',
    '譲渡益',
    'eスマート',
    'kabu',
  ];

  /// 副業アプリ開発に分類するキーワード。
  ///
  /// 収益 (KDP・Etsy・ストア等) と開発経費 (AI・開発ツール・
  /// インフラ) の両方を含む。生活費と判別できない汎用語は入れない。
  static const List<String> appKeywords = [
    '副業',
    'アプリ開発',
    'アプリ収益',
    'アプリ内課金',
    'kdp',
    'kindle',
    'etsy',
    '電子書籍',
    'adsense',
    'app store',
    'google play',
    'firebase',
    'supabase',
    'github',
    'claude',
    'chatgpt',
    'openai',
    'anthropic',
    'google ai',
    'antigravity',
    'ドメイン',
    'サーバー代',
  ];

  /// 説明文から区分を判定する。両方に当たる場合は株式を優先する
  /// (証券会社名等は一意性が高いため)。どちらにも当たらなければ null。
  static AssetSideBusinessSegment? classify(String text) {
    final lower = text.toLowerCase();
    if (stockKeywords.any(lower.contains)) {
      return AssetSideBusinessSegment.stockInvestment;
    }
    if (appKeywords.any(lower.contains)) {
      return AssetSideBusinessSegment.appDevelopment;
    }
    return null;
  }

  AssetSideBusinessMonthlyReport build({
    required List<SalarySpendingEntry> expenses,
    required List<SalaryIncomeEntry> incomes,
    required DateTime asOf,
    Map<String, double?> securitiesTotalByMonth = const {},
  }) {
    final appIncome = <String, double>{};
    final appExpense = <String, double>{};
    final appCount = <String, int>{};
    final stockIncome = <String, double>{};
    final stockExpense = <String, double>{};
    final stockCount = <String, int>{};

    void add(
      AssetSideBusinessSegment segment,
      String monthKey,
      double amount,
      bool isIncome,
    ) {
      if (!amount.isFinite || amount <= 0) return;
      if (segment == AssetSideBusinessSegment.appDevelopment) {
        final map = isIncome ? appIncome : appExpense;
        map[monthKey] = (map[monthKey] ?? 0) + amount;
        appCount[monthKey] = (appCount[monthKey] ?? 0) + 1;
      } else {
        final map = isIncome ? stockIncome : stockExpense;
        map[monthKey] = (map[monthKey] ?? 0) + amount;
        stockCount[monthKey] = (stockCount[monthKey] ?? 0) + 1;
      }
    }

    for (final entry in incomes) {
      if (entry.date.year != asOf.year) continue;
      final segment = classify(entry.description);
      if (segment == null) continue;
      add(segment, _monthKey(entry.date), entry.amount, true);
    }
    for (final entry in expenses) {
      if (entry.date.year != asOf.year) continue;
      final segment = classify(
        '${entry.description} ${entry.categoryDescription ?? ''}',
      );
      if (segment == null) continue;
      add(segment, _monthKey(entry.date), entry.amount, false);
    }

    final months = <AssetSideBusinessMonth>[];
    double? previousSecurities;
    for (var month = 1; month <= 12; month++) {
      final key = '${asOf.year}-${month.toString().padLeft(2, '0')}';
      final securities = securitiesTotalByMonth[key];
      months.add(
        AssetSideBusinessMonth(
          monthKey: key,
          appIncome: appIncome[key] ?? 0,
          appExpense: appExpense[key] ?? 0,
          appCount: appCount[key] ?? 0,
          stockIncome: stockIncome[key] ?? 0,
          stockExpense: stockExpense[key] ?? 0,
          stockCount: stockCount[key] ?? 0,
          securitiesTotal: securities,
          securitiesDelta: (securities == null || previousSecurities == null)
              ? null
              : securities - previousSecurities,
        ),
      );
      if (securities != null) previousSecurities = securities;
    }
    return AssetSideBusinessMonthlyReport(year: asOf.year, months: months);
  }

  /// Excel で開けるよう BOM 付き UTF-8 CSV。金額は数値のまま出す。
  String toCsv(AssetSideBusinessMonthlyReport report) {
    String num(double value) => value.round().toString();
    final rows = <List<String>>[
      ['副業月次収支報告', '${report.year}年', '副業=副業アプリ開発+株式投資'],
      [
        '月',
        '副業アプリ開発 収入(円)',
        '副業アプリ開発 支出(円)',
        '副業アプリ開発 収支(円)',
        '株式投資 収入(円)',
        '株式投資 支出(円)',
        '株式投資 収支(円)',
        '副業合計 収支(円)',
        '証券評価額(円・別掲)',
        '証券評価額 前月比(円・別掲)',
      ],
      for (final m in report.months)
        [
          m.monthKey,
          num(m.appIncome),
          num(m.appExpense),
          num(m.appNet),
          num(m.stockIncome),
          num(m.stockExpense),
          num(m.stockNet),
          num(m.totalNet),
          m.securitiesTotal == null ? '' : num(m.securitiesTotal!),
          m.securitiesDelta == null ? '' : num(m.securitiesDelta!),
        ],
      [
        '年初来合計',
        num(report.appIncomeYearToDate),
        num(report.appExpenseYearToDate),
        num(report.appNetYearToDate),
        num(report.stockIncomeYearToDate),
        num(report.stockExpenseYearToDate),
        num(report.stockNetYearToDate),
        num(report.totalNetYearToDate),
        '',
        '',
      ],
    ];
    return '\uFEFF${rows.map((r) => r.join(',')).join('\r\n')}\r\n';
  }

  static String _monthKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';
}
