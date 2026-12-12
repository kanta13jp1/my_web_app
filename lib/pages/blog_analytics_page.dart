import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/blog_engagement_service.dart';
import '../widgets/blog_reading_theme.dart';

/// 公式ブログの解析ダッシュボード（管理者のみ）。
///
/// 閲覧は IP ハッシュ×JST 日でユニーク化した数。集計は DB の管理者専用関数
/// `blog_analytics_posts` / `blog_analytics_daily` が返す。
class BlogAnalyticsPage extends StatefulWidget {
  final BlogEngagementService? service;
  final Future<bool> Function()? isAdminLoader;
  final Future<List<BlogAnalyticsPostRow>> Function(int days)? postsLoader;
  final Future<List<BlogAnalyticsDay>> Function(int days)? dailyLoader;

  const BlogAnalyticsPage({
    super.key,
    this.service,
    this.isAdminLoader,
    this.postsLoader,
    this.dailyLoader,
  });

  @override
  State<BlogAnalyticsPage> createState() => _BlogAnalyticsPageState();
}

enum _SortKey { views, likes, comments, bookmarks, shares, ctaRate }

class _BlogAnalyticsPageState extends State<BlogAnalyticsPage> {
  late final BlogEngagementService _service =
      widget.service ?? BlogEngagementService();
  int _days = 7;
  bool _loading = true;
  bool _allowed = false;
  String? _error;
  List<BlogAnalyticsPostRow> _posts = const [];
  List<BlogAnalyticsDay> _daily = const [];
  List<BlogAnalyticsDay> _previous = const [];
  _SortKey _sort = _SortKey.views;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final allowed =
          await (widget.isAdminLoader ?? _service.fetchIsAdmin).call();
      if (!allowed) {
        if (mounted) {
          setState(() {
            _allowed = false;
            _loading = false;
          });
        }
        return;
      }
      final postsLoader = widget.postsLoader ?? _service.fetchAnalyticsPosts;
      final dailyLoader = widget.dailyLoader ?? _service.fetchAnalyticsDaily;
      final results = await Future.wait([
        postsLoader(_days),
        dailyLoader(_days * 2),
      ]);
      final daily = results[1] as List<BlogAnalyticsDay>;
      final split = daily.length > _days ? daily.length - _days : 0;
      if (!mounted) return;
      setState(() {
        _allowed = true;
        _posts = results[0] as List<BlogAnalyticsPostRow>;
        _previous = daily.sublist(0, split);
        _daily = daily.sublist(split);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '解析データを読み込めませんでした: $e';
          _loading = false;
        });
      }
    }
  }

  int _sum(List<BlogAnalyticsDay> days, int Function(BlogAnalyticsDay) f) =>
      days.fold(0, (acc, d) => acc + f(d));

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final gutter = BlogReadingTheme.gutter(width);
    return Scaffold(
      backgroundColor: BlogReadingTheme.background,
      appBar: BlogTopBar(
        showBack: true,
        contentMaxWidth: 1080,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, size: 20),
            color: BlogReadingTheme.sub,
            tooltip: '更新',
            onPressed: _load,
          ),
        ],
      ),
      body: _buildBody(gutter, width < 600),
    );
  }

  Widget _buildBody(double gutter, bool compact) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: BlogReadingTheme.accent),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            style: const TextStyle(color: Color(0xFFB91C1C)),
          ),
        ),
      );
    }
    if (!_allowed) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'ブログ解析は管理者のみ利用できます',
            style: TextStyle(color: BlogReadingTheme.sub, fontSize: 15),
          ),
        ),
      );
    }

    final views = _sum(_daily, (d) => d.views);
    final ctaClicks = _sum(_daily, (d) => d.ctaClicks);
    final kpis = <_Kpi>[
      _Kpi('閲覧（ユニーク/日）', views, _sum(_previous, (d) => d.views)),
      _Kpi(
        'いいね',
        _sum(_daily, (d) => d.likes),
        _sum(_previous, (d) => d.likes),
      ),
      _Kpi(
        'コメント',
        _sum(_daily, (d) => d.comments),
        _sum(_previous, (d) => d.comments),
      ),
      _Kpi(
        '保存',
        _sum(_daily, (d) => d.bookmarks),
        _sum(_previous, (d) => d.bookmarks),
      ),
      _Kpi(
        'シェア',
        _sum(_daily, (d) => d.shares),
        _sum(_previous, (d) => d.shares),
      ),
      _Kpi('CTAクリック', ctaClicks, _sum(_previous, (d) => d.ctaClicks)),
    ];

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(gutter, 24, gutter, 48),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'ブログ解析',
                      style: TextStyle(
                        fontSize: compact ? 22 : 26,
                        fontWeight: FontWeight.w800,
                        color: BlogReadingTheme.ink,
                      ),
                    ),
                  ),
                  SegmentedButton<int>(
                    key: const Key('blog_analytics_period'),
                    segments: const [
                      ButtonSegment(value: 7, label: Text('7日')),
                      ButtonSegment(value: 30, label: Text('30日')),
                      ButtonSegment(value: 90, label: Text('90日')),
                    ],
                    selected: {_days},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) {
                      setState(() => _days = v.first);
                      _load();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '公式ブログ（自社公開）の数値・日付は日本時間。閲覧は同じ人の同じ日の重複を1件として数えます。'
                'CTAクリック率は ${views == 0 ? '-' : '${(ctaClicks * 100 / views).toStringAsFixed(1)}%'}。',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: BlogReadingTheme.mute,
                  height: 1.7,
                ),
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, c) {
                  final columns = c.maxWidth >= 900
                      ? 6
                      : c.maxWidth >= 560
                          ? 3
                          : 2;
                  final tileWidth = (c.maxWidth - (columns - 1) * 12) / columns;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final k in kpis)
                        SizedBox(
                          width: tileWidth,
                          child: _KpiTile(kpi: k),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              _DailyBars(days: _daily),
              const SizedBox(height: 24),
              _buildPostTable(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPostTable() {
    final rows = List<BlogAnalyticsPostRow>.of(_posts);
    int key(BlogAnalyticsPostRow r) => switch (_sort) {
          _SortKey.views => r.views,
          _SortKey.likes => r.likes,
          _SortKey.comments => r.comments,
          _SortKey.bookmarks => r.bookmarks,
          _SortKey.shares => r.shares,
          _SortKey.ctaRate => (r.ctaRate * 10000).round(),
        };
    rows.sort((a, b) => key(b).compareTo(key(a)));
    DataColumn col(String label, _SortKey k) => DataColumn(
          numeric: true,
          label: Text(label),
          onSort: (_, __) => setState(() => _sort = k),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '記事別',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: BlogReadingTheme.ink,
          ),
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            sortColumnIndex: _sort.index + 1,
            sortAscending: false,
            headingTextStyle: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: BlogReadingTheme.sub,
            ),
            dataTextStyle: const TextStyle(
              fontSize: 13,
              color: BlogReadingTheme.ink,
            ),
            columns: [
              const DataColumn(label: Text('記事')),
              col('閲覧', _SortKey.views),
              col('いいね', _SortKey.likes),
              col('コメント', _SortKey.comments),
              col('保存', _SortKey.bookmarks),
              col('シェア', _SortKey.shares),
              col('CTA率', _SortKey.ctaRate),
              const DataColumn(label: Text('主な流入元')),
            ],
            rows: [
              for (final r in rows)
                DataRow(
                  cells: [
                    DataCell(
                      SizedBox(
                        width: 320,
                        child: Text(
                          r.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      onTap: () => Navigator.pushNamed(
                        context,
                        '/blog/post',
                        arguments: {'id': r.postId},
                      ),
                    ),
                    DataCell(Text('${r.views}')),
                    DataCell(Text('${r.likes}')),
                    DataCell(Text('${r.comments}')),
                    DataCell(Text('${r.bookmarks}')),
                    DataCell(Text('${r.shares}')),
                    DataCell(
                      Text(
                        r.views == 0
                            ? '-'
                            : '${(r.ctaRate * 100).toStringAsFixed(1)}%',
                      ),
                    ),
                    DataCell(
                      Text(r.topReferrer.isEmpty ? '直接/不明' : r.topReferrer),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Kpi {
  final String label;
  final int value;
  final int previous;
  const _Kpi(this.label, this.value, this.previous);

  String get delta {
    if (previous == 0) return value == 0 ? '前期間と同じ' : '前期間 0';
    final pct = (value - previous) * 100 / previous;
    final sign = pct >= 0 ? '+' : '';
    return '$sign${pct.toStringAsFixed(0)}% 前期間比';
  }
}

class _KpiTile extends StatelessWidget {
  final _Kpi kpi;
  const _KpiTile({required this.kpi});

  @override
  Widget build(BuildContext context) {
    final up = kpi.value >= kpi.previous;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: BlogReadingTheme.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            kpi.label,
            style: const TextStyle(fontSize: 12, color: BlogReadingTheme.mute),
          ),
          const SizedBox(height: 4),
          Text(
            NumberFormat.decimalPattern('ja').format(kpi.value),
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: BlogReadingTheme.ink,
            ),
          ),
          Text(
            kpi.delta,
            style: TextStyle(
              fontSize: 11.5,
              color: up ? const Color(0xFF15803D) : const Color(0xFFB91C1C),
            ),
          ),
        ],
      ),
    );
  }
}

/// 日別の閲覧数バー（JST）。
class _DailyBars extends StatelessWidget {
  final List<BlogAnalyticsDay> days;
  const _DailyBars({required this.days});

  @override
  Widget build(BuildContext context) {
    final maxViews = days.fold<int>(1, (m, d) => d.views > m ? d.views : m);
    final labelEvery = days.length <= 10 ? 1 : (days.length / 7).ceil();
    return Container(
      height: 180,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      decoration: BoxDecoration(
        border: Border.all(color: BlogReadingTheme.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '日別の閲覧',
            style: TextStyle(fontSize: 12, color: BlogReadingTheme.mute),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < days.length; i++)
                  Expanded(
                    child: Tooltip(
                      message:
                          '${DateFormat('M/d').format(days[i].day)} 閲覧 ${days[i].views}',
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Flexible(
                            child: FractionallySizedBox(
                              heightFactor: days[i].views / maxViews,
                              child: Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF818CF8),
                                  borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            height: 14,
                            child: i % labelEvery == 0
                                ? FittedBox(
                                    child: Text(
                                      DateFormat('M/d').format(days[i].day),
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: BlogReadingTheme.mute,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
