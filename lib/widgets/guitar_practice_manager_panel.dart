import 'dart:async';

import 'package:flutter/material.dart';

import '../services/guitar_practice_monitor_service.dart';

class GuitarPracticeLogInput {
  const GuitarPracticeLogInput({
    required this.durationMinutes,
    required this.bpm,
    required this.songTitle,
    required this.focusArea,
    required this.completedDrills,
    this.notes,
  });

  final int durationMinutes;
  final int bpm;
  final String songTitle;
  final String focusArea;
  final List<String> completedDrills;
  final String? notes;
}

class GuitarPracticeManagerPanel extends StatefulWidget {
  const GuitarPracticeManagerPanel({
    super.key,
    required this.sessions,
    required this.recordings,
    required this.goal,
    required this.isSaving,
    required this.onLogSession,
    required this.onDeleteSession,
    required this.onSaveGoal,
    this.onNavigateToTab,
    this.onOpenGuitarCourse,
    this.referenceNowUtc,
  });

  final List<GuitarPracticeSession> sessions;
  final List<Map<String, dynamic>> recordings;
  final GuitarPracticeGoal goal;
  final bool isSaving;
  final Future<bool> Function(GuitarPracticeLogInput input) onLogSession;
  final Future<void> Function(String sessionId) onDeleteSession;
  final Future<bool> Function(GuitarPracticeGoal goal) onSaveGoal;
  final void Function(int tabIndex)? onNavigateToTab;
  final VoidCallback? onOpenGuitarCourse;
  final DateTime? referenceNowUtc;

  @override
  State<GuitarPracticeManagerPanel> createState() =>
      _GuitarPracticeManagerPanelState();
}

class _GuitarPracticeManagerPanelState
    extends State<GuitarPracticeManagerPanel> {
  static const Map<String, String> _focusLabels = <String, String>{
    'metronome': 'メトロノーム基礎',
    'chord_change': 'コードチェンジ',
    'fingerpicking': 'フィンガーピッキング',
    'song_runthrough': '課題曲通し',
    'scale_fingering': 'スケール・運指',
    'recording_take': '録音仕上げ',
  };

  final TextEditingController _minutesController = TextEditingController(
    text: '15',
  );
  final TextEditingController _bpmController = TextEditingController(
    text: '80',
  );
  final TextEditingController _songController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  String _selectedFocusArea = 'metronome';
  final Set<String> _checkedDrillIds = <String>{};

  Timer? _practiceTimer;
  bool _isTimerRunning = false;
  int _timerSeconds = 0;

  @override
  void initState() {
    super.initState();
    _syncControllersFromGoal(widget.goal, initial: true);
  }

  @override
  void didUpdateWidget(covariant final GuitarPracticeManagerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.goal.currentSongTitle != widget.goal.currentSongTitle ||
        oldWidget.goal.targetBpm != widget.goal.targetBpm) {
      _syncControllersFromGoal(widget.goal, initial: false);
    }
  }

  void _syncControllersFromGoal(
    final GuitarPracticeGoal goal, {
    required final bool initial,
  }) {
    if (initial || _songController.text.trim().isEmpty) {
      _songController.text = goal.currentSongTitle;
    }
    if (initial) {
      _bpmController.text = goal.targetBpm.toString();
    }
  }

  @override
  void dispose() {
    _practiceTimer?.cancel();
    _minutesController.dispose();
    _bpmController.dispose();
    _songController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _toggleTimer() {
    if (_isTimerRunning) {
      _practiceTimer?.cancel();
      setState(() => _isTimerRunning = false);
      return;
    }
    _practiceTimer = Timer.periodic(const Duration(seconds: 1), (
      final Timer _,
    ) {
      if (!mounted) return;
      setState(() => _timerSeconds += 1);
    });
    setState(() => _isTimerRunning = true);
  }

  void _resetTimer() {
    _practiceTimer?.cancel();
    setState(() {
      _isTimerRunning = false;
      _timerSeconds = 0;
    });
  }

  void _applyTimerMinutes() {
    if (_timerSeconds <= 0) return;
    final int minutes = (_timerSeconds / 60).ceil().clamp(1, 600);
    setState(() {
      _minutesController.text = minutes.toString();
    });
  }

  String _formatTimer(final int totalSeconds) {
    final int mins = totalSeconds ~/ 60;
    final int secs = totalSeconds % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  Future<void> _submitPracticeSession() async {
    if (widget.isSaving) return;
    final int? parsedMins = int.tryParse(_minutesController.text.trim());
    final int durationMinutes = (parsedMins ?? widget.goal.dailyTargetMinutes)
        .clamp(1, 600);
    final int parsedBpm =
        (int.tryParse(_bpmController.text.trim()) ?? widget.goal.targetBpm)
            .clamp(30, 300);
    final String song = _songController.text.trim();
    final String rawNotes = _notesController.text.trim();

    final bool ok = await widget.onLogSession(
      GuitarPracticeLogInput(
        durationMinutes: durationMinutes,
        bpm: parsedBpm,
        songTitle: song,
        focusArea: _selectedFocusArea,
        completedDrills: _checkedDrillIds.toList(growable: false),
        notes: rawNotes.isEmpty ? null : rawNotes,
      ),
    );
    if (!mounted) return;
    if (ok) {
      _practiceTimer?.cancel();
      setState(() {
        _isTimerRunning = false;
        _timerSeconds = 0;
        _notesController.clear();
        _checkedDrillIds.clear();
      });
    }
  }

  Future<void> _openGoalDialog() async {
    final TextEditingController dailyCtrl = TextEditingController(
      text: widget.goal.dailyTargetMinutes.toString(),
    );
    final TextEditingController weeklyCtrl = TextEditingController(
      text: widget.goal.weeklyTargetDays.toString(),
    );
    final TextEditingController songCtrl = TextEditingController(
      text: widget.goal.currentSongTitle,
    );
    final TextEditingController bpmCtrl = TextEditingController(
      text: widget.goal.targetBpm.toString(),
    );

    final GuitarPracticeGoal? updated = await showDialog<GuitarPracticeGoal>(
      context: context,
      builder: (final BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF16213E),
          title: const Text(
            'ギター練習目標の設定',
            style: TextStyle(color: Colors.white),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: dailyCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: '1日の目標練習時間（分）',
                    labelStyle: TextStyle(color: Colors.white70),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: weeklyCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: '週間目標日数（1〜7日）',
                    labelStyle: TextStyle(color: Colors.white70),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: songCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: '現在の課題曲・練習テーマ',
                    labelStyle: TextStyle(color: Colors.white70),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: bpmCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: '目標テンポ (BPM)',
                    labelStyle: TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text(
                'キャンセル',
                style: TextStyle(color: Colors.white60),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                final int daily = (int.tryParse(dailyCtrl.text.trim()) ?? 15)
                    .clamp(1, 360);
                final int weekly = (int.tryParse(weeklyCtrl.text.trim()) ?? 5)
                    .clamp(1, 7);
                final int bpm = (int.tryParse(bpmCtrl.text.trim()) ?? 100)
                    .clamp(30, 300);
                Navigator.of(dialogContext).pop(
                  GuitarPracticeGoal(
                    dailyTargetMinutes: daily,
                    weeklyTargetDays: weekly,
                    currentSongTitle: songCtrl.text.trim(),
                    targetBpm: bpm,
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE94560),
                foregroundColor: Colors.white,
              ),
              child: const Text('目標を保存'),
            ),
          ],
        );
      },
    );

    dailyCtrl.dispose();
    weeklyCtrl.dispose();
    songCtrl.dispose();
    bpmCtrl.dispose();

    if (updated != null) {
      await widget.onSaveGoal(updated);
    }
  }

  @override
  Widget build(final BuildContext context) {
    final GuitarPracticeMonitorSummary summary =
        GuitarPracticeMonitorService.buildSummary(
          sessions: widget.sessions,
          recordings: widget.recordings,
          goal: widget.goal,
          referenceNowUtc: widget.referenceNowUtc,
        );
    final List<GuitarPracticeDrill> drills =
        GuitarPracticeMonitorService.defaultDailyDrills(widget.goal);
    final Color statusColor = switch (summary.status) {
      GuitarPracticeMonitorStatus.goalMet => const Color(0xFF22C55E),
      GuitarPracticeMonitorStatus.inProgress => const Color(0xFFF59E0B),
      GuitarPracticeMonitorStatus.notStartedToday => const Color(0xFFE94560),
    };
    final String statusLabel = switch (summary.status) {
      GuitarPracticeMonitorStatus.goalMet => '本日目標達成',
      GuitarPracticeMonitorStatus.inProgress => '本日進行中',
      GuitarPracticeMonitorStatus.notStartedToday => '本日未記録',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildMonitorCard(summary, statusColor, statusLabel),
        const SizedBox(height: 16),
        _buildPracticeTrackerCard(),
        const SizedBox(height: 16),
        _buildDrillsCard(drills),
        const SizedBox(height: 16),
        _buildRecentLogsCard(),
      ],
    );
  }

  Widget _buildMonitorCard(
    final GuitarPracticeMonitorSummary summary,
    final Color statusColor,
    final String statusLabel,
  ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF16213E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.track_changes, color: Color(0xFFE94560)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '今日のギター練習モニター',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: statusColor),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                onPressed: _openGoalDialog,
                tooltip: '目標設定を編集',
                icon: const Icon(Icons.tune, color: Colors.white70, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                '${summary.todayMinutes} / ${summary.dailyTargetMinutes} 分',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                '連続 ${summary.streakDays} 日 ・ 週間 ${summary.weeklyPracticedDays}/${summary.weeklyTargetDays} 日',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: summary.dailyProgressRatio,
              minHeight: 10,
              backgroundColor: Colors.white12,
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _metricBadge('累計練習', '${summary.totalPracticeMinutes}分'),
              _metricBadge('練習ログ', '${summary.totalPracticeSessions}回'),
              _metricBadge(
                '総録音/公開',
                '${summary.totalRecordings}/${summary.publicRecordings}本',
              ),
              _metricBadge('累計再生', '${summary.totalPlays}回'),
              _metricBadge('最終録音', summary.latestRecordedDateKey ?? '未録音'),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            summary.nextActionText,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          _buildWeekStrip(summary.last7Days),
        ],
      ),
    );
  }

  Widget _buildWeekStrip(final List<GuitarPracticeDayBucket> buckets) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: buckets
          .map((final GuitarPracticeDayBucket bucket) {
            final String md = bucket.dateKey.length >= 10
                ? bucket.dateKey.substring(5)
                : bucket.dateKey;
            final bool practiced =
                bucket.totalMinutes > 0 || bucket.recordingCount > 0;
            final Color dotColor = bucket.goalMet
                ? const Color(0xFF22C55E)
                : practiced
                ? const Color(0xFFF59E0B)
                : Colors.white12;
            return Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: dotColor.withValues(alpha: practiced ? 0.2 : 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: practiced ? dotColor : Colors.white12,
                  ),
                ),
                child: Column(
                  children: <Widget>[
                    Text(
                      md,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${bucket.totalMinutes}m',
                      style: TextStyle(
                        color: practiced ? Colors.white : Colors.white38,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            );
          })
          .toList(growable: false),
    );
  }

  Widget _buildPracticeTrackerCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF16213E),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Row(
            children: <Widget>[
              Icon(Icons.timer_outlined, color: Color(0xFFE94560)),
              SizedBox(width: 8),
              Text(
                '練習タイマー＆記録',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: <Widget>[
                Text(
                  _formatTimer(_timerSeconds),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: _toggleTimer,
                  tooltip: _isTimerRunning ? '一時停止' : 'タイマー開始',
                  icon: Icon(
                    _isTimerRunning ? Icons.pause_circle : Icons.play_circle,
                    color: const Color(0xFFE94560),
                    size: 32,
                  ),
                ),
                if (_timerSeconds > 0) ...<Widget>[
                  TextButton(
                    onPressed: _applyTimerMinutes,
                    child: const Text('分数を反映'),
                  ),
                  IconButton(
                    onPressed: _resetTimer,
                    tooltip: 'リセット',
                    icon: const Icon(Icons.restart_alt, color: Colors.white54),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <int>[5, 10, 15, 30]
                .map((final int mins) {
                  return ActionChip(
                    label: Text('$mins分'),
                    backgroundColor: const Color(0xFF0F172A),
                    labelStyle: const TextStyle(color: Colors.white70),
                    onPressed: () {
                      setState(() => _minutesController.text = mins.toString());
                    },
                  );
                })
                .toList(growable: false),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _focusLabels.entries
                .map((final MapEntry<String, String> entry) {
                  final bool selected = _selectedFocusArea == entry.key;
                  return ChoiceChip(
                    label: Text(entry.value),
                    selected: selected,
                    selectedColor: const Color(0xFFE94560),
                    backgroundColor: const Color(0xFF0F172A),
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : Colors.white70,
                      fontSize: 12,
                    ),
                    onSelected: (final bool _) {
                      setState(() => _selectedFocusArea = entry.key);
                    },
                  );
                })
                .toList(growable: false),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _minutesController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: '練習時間（分）',
                    labelStyle: TextStyle(color: Colors.white60),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _bpmController,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'BPM',
                    labelStyle: TextStyle(color: Colors.white60),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _songController,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              labelText: '練習曲・フレーズ',
              labelStyle: TextStyle(color: Colors.white60),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notesController,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              labelText: '振り返りメモ（任意）',
              labelStyle: TextStyle(color: Colors.white60),
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: widget.isSaving ? null : _submitPracticeSession,
              icon: widget.isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline),
              label: Text(widget.isSaving ? '保存中...' : '練習を記録'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE94560),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDrillsCard(final List<GuitarPracticeDrill> drills) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF16213E),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Row(
            children: <Widget>[
              Icon(Icons.playlist_add_check, color: Color(0xFFE94560)),
              SizedBox(width: 8),
              Text(
                '今日の練習推進メニュー',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...drills.map((final GuitarPracticeDrill drill) {
            final bool checked = _checkedDrillIds.contains(drill.id);
            return CheckboxListTile(
              value: checked,
              contentPadding: EdgeInsets.zero,
              activeColor: const Color(0xFF22C55E),
              checkColor: Colors.white,
              onChanged: (final bool? value) {
                setState(() {
                  if (value == true) {
                    _checkedDrillIds.add(drill.id);
                  } else {
                    _checkedDrillIds.remove(drill.id);
                  }
                });
              },
              title: Text(
                '${drill.title}（${drill.minutes}分）',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
              subtitle: Text(
                drill.description,
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            );
          }),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              if (widget.onNavigateToTab != null) ...<Widget>[
                OutlinedButton.icon(
                  onPressed: () => widget.onNavigateToTab!(2),
                  icon: const Icon(Icons.speed, size: 16),
                  label: const Text('テンポを開く'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white24),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => widget.onNavigateToTab!(0),
                  icon: const Icon(Icons.mic, size: 16),
                  label: const Text('録音を開く'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white24),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => widget.onNavigateToTab!(1),
                  icon: const Icon(Icons.grid_view, size: 16),
                  label: const Text('コード表'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white24),
                  ),
                ),
              ],
              if (widget.onOpenGuitarCourse != null)
                OutlinedButton.icon(
                  onPressed: widget.onOpenGuitarCourse,
                  icon: const Icon(Icons.school, size: 16),
                  label: const Text('14日間コース'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFFC107),
                    side: const BorderSide(color: Color(0xFFFFC107)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRecentLogsCard() {
    final List<GuitarPracticeSession> recent = widget.sessions.take(5).toList();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF16213E),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Row(
            children: <Widget>[
              Icon(Icons.history, color: Color(0xFFE94560)),
              SizedBox(width: 8),
              Text(
                '最近の練習ログ',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (recent.isEmpty)
            const Text(
              'まだ練習セッション記録がありません。上のフォームから今日の練習を記録しましょう。',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            )
          else
            ...recent.map((final GuitarPracticeSession session) {
              final String focusLabel =
                  _focusLabels[session.focusArea] ?? session.focusArea;
              final String songPart = session.songTitle.isNotEmpty
                  ? '・${session.songTitle}'
                  : '';
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${session.practicedOn}  ${session.durationMinutes}分 ($focusLabel$songPart)',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
                subtitle: Text(
                  'BPM ${session.bpm}${session.notes != null ? ' • ${session.notes}' : ''}',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
                trailing: IconButton(
                  onPressed: () => widget.onDeleteSession(session.id),
                  tooltip: '練習ログを削除',
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.white38,
                    size: 18,
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _metricBadge(final String label, final String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(color: Colors.white70, fontSize: 11),
      ),
    );
  }
}
