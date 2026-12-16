import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/task_mgmt.dart';
import 'package:my_web_app/pages/task_sprint_page.dart';
import 'package:my_web_app/services/task_mgmt_repository.dart';

void main() {
  group('TaskSprintPage (Issue #6948)', () {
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
          home: TaskSprintPage(repository: repository, userId: 'user-a'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the empty state when the user has no sprints',
        (tester) async {
      await pumpPage(tester);

      expect(find.text('スプリントがありません'), findsOneWidget);
    });

    testWidgets('creates a sprint from the dialog as planned', (tester) async {
      await pumpPage(tester);

      await tester.tap(find.text('新規スプリント'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'Sprint 1',
      );
      await tester.tap(find.text('作成'));
      await tester.pumpAndSettle();

      expect(find.text('Sprint 1'), findsOneWidget);
      expect(find.text('計画中'), findsOneWidget);
      expect(find.text('期間: 未設定'), findsOneWidget);

      final stored = await repository.fetchSprintsByUser(userId: 'user-a');
      expect(stored.single.name, 'Sprint 1');
      expect(stored.single.status, TaskMgmtSprintStatus.planned);
    });

    testWidgets('runs the sprint lifecycle planned to active to completed',
        (tester) async {
      await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(name: 'Sprint 1'),
      );

      await pumpPage(tester);
      expect(find.text('計画中'), findsOneWidget);
      expect(find.text('開始'), findsOneWidget);
      expect(find.text('完了'), findsNothing);

      await tester.tap(find.text('開始'));
      await tester.pumpAndSettle();

      expect(find.text('進行中'), findsOneWidget);
      expect(find.text('開始'), findsNothing);
      expect(find.text('完了'), findsOneWidget);
      var stored = await repository.fetchSprintsByUser(userId: 'user-a');
      expect(stored.single.status, TaskMgmtSprintStatus.active);

      await tester.tap(find.text('完了'));
      await tester.pumpAndSettle();

      expect(find.text('完了'), findsOneWidget);
      expect(find.text('開始'), findsNothing);
      expect(find.text('タスクを割り当て'), findsNothing);
      stored = await repository.fetchSprintsByUser(userId: 'user-a');
      expect(stored.single.status, TaskMgmtSprintStatus.completed);
    });

    testWidgets('assigns and unassigns a task from the dialog',
        (tester) async {
      final sprint = await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(name: 'Sprint 1'),
      );
      final task = await repository.createTask(
        userId: 'user-a',
        draft: const TaskMgmtTaskDraft(title: '割り当てるタスク'),
      );

      await pumpPage(tester);
      expect(find.text('割り当てられたタスクがありません'), findsOneWidget);

      await tester.tap(find.text('タスクを割り当て'));
      await tester.pumpAndSettle();
      expect(find.text('割り当てるタスク'), findsOneWidget);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(find.text('割り当てるタスク'), findsOneWidget);
      expect(find.text('タスク: 1件（完了 0件）'), findsOneWidget);
      var stored = await repository.fetchTasksByUser(userId: 'user-a');
      expect(stored.single.id, task.id);
      expect(stored.single.sprintId, sprint.id);

      await tester.tap(find.text('タスクを割り当て'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(find.text('割り当てられたタスクがありません'), findsOneWidget);
      stored = await repository.fetchTasksByUser(userId: 'user-a');
      expect(stored.single.sprintId, isNull);
    });

    testWidgets('shows sprint tasks with their completion state',
        (tester) async {
      final sprint = await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(name: 'Sprint 1'),
      );
      await repository.createTask(
        userId: 'user-a',
        draft: TaskMgmtTaskDraft(
          title: '終わったタスク',
          sprintId: sprint.id,
          completedAt: DateTime(2026, 12, 16),
        ),
      );
      await repository.createTask(
        userId: 'user-a',
        draft: TaskMgmtTaskDraft(title: '残っているタスク', sprintId: sprint.id),
      );
      await repository.createTask(
        userId: 'user-a',
        draft: const TaskMgmtTaskDraft(title: 'スプリント外のタスク'),
      );

      await pumpPage(tester);

      expect(find.text('終わったタスク'), findsOneWidget);
      expect(find.text('残っているタスク'), findsOneWidget);
      expect(find.text('スプリント外のタスク'), findsNothing);
      expect(find.text('タスク: 2件（完了 1件）'), findsOneWidget);
    });
  });
}

/// In-memory [TaskMgmtRepository] with the same per-user scoping and
/// sprint transition contract as the Supabase implementation.
class _FakeTaskMgmtRepository implements TaskMgmtRepository {
  final Map<String, TaskMgmtTask> _tasks = <String, TaskMgmtTask>{};
  final Map<String, TaskMgmtSprint> _sprints = <String, TaskMgmtSprint>{};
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
    return const <TaskMgmtStatus>[];
  }

  @override
  Future<TaskMgmtStatus> createStatus({
    required String userId,
    required TaskMgmtStatusDraft draft,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<TaskMgmtStatus> updateStatus({
    required String userId,
    required String statusId,
    required TaskMgmtStatusDraft draft,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteStatus({
    required String userId,
    required String statusId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<List<TaskMgmtSprint>> fetchSprintsByUser({
    required String userId,
  }) async {
    final sprints =
        _sprints.values.where((sprint) => sprint.userId == userId).toList()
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
