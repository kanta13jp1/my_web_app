import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/task_mgmt.dart';
import '../services/task_mgmt_repository.dart';

/// Gantt chart for per-user task management (Issue #6947).
///
/// Renders the signed-in user's [TaskMgmtTask] rows as timeline bars,
/// grouped by their [TaskMgmtSprint] (the WBS grouping of the task
/// management feature: a sprint is the parent work package and its
/// tasks are the child rows), with tasks that belong to no sprint in a
/// trailing unassigned group. A task's period is linked to the stored
/// data: the bar starts on the sprint's `starts_on` when the task is
/// assigned to a sprint that has one, and otherwise on the task's
/// `created_at`; the bar ends on the task's `due_date`, falling back to
/// the sprint's `ends_on` and finally to the start day itself. Progress
/// is linked to the task's status: a completed task (or a task in a
/// status marked `isDone`) is 100%, and any other status contributes
/// its column position as a share of the board's statuses, mirroring
/// how far the card has travelled across the Kanban board (#6946).
/// Each sprint group header shows the sprint period and the share of
/// its tasks that are completed, so group progress moves as tasks are
/// completed on the board. This page is read-only: it never writes
/// through the repository, and it does not read or write the public
/// WBS (`wbs_tasks`) data, its sync, or its notifications. All reads go
/// through the repository, so the per-user scoping and owner-only RLS
/// of #6945 apply unchanged.
class TaskGanttPage extends StatefulWidget {
  const TaskGanttPage({
    super.key,
    this.repository,
    this.userId,
  });

  /// Persistence layer. Defaults to [SupabaseTaskMgmtRepository].
  final TaskMgmtRepository? repository;

  /// Owner of the chart. Defaults to the signed-in user's id.
  final String? userId;

  @override
  State<TaskGanttPage> createState() => _TaskGanttPageState();
}

class _TaskGanttPageState extends State<TaskGanttPage> {
  late final TaskMgmtRepository _repository;
  late final String? _userId;

  List<TaskMgmtStatus> _statuses = const <TaskMgmtStatus>[];
  List<TaskMgmtTask> _tasks = const <TaskMgmtTask>[];
  List<TaskMgmtSprint> _sprints = const <TaskMgmtSprint>[];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? SupabaseTaskMgmtRepository();
    _userId = widget.userId ?? Supabase.instance.client.auth.currentUser?.id;
    _loadChart();
  }

  Future<void> _loadChart() async {
    final userId = _userId;
    if (userId == null || userId.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = null;
        _statuses = const <TaskMgmtStatus>[];
        _tasks = const <TaskMgmtTask>[];
        _sprints = const <TaskMgmtSprint>[];
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final statuses = await _repository.fetchStatusesByUser(userId: userId);
      final tasks = await _repository.fetchTasksByUser(userId: userId);
      final sprints = await _repository.fetchSprintsByUser(userId: userId);
      if (!mounted) return;
      setState(() {
        _statuses = statuses;
        _tasks = tasks;
        _sprints = sprints;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'タスクの読み込みに失敗しました';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('タスク管理ガント'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '再読み込み',
            onPressed: _isLoading ? null : _loadChart,
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    final userId = _userId;
    if (userId == null || userId.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('ガントを表示するにはログインが必要です'),
        ),
      );
    }
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_errorMessage!),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _loadChart,
              child: const Text('再試行'),
            ),
          ],
        ),
      );
    }
    if (_tasks.isEmpty && _sprints.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('タスクがありません'),
        ),
      );
    }

    final groups = buildTaskGanttGroups(
      tasks: _tasks,
      statuses: _statuses,
      sprints: _sprints,
    );
    final entries = <TaskGanttEntry>[
      for (final group in groups) ...group.entries,
    ];
    final range = computeTaskGanttRange(entries);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (range != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              '対象期間: ${_formatDate(range.start)} 〜 '
              '${_formatDate(range.end)}',
            ),
          ),
        for (final group in groups) ...[
          _GanttGroupHeader(group: group),
          if (group.entries.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text('割り当てられたタスクがありません'),
            )
          else
            for (final entry in group.entries)
              _GanttRow(entry: entry, range: range),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

/// One Gantt bar: a task plus the period and progress derived from its
/// stored fields (see [TaskGanttPage] for the derivation rules).
class TaskGanttEntry {
  const TaskGanttEntry({
    required this.task,
    required this.status,
    required this.sprint,
    required this.start,
    required this.end,
    required this.progress,
  });

  final TaskMgmtTask task;
  final TaskMgmtStatus? status;
  final TaskMgmtSprint? sprint;

  /// First day of the bar (date only).
  final DateTime start;

  /// Last day of the bar (date only, never before [start]).
  final DateTime end;

  /// Completion share in the range 0.0–1.0.
  final double progress;

  bool get isCompleted => task.isCompleted || (status?.isDone ?? false);

  int get durationDays => end.difference(start).inDays + 1;

  int get progressPercent => (progress * 100).round();
}

/// A WBS group on the chart: one sprint (or the unassigned bucket when
/// [sprint] is null) and the Gantt entries of its tasks.
class TaskGanttGroup {
  const TaskGanttGroup({
    required this.sprint,
    required this.entries,
  });

  final TaskMgmtSprint? sprint;
  final List<TaskGanttEntry> entries;

  int get completedCount => entries.where((e) => e.isCompleted).length;

  /// Share of the group's tasks that are completed (0 when empty).
  double get progress => entries.isEmpty ? 0 : completedCount / entries.length;

  int get progressPercent => (progress * 100).round();
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

/// Builds the Gantt entry for one task, resolving its status and
/// sprint from the user's own rows.
TaskGanttEntry buildTaskGanttEntry({
  required TaskMgmtTask task,
  required List<TaskMgmtStatus> statuses,
  required List<TaskMgmtSprint> sprints,
}) {
  TaskMgmtStatus? status;
  for (final candidate in statuses) {
    if (candidate.id == task.statusId) {
      status = candidate;
      break;
    }
  }
  TaskMgmtSprint? sprint;
  for (final candidate in sprints) {
    if (candidate.id == task.sprintId) {
      sprint = candidate;
      break;
    }
  }

  final start = _dateOnly(sprint?.startsOn ?? task.createdAt);
  var end = _dateOnly(task.dueDate ?? sprint?.endsOn ?? start);
  if (end.isBefore(start)) {
    end = start;
  }

  double progress;
  if (task.isCompleted || (status?.isDone ?? false)) {
    progress = 1;
  } else if (status == null || statuses.isEmpty) {
    progress = 0;
  } else {
    final ordered = statuses.toList()
      ..sort((a, b) {
        final byPosition = a.position.compareTo(b.position);
        return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
      });
    final index = ordered.indexWhere((candidate) => candidate.id == status?.id);
    progress = index <= 0 ? 0 : index / ordered.length;
  }

  return TaskGanttEntry(
    task: task,
    status: status,
    sprint: sprint,
    start: start,
    end: end,
    progress: progress,
  );
}

/// Groups tasks into WBS groups: one per sprint (in sprint order,
/// including sprints with no tasks yet) plus a trailing group for
/// tasks assigned to no sprint, when any exist.
List<TaskGanttGroup> buildTaskGanttGroups({
  required List<TaskMgmtTask> tasks,
  required List<TaskMgmtStatus> statuses,
  required List<TaskMgmtSprint> sprints,
}) {
  List<TaskGanttEntry> entriesFor(String? sprintId) {
    final entries = tasks
        .where((task) => task.sprintId == sprintId)
        .map(
          (task) => buildTaskGanttEntry(
            task: task,
            statuses: statuses,
            sprints: sprints,
          ),
        )
        .toList()
      ..sort((a, b) {
        final byStart = a.start.compareTo(b.start);
        if (byStart != 0) return byStart;
        final byPosition = a.task.position.compareTo(b.task.position);
        return byPosition != 0 ? byPosition : a.task.id.compareTo(b.task.id);
      });
    return entries;
  }

  final orderedSprints = sprints.toList()
    ..sort((a, b) {
      final aStart = a.startsOn;
      final bStart = b.startsOn;
      if (aStart == null && bStart != null) return 1;
      if (aStart != null && bStart == null) return -1;
      if (aStart != null && bStart != null) {
        final byStart = aStart.compareTo(bStart);
        if (byStart != 0) return byStart;
      }
      return a.id.compareTo(b.id);
    });

  final groups = <TaskGanttGroup>[
    for (final sprint in orderedSprints)
      TaskGanttGroup(sprint: sprint, entries: entriesFor(sprint.id)),
  ];
  final knownSprintIds = sprints.map((sprint) => sprint.id).toSet();
  final unassigned = tasks
      .where(
        (task) =>
            task.sprintId == null || !knownSprintIds.contains(task.sprintId),
      )
      .map(
        (task) => buildTaskGanttEntry(
          task: task,
          statuses: statuses,
          sprints: sprints,
        ),
      )
      .toList()
    ..sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      if (byStart != 0) return byStart;
      final byPosition = a.task.position.compareTo(b.task.position);
      return byPosition != 0 ? byPosition : a.task.id.compareTo(b.task.id);
    });
  if (unassigned.isNotEmpty) {
    groups.add(TaskGanttGroup(sprint: null, entries: unassigned));
  }
  return groups;
}

/// The overall period covered by [entries], or null when there are
/// no entries.
({DateTime start, DateTime end})? computeTaskGanttRange(
  List<TaskGanttEntry> entries,
) {
  if (entries.isEmpty) {
    return null;
  }
  var start = entries.first.start;
  var end = entries.first.end;
  for (final entry in entries) {
    if (entry.start.isBefore(start)) start = entry.start;
    if (entry.end.isAfter(end)) end = entry.end;
  }
  return (start: start, end: end);
}

String _formatDate(DateTime value) => DateFormat('yyyy/MM/dd').format(value);

String _periodLabel(DateTime start, DateTime end) =>
    '期間: ${_formatDate(start)} 〜 ${_formatDate(end)}';

Color _statusColor(String hex) {
  var value = hex.trim().replaceFirst('#', '');
  if (value.length == 6) {
    value = 'FF$value';
  }
  final parsed = int.tryParse(value, radix: 16);
  return parsed == null ? Colors.grey : Color(parsed);
}

class _GanttGroupHeader extends StatelessWidget {
  const _GanttGroupHeader({required this.group});

  final TaskGanttGroup group;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sprint = group.sprint;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            sprint?.name ?? 'スプリント未割り当て',
            style: theme.textTheme.titleMedium,
          ),
          if (sprint != null &&
              (sprint.startsOn != null || sprint.endsOn != null))
            Text(
              _periodLabel(
                sprint.startsOn ?? sprint.endsOn!,
                sprint.endsOn ?? sprint.startsOn!,
              ),
              style: theme.textTheme.bodySmall,
            ),
          Text(
            'タスク: ${group.entries.length}件'
            '（完了 ${group.completedCount}件）',
            style: theme.textTheme.bodySmall,
          ),
          Text(
            '進捗: ${group.progressPercent}%',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _GanttRow extends StatelessWidget {
  const _GanttRow({required this.entry, required this.range});

  final TaskGanttEntry entry;
  final ({DateTime start, DateTime end})? range;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = entry.status;
    final barColor = _statusColor(status?.color ?? '#6B7280');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 180,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.task.title,
                    style: theme.textTheme.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    status?.name ?? '未分類',
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    _periodLabel(entry.start, entry.end),
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    '進捗: ${entry.progressPercent}%',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _GanttBar(entry: entry, range: range, color: barColor),
            ),
          ],
        ),
      ),
    );
  }
}

class _GanttBar extends StatelessWidget {
  const _GanttBar({
    required this.entry,
    required this.range,
    required this.color,
  });

  final TaskGanttEntry entry;
  final ({DateTime start, DateTime end})? range;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final range = this.range;
    if (range == null) {
      return const SizedBox(height: 24);
    }
    final totalDays = range.end.difference(range.start).inDays + 1;
    final startOffsetDays = entry.start.difference(range.start).inDays;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final left = startOffsetDays / totalDays * width;
        final barWidth = entry.durationDays / totalDays * width;
        return SizedBox(
          height: 24,
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
              Positioned(
                left: left,
                top: 2,
                child: Container(
                  width: barWidth < 8 ? 8 : barWidth,
                  height: 20,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: entry.progress.clamp(0, 1),
                      child: Container(
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
