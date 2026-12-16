import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/task_mgmt.dart';
import '../services/task_mgmt_repository.dart';

/// Sprint management for per-user task management (Issue #6948).
///
/// Lists the signed-in user's [TaskMgmtSprint] rows, creates new sprints
/// (name, optional goal and period), and runs the sprint lifecycle
/// through [TaskMgmtRepository.startSprint] /
/// [TaskMgmtRepository.completeSprint], which enforce the
/// planned → active → completed transitions. Tasks are assigned to (and
/// unassigned from) a sprint from a checkbox dialog backed by
/// [TaskMgmtRepository.assignTaskToSprint] /
/// [TaskMgmtRepository.unassignTaskFromSprint], and each sprint card
/// lists its own tasks so a sprint can be worked end to end here. All
/// persistence goes through the repository, so the per-user scoping and
/// owner-only RLS of #6945 apply unchanged. This page only touches the
/// task_mgmt feature; it does not read or write WBS data.
class TaskSprintPage extends StatefulWidget {
  const TaskSprintPage({
    super.key,
    this.repository,
    this.userId,
  });

  /// Persistence layer. Defaults to [SupabaseTaskMgmtRepository].
  final TaskMgmtRepository? repository;

  /// Owner of the sprints. Defaults to the signed-in user's id.
  final String? userId;

  @override
  State<TaskSprintPage> createState() => _TaskSprintPageState();
}

class _TaskSprintPageState extends State<TaskSprintPage> {
  late final TaskMgmtRepository _repository;
  late final String? _userId;

  List<TaskMgmtSprint> _sprints = const <TaskMgmtSprint>[];
  List<TaskMgmtTask> _tasks = const <TaskMgmtTask>[];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? SupabaseTaskMgmtRepository();
    _userId = widget.userId ?? Supabase.instance.client.auth.currentUser?.id;
    _loadSprints();
  }

  Future<void> _loadSprints() async {
    final userId = _userId;
    if (userId == null || userId.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = null;
        _sprints = const <TaskMgmtSprint>[];
        _tasks = const <TaskMgmtTask>[];
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final sprints = await _repository.fetchSprintsByUser(userId: userId);
      final tasks = await _repository.fetchTasksByUser(userId: userId);
      if (!mounted) return;
      setState(() {
        _sprints = sprints;
        _tasks = tasks;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'スプリントの読み込みに失敗しました';
      });
    }
  }

  List<TaskMgmtTask> _tasksForSprint(TaskMgmtSprint sprint) {
    return _tasks.where((task) => task.sprintId == sprint.id).toList()
      ..sort((a, b) {
        final byPosition = a.position.compareTo(b.position);
        return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
      });
  }

  Future<void> _createSprint() async {
    final userId = _userId;
    if (userId == null || userId.isEmpty) return;
    final draft = await showDialog<TaskMgmtSprintDraft>(
      context: context,
      builder: (context) => const _CreateSprintDialog(),
    );
    if (draft == null) return;
    try {
      await _repository.createSprint(userId: userId, draft: draft);
      if (!mounted) return;
      await _loadSprints();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('スプリントの作成に失敗しました')),
      );
    }
  }

  Future<void> _startSprint(TaskMgmtSprint sprint) async {
    final userId = _userId;
    if (userId == null || userId.isEmpty) return;
    try {
      await _repository.startSprint(userId: userId, sprintId: sprint.id);
      if (!mounted) return;
      await _loadSprints();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('スプリントを開始できませんでした')),
      );
      await _loadSprints();
    }
  }

  Future<void> _completeSprint(TaskMgmtSprint sprint) async {
    final userId = _userId;
    if (userId == null || userId.isEmpty) return;
    try {
      await _repository.completeSprint(userId: userId, sprintId: sprint.id);
      if (!mounted) return;
      await _loadSprints();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('スプリントを完了できませんでした')),
      );
      await _loadSprints();
    }
  }

  Future<void> _editAssignments(TaskMgmtSprint sprint) async {
    final userId = _userId;
    if (userId == null || userId.isEmpty) return;
    final candidates = _tasks
        .where((task) => task.sprintId == null || task.sprintId == sprint.id)
        .toList();
    final selected = await showDialog<Set<String>>(
      context: context,
      builder: (context) => _AssignTasksDialog(
        sprint: sprint,
        candidates: candidates,
        initiallySelected: _tasksForSprint(sprint)
            .map((task) => task.id)
            .toSet(),
      ),
    );
    if (selected == null) return;
    try {
      for (final task in candidates) {
        final isSelected = selected.contains(task.id);
        if (isSelected && task.sprintId != sprint.id) {
          await _repository.assignTaskToSprint(
            userId: userId,
            taskId: task.id,
            sprintId: sprint.id,
          );
        } else if (!isSelected && task.sprintId == sprint.id) {
          await _repository.unassignTaskFromSprint(
            userId: userId,
            taskId: task.id,
          );
        }
      }
      if (!mounted) return;
      await _loadSprints();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('タスクの割り当てに失敗しました')),
      );
      await _loadSprints();
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = _userId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('スプリント管理'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '再読み込み',
            onPressed: _isLoading ? null : _loadSprints,
          ),
        ],
      ),
      floatingActionButton: userId == null || userId.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _createSprint,
              icon: const Icon(Icons.add),
              label: const Text('新規スプリント'),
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
          child: Text('スプリントを表示するにはログインが必要です'),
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
              onPressed: _loadSprints,
              child: const Text('再試行'),
            ),
          ],
        ),
      );
    }
    if (_sprints.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('スプリントがありません'),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _sprints.length,
      itemBuilder: (context, index) {
        final sprint = _sprints[index];
        return _SprintCard(
          sprint: sprint,
          tasks: _tasksForSprint(sprint),
          onStart: () => _startSprint(sprint),
          onComplete: () => _completeSprint(sprint),
          onEditAssignments: () => _editAssignments(sprint),
        );
      },
    );
  }
}

String _sprintStatusLabel(TaskMgmtSprintStatus status) {
  switch (status) {
    case TaskMgmtSprintStatus.planned:
      return '計画中';
    case TaskMgmtSprintStatus.active:
      return '進行中';
    case TaskMgmtSprintStatus.completed:
      return '完了';
    case TaskMgmtSprintStatus.cancelled:
      return 'キャンセル';
  }
}

String _sprintPeriodLabel(TaskMgmtSprint sprint) {
  final format = DateFormat('yyyy/MM/dd');
  final startsOn = sprint.startsOn;
  final endsOn = sprint.endsOn;
  if (startsOn == null && endsOn == null) {
    return '期間: 未設定';
  }
  final startLabel = startsOn == null ? '未設定' : format.format(startsOn);
  final endLabel = endsOn == null ? '未設定' : format.format(endsOn);
  return '期間: $startLabel 〜 $endLabel';
}

class _SprintCard extends StatelessWidget {
  const _SprintCard({
    required this.sprint,
    required this.tasks,
    required this.onStart,
    required this.onComplete,
    required this.onEditAssignments,
  });

  final TaskMgmtSprint sprint;
  final List<TaskMgmtTask> tasks;
  final VoidCallback onStart;
  final VoidCallback onComplete;
  final VoidCallback onEditAssignments;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final completedCount = tasks.where((task) => task.isCompleted).length;
    final goal = sprint.goal;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    sprint.name,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Chip(
                  label: Text(_sprintStatusLabel(sprint.status)),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(_sprintPeriodLabel(sprint), style: theme.textTheme.bodySmall),
            if (goal != null)
              Text('目標: $goal', style: theme.textTheme.bodySmall),
            Text(
              'タスク: ${tasks.length}件（完了 $completedCount件）',
              style: theme.textTheme.bodySmall,
            ),
            if (tasks.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '割り当てられたタスクがありません',
                  style: theme.textTheme.bodySmall,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final task in tasks)
                      Row(
                        children: [
                          Icon(
                            task.isCompleted
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                            size: 16,
                            color: task.isCompleted ? Colors.green : null,
                          ),
                          const SizedBox(width: 6),
                          Expanded(child: Text(task.title)),
                        ],
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                if (sprint.canStart)
                  FilledButton.icon(
                    onPressed: onStart,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('開始'),
                  ),
                if (sprint.canComplete)
                  FilledButton.icon(
                    onPressed: onComplete,
                    icon: const Icon(Icons.check),
                    label: const Text('完了'),
                  ),
                if (sprint.acceptsTaskAssignments)
                  OutlinedButton.icon(
                    onPressed: onEditAssignments,
                    icon: const Icon(Icons.assignment_add),
                    label: const Text('タスクを割り当て'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateSprintDialog extends StatefulWidget {
  const _CreateSprintDialog();

  @override
  State<_CreateSprintDialog> createState() => _CreateSprintDialogState();
}

class _CreateSprintDialogState extends State<_CreateSprintDialog> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _goalController = TextEditingController();
  DateTime? _startsOn;
  DateTime? _endsOn;

  @override
  void dispose() {
    _nameController.dispose();
    _goalController.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool isStart}) async {
    final initial = (isStart ? _startsOn : _endsOn) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startsOn = picked;
      } else {
        _endsOn = picked;
      }
    });
  }

  String _dateLabel(DateTime? value) {
    if (value == null) return '未設定';
    return DateFormat('yyyy/MM/dd').format(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新規スプリント'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'スプリント名'),
            ),
            TextField(
              controller: _goalController,
              decoration: const InputDecoration(labelText: '目標（任意）'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Text('開始日: ${_dateLabel(_startsOn)}')),
                TextButton(
                  onPressed: () => _pickDate(isStart: true),
                  child: const Text('開始日を選択'),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(child: Text('終了日: ${_dateLabel(_endsOn)}')),
                TextButton(
                  onPressed: () => _pickDate(isStart: false),
                  child: const Text('終了日を選択'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            if (name.isEmpty) return;
            final startsOn = _startsOn;
            final endsOn = _endsOn;
            if (startsOn != null &&
                endsOn != null &&
                endsOn.isBefore(startsOn)) {
              return;
            }
            final goal = _goalController.text.trim();
            Navigator.of(context).pop(
              TaskMgmtSprintDraft(
                name: name,
                goal: goal.isEmpty ? null : goal,
                startsOn: startsOn,
                endsOn: endsOn,
              ),
            );
          },
          child: const Text('作成'),
        ),
      ],
    );
  }
}

class _AssignTasksDialog extends StatefulWidget {
  const _AssignTasksDialog({
    required this.sprint,
    required this.candidates,
    required this.initiallySelected,
  });

  final TaskMgmtSprint sprint;
  final List<TaskMgmtTask> candidates;
  final Set<String> initiallySelected;

  @override
  State<_AssignTasksDialog> createState() => _AssignTasksDialogState();
}

class _AssignTasksDialogState extends State<_AssignTasksDialog> {
  late final Set<String> _selected;

  @override
  void initState() {
    super.initState();
    _selected = Set<String>.of(widget.initiallySelected);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('タスクを割り当て: ${widget.sprint.name}'),
      content: SizedBox(
        width: 400,
        child: widget.candidates.isEmpty
            ? const Text('割り当て可能なタスクがありません')
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final task in widget.candidates)
                      CheckboxListTile(
                        value: _selected.contains(task.id),
                        title: Text(task.title),
                        onChanged: (checked) {
                          setState(() {
                            if (checked ?? false) {
                              _selected.add(task.id);
                            } else {
                              _selected.remove(task.id);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_selected),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
