import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my_web_app/models/task_mgmt.dart';
import 'package:my_web_app/pages/task_sprint_page.dart';
import 'package:my_web_app/services/task_mgmt_repository.dart';

/// Minimal black-box E2E for the task management sprint UI (Issue #6948).
///
/// Drives the real [TaskSprintPage] widget through user-visible actions
/// only (taps and text entry) against an in-memory
/// [TaskMgmtRepository], covering the acceptance criteria of #6948:
/// a sprint can be created, started, and completed, and tasks can be
/// assigned to it, so tasks can be run inside a sprint.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('task sprint flow', () {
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

    testWidgets('creates a sprint from the dialog and lists it as planned',
        (tester) async {
      await pumpPage(tester);
      expect(find.text('スプリントがありません'), findsOneWidget);

      await tester.tap(find.text('新規スプリント'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Sprint 1');
      await tester.tap(find.text('作成'));
      await tester.pumpAndSettle();

      expect(find.text('Sprint 1'), findsOneWidget);
      expect(find.text('計画中'), findsOneWidget);
      final stored = await repository.fetchSprintsByUser(userId: 'user-a');
      expect(stored.single.status, TaskMgmtSprintStatus.planned);
    });

    testWidgets('starts and completes a sprint through its buttons',
        (tester) async {
      await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(name: 'Sprint 1'),
      );

      await pumpPage(tester);
      await tester.tap(find.text('開始'));
      await tester.pumpAndSettle();
      expect(find.text('進行中'), findsOneWidget);

      await tester.tap(find.text('完了'));
      await tester.pumpAndSettle();
      expect(find.text('完了'), findsOneWidget);

      final stored = await repository.fetchSprintsByUser(userId: 'user-a');
      expect(stored.single.status, TaskMgmtSprintStatus.completed);
    });

    testWidgets('assigns a task to a sprint from the dialog', (tester) async {
      final sprint = await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(name: 'Sprint 1'),
      );
      final task = await repository.createTask(
        userId: 'user-a',
        draft: const TaskMgmtTaskDraft(title: '割り当てるタスク'),
      );

      await pumpPage(tester);
      await tester.tap(find.text('タスクを割り当て'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(find.text('タスク: 1件（完了 0件）'), findsOneWidget);
      final stored = await repository.fetchTasksByUser(userId: 'user-a');
      expect(stored.single.id, task.id);
      expect(stored.single.sprintId, sprint.id);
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
