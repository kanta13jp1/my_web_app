import 'package:flutter/material.dart';

import '../models/pillar_records_models.dart';
import '../services/pillar_records_service.dart';
import '../theme/design_tokens.dart';

/// 生活系柱の実施記録 (`/pillar-records`)。
///
/// 生活系8柱は外部指標が無く、実施の事実は本人の報告でしか発生しない。
/// この画面は `pillar_daily_records` を正本として、日ごとの項目別状態
/// (実施 / 未達 / 未報告) と柱別の集計を表示し、手入力・訂正もできる。
///
/// **未報告は「未報告」と明示する。** 未実施 (未達の報告あり) と未報告
/// (報告なし) を混同しないことがこの画面の前提。未報告の日を推測で
/// 達成扱いにすることはしない。
///
/// 個人の生活データを扱うため **ログイン済みユーザー限定**。
class PillarRecordsPage extends StatefulWidget {
  const PillarRecordsPage({super.key, this.service, this.nowProvider});

  /// データ供給 (テスト時に差し替え可能)。
  final PillarRecordsService? service;

  /// 現在時刻の差し替え (テスト用)。
  final DateTime Function()? nowProvider;

  @override
  State<PillarRecordsPage> createState() => _PillarRecordsPageState();
}

class _PillarRecordsPageState extends State<PillarRecordsPage> {
  /// 表示する過去日数 (今日を含む)。柱別の30日集計に合わせる。
  static const int _rangeDays = 30;

  late final PillarRecordsService _service;
  List<PillarDailyRecord> _records = const <PillarDailyRecord>[];
  bool _loading = true;
  String _error = '';
  late DateTime _selectedDate;

  DateTime _today() {
    final now = widget.nowProvider?.call() ?? DateTime.now();
    return pillarRecordDay(now);
  }

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? PillarRecordsService();
    _selectedDate = _today();
    if (_service.isSignedIn) {
      _reload();
    } else {
      _loading = false;
    }
  }

  Future<void> _reload() async {
    try {
      final today = _today();
      final records = await _service.fetchRecords(
        from: today.subtract(const Duration(days: _rangeDays - 1)),
        to: today,
      );
      if (!mounted) return;
      setState(() {
        _records = records;
        _loading = false;
        _error = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '実施記録の読み込みに失敗しました: $e';
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('保存に失敗しました: $e')));
    }
  }

  Map<String, PillarDailyRecord> get _selectedDayRecords {
    final key = pillarRecordDateKey(_selectedDate);
    return <String, PillarDailyRecord>{
      for (final record in _records)
        if (pillarRecordDateKey(record.recordDate) == key)
          record.itemKey: record,
    };
  }

  Map<String, PillarRecordStatus?> get _selectedDayStatus {
    return <String, PillarRecordStatus?>{
      for (final entry in _selectedDayRecords.entries)
        entry.key: entry.value.status,
    };
  }

  SmokingStreak get _smokingStreak {
    final byDate = <String, PillarRecordStatus?>{};
    for (final record in _records) {
      if (record.itemKey != 'no_smoking') continue;
      byDate[pillarRecordDateKey(record.recordDate)] = record.status;
    }
    return computeSmokingStreak(statusByDate: byDate, today: _today());
  }

  void _shiftDate(int deltaDays) {
    final today = _today();
    final next = _selectedDate.add(Duration(days: deltaDays));
    if (next.isAfter(today)) return;
    if (next.isBefore(today.subtract(const Duration(days: _rangeDays - 1)))) {
      return;
    }
    setState(() => _selectedDate = next);
  }

  Future<void> _editItem(PillarRecordItemDef item) async {
    final existing = _selectedDayRecords[item.key];
    final action = await showModalBottomSheet<_ItemAction>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(item.label),
                subtitle: Text('現在: ${_statusLabel(existing?.status)}'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.check_circle,
                  color: DesignTokens.green,
                ),
                title: const Text('実施として記録'),
                onTap: () => Navigator.of(sheetContext).pop(_ItemAction.done),
              ),
              ListTile(
                leading: const Icon(Icons.cancel, color: DesignTokens.orange),
                title: const Text('未達として記録'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(_ItemAction.notDone),
              ),
              if (existing != null)
                ListTile(
                  leading: const Icon(
                    Icons.undo,
                    color: DesignTokens.textSecondary,
                  ),
                  title: const Text('未報告に戻す'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_ItemAction.clear),
                ),
            ],
          ),
        );
      },
    );
    if (action == null) return;
    switch (action) {
      case _ItemAction.done:
        await _run(
          () => _service.upsertRecord(
            date: _selectedDate,
            item: item,
            status: PillarRecordStatus.done,
            detail: existing?.detail ?? const <String, dynamic>{},
            note: existing?.note,
          ),
        );
      case _ItemAction.notDone:
        await _run(
          () => _service.upsertRecord(
            date: _selectedDate,
            item: item,
            status: PillarRecordStatus.notDone,
            detail: existing?.detail ?? const <String, dynamic>{},
            note: existing?.note,
          ),
        );
      case _ItemAction.clear:
        await _run(
          () => _service.clearRecord(date: _selectedDate, itemKey: item.key),
        );
    }
  }

  static String _statusLabel(PillarRecordStatus? status) => switch (status) {
        PillarRecordStatus.done => '実施',
        PillarRecordStatus.notDone => '未達',
        null => '未報告',
      };

  static Color _statusColor(PillarRecordStatus? status) => switch (status) {
        PillarRecordStatus.done => DesignTokens.green,
        PillarRecordStatus.notDone => DesignTokens.orange,
        null => DesignTokens.textTertiary,
      };

  @override
  Widget build(BuildContext context) {
    final signedIn = _service.isSignedIn;
    return Scaffold(
      backgroundColor: DesignTokens.background,
      appBar: AppBar(
        backgroundColor: DesignTokens.background,
        foregroundColor: DesignTokens.textPrimary,
        elevation: 0,
        title: const Row(
          children: [
            Icon(
              Icons.fact_check_outlined,
              color: DesignTokens.orange,
              size: 20,
            ),
            SizedBox(width: DesignTokens.space8),
            Text('生活系柱の実施記録', style: TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
      ),
      body: !signedIn
          ? _buildSignedOut()
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : _error.isNotEmpty
                  ? _buildError()
                  : _buildContent(),
    );
  }

  Widget _buildSignedOut() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(DesignTokens.space24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline,
              color: DesignTokens.textTertiary,
              size: 40,
            ),
            SizedBox(height: DesignTokens.space12),
            Text(
              'この機能はログインが必要です',
              style: TextStyle(
                color: DesignTokens.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: DesignTokens.space8),
            Text(
              '実施記録は本人の生活データのため、ログインした本人だけが'
              '見られます。',
              textAlign: TextAlign.center,
              style: TextStyle(color: DesignTokens.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(DesignTokens.space24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: DesignTokens.red),
            ),
            const SizedBox(height: DesignTokens.space12),
            OutlinedButton(
              onPressed: () {
                setState(() => _loading = true);
                _reload();
              },
              child: const Text('再読み込み'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    final today = _today();
    final summaries7 = summarizePillars(
      records: _records,
      today: today,
      days: 7,
    );
    final summaries30 = summarizePillars(
      records: _records,
      today: today,
      days: _rangeDays,
    );
    final summary30ByPillar = <int, PillarPeriodSummary>{
      for (final s in summaries30) s.pillarNo: s,
    };
    return ListView(
      padding: const EdgeInsets.all(DesignTokens.space16),
      children: [
        _buildDateSelector(today),
        const SizedBox(height: DesignTokens.space12),
        ..._buildItemCards(),
        const SizedBox(height: DesignTokens.space24),
        const Text(
          '柱別の状況',
          style: TextStyle(
            color: DesignTokens.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: DesignTokens.space4),
        const Text(
          '未報告の日は実施日数に数えません (未達とは別に数えます)。',
          style: TextStyle(color: DesignTokens.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: DesignTokens.space8),
        for (final summary in summaries7)
          _buildPillarSummaryCard(summary, summary30ByPillar[summary.pillarNo]),
        const SizedBox(height: DesignTokens.space16),
        _buildSmokingStreakCard(),
      ],
    );
  }

  Widget _buildDateSelector(DateTime today) {
    const weekdays = <String>['月', '火', '水', '木', '金', '土', '日'];
    final date = _selectedDate;
    final label = '${date.month}月${date.day}日 (${weekdays[date.weekday - 1]})';
    final isToday = pillarRecordDateKey(date) == pillarRecordDateKey(today);
    return Row(
      children: [
        IconButton(
          onPressed: () => _shiftDate(-1),
          icon: const Icon(Icons.chevron_left),
          color: DesignTokens.textPrimary,
        ),
        Expanded(
          child: Text(
            isToday ? '$label · 今日' : label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: DesignTokens.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        IconButton(
          onPressed: isToday ? null : () => _shiftDate(1),
          icon: const Icon(Icons.chevron_right),
          color: DesignTokens.textPrimary,
        ),
        if (!isToday)
          TextButton(
            onPressed: () => setState(() => _selectedDate = today),
            child: const Text('今日'),
          ),
      ],
    );
  }

  List<Widget> _buildItemCards() {
    final records = _selectedDayRecords;
    return <Widget>[
      for (final item in kPillarRecordItems)
        Padding(
          padding: const EdgeInsets.only(bottom: DesignTokens.space8),
          child: _buildItemCard(item, records[item.key]),
        ),
    ];
  }

  Widget _buildItemCard(PillarRecordItemDef item, PillarDailyRecord? record) {
    final status = record?.status;
    final note = record?.note;
    return Card(
      color: DesignTokens.surface1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radiusMedium),
      ),
      child: ListTile(
        onTap: () => _editItem(item),
        title: Text(
          item.label,
          style: const TextStyle(
            color: DesignTokens.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.pillarNo == null
                  ? '横断記録'
                  : '第${item.pillarNo}柱 ${kLifePillarLabels[item.pillarNo] ?? ''}',
              style: const TextStyle(
                color: DesignTokens.textSecondary,
                fontSize: 12,
              ),
            ),
            if (note != null && note.isNotEmpty)
              Text(
                note,
                style: const TextStyle(
                  color: DesignTokens.textSecondary,
                  fontSize: 12,
                ),
              ),
          ],
        ),
        trailing: _buildStatusChip(status),
      ),
    );
  }

  Widget _buildStatusChip(PillarRecordStatus? status) {
    final color = _statusColor(status);
    return Chip(
      label: Text(
        _statusLabel(status),
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      backgroundColor: DesignTokens.surface3,
      side: BorderSide(color: color),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildPillarSummaryCard(
    PillarPeriodSummary summary7,
    PillarPeriodSummary? summary30,
  ) {
    final pillarNo = summary7.pillarNo;
    final todayStatus = pillarStatusFor(
      pillarNo: pillarNo,
      statusByItemKey: _selectedDayStatus,
    );
    return Card(
      color: DesignTokens.surface1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radiusMedium),
      ),
      child: ListTile(
        title: Text(
          '第$pillarNo柱 ${kLifePillarLabels[pillarNo] ?? ''}',
          style: const TextStyle(
            color: DesignTokens.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          '直近7日: 実施 ${summary7.doneDays}日 / 未達 ${summary7.notDoneDays}日 '
          '/ 未報告 ${summary7.unreportedDays}日'
          '${summary30 == null ? '' : '\n直近30日: 実施 ${summary30.doneDays}日 / 未達 ${summary30.notDoneDays}日 / 未報告 ${summary30.unreportedDays}日'}',
          style: const TextStyle(
            color: DesignTokens.textSecondary,
            fontSize: 12,
          ),
        ),
        trailing: _buildStatusChip(todayStatus),
      ),
    );
  }

  Widget _buildSmokingStreakCard() {
    final streak = _smokingStreak;
    final last = streak.lastReportedDate;
    return Card(
      color: DesignTokens.surface1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignTokens.radiusMedium),
      ),
      child: ListTile(
        leading: const Icon(Icons.smoke_free, color: DesignTokens.green),
        title: const Text(
          '禁煙の連続日数 (確定分のみ)',
          style: TextStyle(
            color: DesignTokens.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          last == null
              ? 'まだ報告がありません。未報告の日は連続日数に数えません。'
              : '${streak.days}日 (最終報告日 ${last.month}月${last.day}日時点)。'
                  '未報告の日は「吸った」扱いにも「吸わなかった」扱いにもしません。',
          style: const TextStyle(
            color: DesignTokens.textSecondary,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

enum _ItemAction { done, notDone, clear }
