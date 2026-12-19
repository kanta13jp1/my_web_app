import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/task_mgmt.dart';
import '../services/task_mgmt_repository.dart';
import 'task_gantt_page.dart';
import 'task_sprint_page.dart';

/// Kanban board for per-user task management (Issue #6946).
///
/// Shows the signed-in user's [TaskMgmtStatus] rows as columns (ordered
/// by `position`) and their [TaskMgmtTask] rows as cards. Dragging a card
/// onto another column persists the new `status_id` through
/// [TaskMgmtRepository.updateTask] (the #6945 data base), so the change
/// survives reloads. Moving a card into a status marked `isDone` stamps
/// `completed_at`; moving it out clears the stamp. A user who has no
/// statuses yet gets [TaskMgmtStatusDraft.defaults] created on first
/// open. The board can be filtered by sprint (Issue #6948) and links to
/// the sprint management page and the Gantt chart (Issue #6947). All
/// persistence goes through the repository, so the per-user scoping
/// and owner-only RLS of #6945 apply unchanged.
class TaskKanbanPage extends StatefulWidget {
  const TaskKanbanPage({
    super.key,
    this.repository,
    this.userId,
  });

  /// Persistence layer. Defaults to [SupabaseTaskMgmtRepository].
  final TaskMgmtRepository? repository;

  /// Owner of the board. Defaults to the signed-in user's id.
  final String? userId;

  @override
  State<TaskKanbanPage> createState() => _TaskKanbanPageState();
}

class _TaskKanbanPageState extends State<TaskKanbanPage> {
  static const String _filterAllSprints = '__all__';
  static const String _filterUnassignedSprint = '__unassigned__';

  late final TaskMgmtRepository _repository;
  late final String? _userId;

  List<TaskMgmtStatus> _statuses = const <TaskMgmtStatus>[];
  List<TaskMgmtTask> _tasks = const <TaskMgmtTask>[];
  List<TaskMgmtSprint> _sprints = const <TaskMgmtSprint>[];

  /// Sprint filter for the board (Issue #6948): [_filterAllSprints]
  /// shows every task, [_filterUnassignedSprint] shows only tasks with
  /// no sprint, and any other value is a sprint id.
  String _sprintFilter = _filterAllSprints;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? SupabaseTaskMgmtRepository();
    _userId = widget.userId ?? Supabase.instance.client.auth.currentUser?.id;
    _loadBoard();
  }

  Future<void> _loadBoard() async {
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
      var statuses = await _repository.fetchStatusesByUser(userId: userId);
      if (statuses.isEmpty) {
        // First open: seed the default columns (未着手 / 進行中 / 完了)
        // defined by the #6945 data base for exactly this UI.
        for (final draft in TaskMgmtStatusDraft.defaults) {
          await _repository.createStatus(userId: userId, draft: draft);
        }
        statuses = await _repository.fetchStatusesByUser(userId: userId);
      }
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

  List<TaskMgmtTask> get _visibleTasks {
    if (_sprintFilter == _filterAllSprints) {
      return _tasks;
    }
    if (_sprintFilter == _filterUnassignedSprint) {
      return _tasks.where((task) => task.sprintId == null).toList();
    }
    return _tasks.where((task) => task.sprintId == _sprintFilter).toList();
  }

  List<TaskMgmtTask> _tasksForStatus(
    TaskMgmtStatus? status, {
    bool applySprintFilter = true,
  }) {
    final source = applySprintFilter ? _visibleTasks : _tasks;
    final tasks = source.where((task) {
      if (status == null) {
        return task.statusId == null ||
            !_statuses.any((candidate) => candidate.id == task.statusId);
      }
      return task.statusId == status.id;
    }).toList()
      ..sort((a, b) {
        final byPosition = a.position.compareTo(b.position);
        return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
      });
    return tasks;
  }

  bool get _hasUnassignedTasks => _tasksForStatus(null).isNotEmpty;

  Future<void> _moveTask(TaskMgmtTask task, TaskMgmtStatus? target) async {
    final userId = _userId;
    if (userId == null || userId.isEmpty) return;
    if (task.statusId == target?.id) return;
    final targetIsDone = target?.isDone ?? false;
    final draft = TaskMgmtTaskDraft(
      title: task.title,
      description: task.description,
      statusId: target?.id,
      sprintId: task.sprintId,
      priority: task.priority,
      position: _tasksForStatus(target, applySprintFilter: false)
          .where((candidate) => candidate.id != task.id)
          .length,
      dueDate: task.dueDate,
      completedAt: targetIsDone ? (task.completedAt ?? DateTime.now()) : null,
    );
    try {
      await _repository.updateTask(
        userId: userId,
        taskId: task.id,
        draft: draft,
      );
      if (!mounted) return;
      await _loadBoard();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('タスクの移動に失敗しました')),
      );
      await _loadBoard();
    }
  }

  Future<void> _createTask() async {
    final userId = _userId;
    if (userId == null || userId.isEmpty || _statuses.isEmpty) return;
    final title = await showDialog<String>(
      context: context,
      builder: (context) => const _CreateTaskDialog(),
    );
    if (title == null || title.trim().isEmpty) return;
    final firstStatus = _statuses.first;
    try {
      await _repository.createTask(
        userId: userId,
        draft: TaskMgmtTaskDraft(
          title: title.trim(),
          statusId: firstStatus.id,
          position:
              _tasksForStatus(firstStatus, applySprintFilter: false).length,
        ),
      );
      if (!mounted) return;
      await _loadBoard();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('タスクの作成に失敗しました')),
      );
    }
  }

  Future<void> _openGanttPage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TaskGanttPage(repository: _repository, userId: _userId),
        settings: const RouteSettings(name: '/task-gantt'),
      ),
    );
    if (!mounted) return;
    await _loadBoard();
  }

  Future<void> _openSprintPage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            TaskSprintPage(repository: _repository, userId: _userId),
        settings: const RouteSettings(name: '/task-sprints'),
      ),
    );
    if (!mounted) return;
    await _loadBoard();
  }

  String get _sprintFilterLabel {
    if (_sprintFilter == _filterAllSprints) {
      return 'すべてのスプリント';
    }
    if (_sprintFilter == _filterUnassignedSprint) {
      return 'スプリント未割り当て';
    }
    for (final sprint in _sprints) {
      if (sprint.id == _sprintFilter) {
        return sprint.name;
      }
    }
    return 'すべてのスプリント';
  }

  @override
  Widget build(BuildContext context) {
    final userId = _userId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('タスク管理カンバン'),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.filter_list),
            tooltip: 'スプリントで絞り込み（現在: $_sprintFilterLabel）',
            onSelected: (value) {
              setState(() {
                _sprintFilter = value;
              });
            },
            itemBuilder: (context) => [
              const PopupMenuItem<String>(
                value: _filterAllSprints,
                child: Text('すべてのスプリント'),
              ),
              const PopupMenuItem<String>(
                value: _filterUnassignedSprint,
                child: Text('スプリント未割り当て'),
              ),
              for (final sprint in _sprints)
                PopupMenuItem<String>(
                  value: sprint.id,
                  child: Text(sprint.name),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.timeline),
            tooltip: 'ガント表示',
            onPressed: userId == null || userId.isEmpty ? null : _openGanttPage,
          ),
          IconButton(
            icon: const Icon(Icons.directions_run),
            tooltip: 'スプリント管理',
            onPressed:
                userId == null || userId.isEmpty ? null : _openSprintPage,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '再読み込み',
            onPressed: _isLoading ? null : _loadBoard,
          ),
        ],
      ),
      floatingActionButton:
          userId == null || userId.isEmpty || _statuses.isEmpty
              ? null
              : FloatingActionButton.extended(
                  onPressed: _createTask,
                  icon: const Icon(Icons.add),
                  label: const Text('新規タスク'),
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
          child: Text('タスクを表示するにはログインが必要です'),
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
              onPressed: _loadBoard,
              child: const Text('再試行'),
            ),
          ],
        ),
      );
    }
    if (_statuses.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('ステータスがありません'),
        ),
      );
    }

    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(8),
      children: [
        if (_hasUnassignedTasks)
          _KanbanColumn(
            title: '未分類',
            color: Colors.grey,
            tasks: _tasksForStatus(null),
            statuses: _statuses,
            onMoveTask: _moveTask,
            targetStatus: null,
          ),
        for (final status in _statuses)
          _KanbanColumn(
            title: status.name,
            color: _statusColor(status.color),
            tasks: _tasksForStatus(status),
            statuses: _statuses,
            onMoveTask: _moveTask,
            targetStatus: status,
          ),
      ],
    );
  }
}

class _CreateTaskDialog extends StatefulWidget {
  const _CreateTaskDialog();

  @override
  State<_CreateTaskDialog> createState() => _CreateTaskDialogState();
}

class _CreateTaskDialogState extends State<_CreateTaskDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新規タスク'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'タイトル'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('作成'),
        ),
      ],
    );
  }
}

Color _statusColor(String hex) {
  var value = hex.trim().replaceFirst('#', '');
  if (value.length == 6) {
    value = 'FF$value';
  }
  final parsed = int.tryParse(value, radix: 16);
  return parsed == null ? Colors.grey : Color(parsed);
}

String _priorityLabel(TaskMgmtPriority priority) {
  switch (priority) {
    case TaskMgmtPriority.high:
      return '優先度: 高';
    case TaskMgmtPriority.medium:
      return '優先度: 中';
    case TaskMgmtPriority.low:
      return '優先度: 低';
  }
}

class _KanbanColumn extends StatelessWidget {
  const _KanbanColumn({
    required this.title,
    required this.color,
    required this.tasks,
    required this.statuses,
    required this.onMoveTask,
    required this.targetStatus,
  });

  final String title;
  final Color color;
  final List<TaskMgmtTask> tasks;
  final List<TaskMgmtStatus> statuses;
  final Future<void> Function(TaskMgmtTask task, TaskMgmtStatus? target)
      onMoveTask;

  /// Status this column represents; null is the unassigned column.
  final TaskMgmtStatus? targetStatus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DragTarget<TaskMgmtTask>(
      onWillAcceptWithDetails: (details) =>
          details.data.statusId != targetStatus?.id,
      onAcceptWithDetails: (details) => onMoveTask(details.data, targetStatus),
      builder: (context, candidateData, rejectedData) {
        final isHighlighted = candidateData.isNotEmpty;
        return Container(
          width: 288,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            color: isHighlighted
                ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
                : theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Chip(
                      label: Text('${tasks.length}'),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: tasks.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('タスクがありません'),
                        ),
                      )
                    : ListView.builder(
                        itemCount: tasks.length,
                        itemBuilder: (context, index) {
                          final task = tasks[index];
                          return _TaskCard(
                            task: task,
                            statuses: statuses,
                            onMoveTask: onMoveTask,
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.task,
    required this.statuses,
    required this.onMoveTask,
  });

  final TaskMgmtTask task;
  final List<TaskMgmtStatus> statuses;
  final Future<void> Function(TaskMgmtTask task, TaskMgmtStatus? target)
      onMoveTask;

  @override
  Widget build(BuildContext context) {
    final card =
        _TaskCardBody(task: task, statuses: statuses, onMoveTask: onMoveTask);
    return Draggable<TaskMgmtTask>(
      data: task,
      feedback: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(width: 256, child: card),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: card),
      child: card,
    );
  }
}

class _TaskCardBody extends StatelessWidget {
  const _TaskCardBody({
    required this.task,
    required this.statuses,
    required this.onMoveTask,
  });

  final TaskMgmtTask task;
  final List<TaskMgmtStatus> statuses;
  final Future<void> Function(TaskMgmtTask task, TaskMgmtStatus? target)
      onMoveTask;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dueDate = task.dueDate;
    return Card(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    style: theme.textTheme.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _priorityLabel(task.priority),
                    style: theme.textTheme.bodySmall,
                  ),
                  if (dueDate != null)
                    Text(
                      '期限: ${DateFormat('yyyy/MM/dd').format(dueDate)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  if (task.isCompleted)
                    Text(
                      '完了済み',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: Colors.green),
                    ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              tooltip: '移動',
              onSelected: (statusId) {
                for (final status in statuses) {
                  if (status.id == statusId) {
                    onMoveTask(task, status);
                    return;
                  }
                }
              },
              itemBuilder: (context) => [
                for (final status in statuses)
                  if (status.id != task.statusId)
                    PopupMenuItem<String>(
                      value: status.id,
                      child: Text('${status.name}へ移動'),
                    ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
