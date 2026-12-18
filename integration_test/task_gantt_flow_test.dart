import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my_web_app/models/task_mgmt.dart';
import 'package:my_web_app/pages/task_gantt_page.dart';
import 'package:my_web_app/services/task_mgmt_repository.dart';

/// Minimal black-box E2E for the task management Gantt UI (Issue #6947).
///
/// Drives the real [TaskGanttPage] widget through user-visible state
/// only against an in-memory [TaskMgmtRepository], covering the
/// acceptance criteria of #6947: the Gantt view shows each task's
/// period and progress linked to the stored sprint dates, due date,
/// status, and completion state (the WBS grouping of the task
/// management feature).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('task gantt flow', () {
    late _FakeTaskMgmtRepository repository;

    setUp(() {
      repository = _FakeTaskMgmtRepository();
    });

    Future<void> pumpPage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: TaskGanttPage(repository: repository, userId: 'user-a'),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<List<TaskMgmtStatus>> seedStatuses() async {
      for (final draft in TaskMgmtStatusDraft.defaults) {
        await repository.createStatus(userId: 'user-a', draft: draft);
      }
      return repository.fetchStatusesByUser(userId: 'user-a');
    }

    Future<TaskMgmtSprint> seedSprint() {
      return repository.createSprint(
        userId: 'user-a',
        draft: TaskMgmtSprintDraft(
          name: 'Sprint 1',
          startsOn: DateTime(2026, 1, 5),
          endsOn: DateTime(2026, 1, 19),
        ),
      );
    }

    testWidgets('shows a task period linked to its sprint and due date',
        (tester) async {
      final statuses = await seedStatuses();
      final sprint = await seedSprint();
      await repository.createTask(
        userId: 'user-a',
        draft: TaskMgmtTaskDraft(
          title: '作業中のタスク',
          statusId: statuses[1].id,
          sprintId: sprint.id,
          dueDate: DateTime(2026, 1, 12),
        ),
      );

      await pumpPage(tester);

      expect(find.text('Sprint 1'), findsOneWidget);
      expect(find.text('作業中のタスク'), findsOneWidget);
      expect(find.text('期間: 2026/01/05 〜 2026/01/12'), findsOneWidget);
      expect(find.text('進捗: 33%'), findsOneWidget);
    });

    testWidgets('shows completed progress for the task and its sprint',
        (tester) async {
      final statuses = await seedStatuses();
      final sprint = await seedSprint();
      await repository.createTask(
        userId: 'user-a',
        draft: TaskMgmtTaskDraft(
          title: '終わったタスク',
          statusId: statuses[2].id,
          sprintId: sprint.id,
          dueDate: DateTime(2026, 1, 19),
          completedAt: DateTime(2026, 1, 18),
        ),
      );

      await pumpPage(tester);

      expect(find.text('終わったタスク'), findsOneWidget);
      expect(find.text('タスク: 1件（完了 1件）'), findsOneWidget);
      expect(find.text('進捗: 100%'), findsWidgets);
    });

    testWidgets('shows the empty state when there are no tasks',
        (tester) async {
      await pumpPage(tester);

      expect(find.text('タスクがありません'), findsOneWidget);
    });
  });
}

/// In-memory [TaskMgmtRepository] with the same per-user scoping contract
/// as the Supabase implementation.
class _FakeTaskMgmtRepository implements TaskMgmtRepository {
  final Map<String, TaskMgmtStatus> _statuses = <String, TaskMgmtStatus>{};
  final Map<String, TaskMgmtTask> _tasks = <String, TaskMgmtTask>{};
  final Map<String, TaskMgmtSprint> _sprints = <String, TaskMgmtSprint>{};
  int _nextStatusId = 1;
  int _nextTaskId = 1;
  int _nextSprintId = 1;

  @override
  Future<List<TaskMgmtTask>> fetchTasksByUser({required String userId}) async {
    final tasks = _tasks.values.where((task) => task.userId == userId).toList()
      ..sort((a, b) {
        final byPosition = a.position.compareTo(b.position);
        return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
      });
    return List<TaskMgmtTask>.unmodifiable(tasks);
  }

  @override
  Future<TaskMgmtTask> createTask({
    required String userId,
    required TaskMgmtTaskDraft draft,
  }) async {
    final now = DateTime.now();
    final task = TaskMgmtTask(
      id: 'task-${_nextTaskId++}',
      userId: userId,
      title: draft.title,
      description: draft.description,
      statusId: draft.statusId,
      sprintId: draft.sprintId,
      priority: draft.priority,
      position: draft.position,
      dueDate: draft.dueDate,
      completedAt: draft.completedAt,
      createdAt: now,
      updatedAt: now,
    );
    _tasks[task.id] = task;
    return task;
  }

  @override
  Future<TaskMgmtTask> updateTask({
    required String userId,
    required String taskId,
    required TaskMgmtTaskDraft draft,
  }) async {
    final existing = _tasks[taskId];
    if (existing == null || existing.userId != userId) {
      throw StateError('Task management task not found');
    }
    final updated = TaskMgmtTask(
      id: existing.id,
      userId: existing.userId,
      title: draft.title,
      description: draft.description,
      statusId: draft.statusId,
      sprintId: draft.sprintId,
      priority: draft.priority,
      position: draft.position,
      dueDate: draft.dueDate,
      completedAt: draft.completedAt,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now(),
    );
    _tasks[taskId] = updated;
    return updated;
  }

  @override
  Future<void> deleteTask({
    required String userId,
    required String taskId,
  }) async {
    final existing = _tasks[taskId];
    if (existing != null && existing.userId == userId) {
      _tasks.remove(taskId);
    }
  }

  @override
  Future<List<TaskMgmtStatus>> fetchStatusesByUser({
    required String userId,
  }) async {
    final statuses =
        _statuses.values.where((status) => status.userId == userId).toList()
          ..sort((a, b) {
            final byPosition = a.position.compareTo(b.position);
            return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
          });
    return List<TaskMgmtStatus>.unmodifiable(statuses);
  }

  @override
  Future<TaskMgmtStatus> createStatus({
    required String userId,
    required TaskMgmtStatusDraft draft,
  }) async {
    final now = DateTime.now();
    final status = TaskMgmtStatus(
      id: 'status-${_nextStatusId++}',
      userId: userId,
      name: draft.name,
      color: draft.color,
      position: draft.position,
      isDone: draft.isDone,
      createdAt: now,
      updatedAt: now,
    );
    _statuses[status.id] = status;
    return status;
  }

  @override
  Future<TaskMgmtStatus> updateStatus({
    required String userId,
    required String statusId,
    required TaskMgmtStatusDraft draft,
  }) async {
    final existing = _statuses[statusId];
    if (existing == null || existing.userId != userId) {
      throw StateError('Task management status not found');
    }
    final updated = TaskMgmtStatus(
      id: existing.id,
      userId: existing.userId,
      name: draft.name,
      color: draft.color,
      position: draft.position,
      isDone: draft.isDone,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now(),
    );
    _statuses[statusId] = updated;
    return updated;
  }

  @override
  Future<void> deleteStatus({
    required String userId,
    required String statusId,
  }) async {
    final existing = _statuses[statusId];
    if (existing != null && existing.userId == userId) {
      _statuses.remove(statusId);
    }
  }

  @override
  Future<List<TaskMgmtSprint>> fetchSprintsByUser({
    required String userId,
  }) async {
    final sprints = _sprints.values
        .where((sprint) => sprint.userId == userId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List<TaskMgmtSprint>.unmodifiable(sprints);
  }

  @override
  Future<TaskMgmtSprint> createSprint({
    required String userId,
    required TaskMgmtSprintDraft draft,
  }) async {
    final now = DateTime.now();
    final sprint = TaskMgmtSprint(
      id: 'sprint-${_nextSprintId++}',
      userId: userId,
      name: draft.name,
      goal: draft.goal,
      startsOn: draft.startsOn,
      endsOn: draft.endsOn,
      status: draft.status,
      createdAt: now,
      updatedAt: now,
    );
    _sprints[sprint.id] = sprint;
    return sprint;
  }

  @override
  Future<TaskMgmtSprint> updateSprint({
    required String userId,
    required String sprintId,
    required TaskMgmtSprintDraft draft,
  }) async {
    final existing = _sprints[sprintId];
    if (existing == null || existing.userId != userId) {
      throw StateError('Task management sprint not found');
    }
    final updated = TaskMgmtSprint(
      id: existing.id,
      userId: existing.userId,
      name: draft.name,
      goal: draft.goal,
      startsOn: draft.startsOn,
      endsOn: draft.endsOn,
      status: draft.status,
      createdAt: existing.createdAt,
      updatedAt: DateTime.now(),
    );
    _sprints[sprintId] = updated;
    return updated;
  }

  @override
  Future<void> deleteSprint({
    required String userId,
    required String sprintId,
  }) async {
    final existing = _sprints[sprintId];
    if (existing != null && existing.userId == userId) {
      _sprints.remove(sprintId);
    }
  }

  @override
  Future<List<TaskMgmtTask>> fetchTasksBySprint({
    required String userId,
    required String sprintId,
  }) async {
    final tasks = await fetchTasksByUser(userId: userId);
    return tasks.where((task) => task.sprintId == sprintId).toList();
  }

  @override
  Future<TaskMgmtSprint> startSprint({
    required String userId,
    required String sprintId,
  }) async {
    final existing = _sprints[sprintId];
    if (existing == null || existing.userId != userId) {
      throw StateError('Task management sprint not found');
    }
    if (!existing.canStart) {
      throw StateError('Only a planned sprint can be started');
    }
    return updateSprint(
      userId: userId,
      sprintId: sprintId,
      draft: TaskMgmtSprintDraft(
        name: existing.name,
        goal: existing.goal,
        startsOn: existing.startsOn,
        endsOn: existing.endsOn,
        status: TaskMgmtSprintStatus.active,
      ),
    );
  }

  @override
  Future<TaskMgmtSprint> completeSprint({
    required String userId,
    required String sprintId,
  }) async {
    final existing = _sprints[sprintId];
    if (existing == null || existing.userId != userId) {
      throw StateError('Task management sprint not found');
    }
    if (!existing.canComplete) {
      throw StateError('Only an active sprint can be completed');
    }
    return updateSprint(
      userId: userId,
      sprintId: sprintId,
      draft: TaskMgmtSprintDraft(
        name: existing.name,
        goal: existing.goal,
        startsOn: existing.startsOn,
        endsOn: existing.endsOn,
        status: TaskMgmtSprintStatus.completed,
      ),
    );
  }

  @override
  Future<TaskMgmtTask> assignTaskToSprint({
    required String userId,
    required String taskId,
    required String sprintId,
  }) async {
    final sprint = _sprints[sprintId];
    if (sprint == null || sprint.userId != userId) {
      throw StateError('Task management sprint not found');
    }
    if (!sprint.acceptsTaskAssignments) {
      throw StateError('Tasks cannot be assigned to a closed sprint');
    }
    final existing = _tasks[taskId];
    if (existing == null || existing.userId != userId) {
      throw StateError('Task management task not found');
    }
    return updateTask(
      userId: userId,
      taskId: taskId,
      draft: TaskMgmtTaskDraft(
        title: existing.title,
        description: existing.description,
        statusId: existing.statusId,
        sprintId: sprintId,
        priority: existing.priority,
        position: existing.position,
        dueDate: existing.dueDate,
        completedAt: existing.completedAt,
      ),
    );
  }

  @override
  Future<TaskMgmtTask> unassignTaskFromSprint({
    required String userId,
    required String taskId,
  }) async {
    final existing = _tasks[taskId];
    if (existing == null || existing.userId != userId) {
      throw StateError('Task management task not found');
    }
    if (existing.sprintId == null) {
      return existing;
    }
    return updateTask(
      userId: userId,
      taskId: taskId,
      draft: TaskMgmtTaskDraft(
        title: existing.title,
        description: existing.description,
        statusId: existing.statusId,
        priority: existing.priority,
        position: existing.position,
        dueDate: existing.dueDate,
        completedAt: existing.completedAt,
      ),
    );
  }
}
