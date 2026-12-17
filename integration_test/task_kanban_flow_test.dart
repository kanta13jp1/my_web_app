import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my_web_app/models/task_mgmt.dart';
import 'package:my_web_app/pages/task_kanban_page.dart';
import 'package:my_web_app/services/task_mgmt_repository.dart';

/// Minimal black-box E2E for the task management Kanban UI (Issue #6946).
///
/// Drives the real [TaskKanbanPage] widget through user-visible actions
/// only (drags, taps, and text entry) against an in-memory
/// [TaskMgmtRepository], covering the acceptance criteria of #6946:
/// dragging a card changes its status and the change is persisted.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('task kanban flow', () {
    late _FakeTaskMgmtRepository repository;

    setUp(() {
      repository = _FakeTaskMgmtRepository();
    });

    Future<void> pumpPage(WidgetTester tester) async {
      // Wide surface so all three columns are fully visible and a drag
      // cannot be absorbed by the board's horizontal scrolling.
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: TaskKanbanPage(repository: repository, userId: 'user-a'),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> dragTaskToColumn(
      WidgetTester tester,
      String title,
      String columnTitle,
    ) async {
      final start = tester.getCenter(find.text(title));
      final end = tester.getCenter(find.text(columnTitle));
      final gesture = await tester.startGesture(start);
      await tester.pump();
      await gesture.moveTo(end);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    testWidgets(
        'empty board seeds default columns, then a created task is '
        'listed', (tester) async {
      await pumpPage(tester);
      expect(find.text('未着手'), findsOneWidget);
      expect(find.text('進行中'), findsOneWidget);
      expect(find.text('完了'), findsOneWidget);
      expect(find.text('タスクがありません'), findsWidgets);

      await tester.tap(find.text('新規タスク'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '買い物タスク');
      await tester.tap(find.text('作成'));
      await tester.pumpAndSettle();

      expect(find.text('買い物タスク'), findsOneWidget);
      final stored = await repository.fetchTasksByUser(userId: 'user-a');
      expect(stored.single.title, '買い物タスク');
    });

    testWidgets('dragging a card to another column persists the new status',
        (tester) async {
      for (final draft in TaskMgmtStatusDraft.defaults) {
        await repository.createStatus(userId: 'user-a', draft: draft);
      }
      final statuses = await repository.fetchStatusesByUser(userId: 'user-a');
      await repository.createTask(
        userId: 'user-a',
        draft: TaskMgmtTaskDraft(title: '進めるタスク', statusId: statuses[0].id),
      );

      await pumpPage(tester);
      await dragTaskToColumn(tester, '進めるタスク', '進行中');

      final stored = await repository.fetchTasksByUser(userId: 'user-a');
      expect(stored.single.statusId, statuses[1].id);
    });

    testWidgets('dragging a card to the done column stamps completedAt',
        (tester) async {
      for (final draft in TaskMgmtStatusDraft.defaults) {
        await repository.createStatus(userId: 'user-a', draft: draft);
      }
      final statuses = await repository.fetchStatusesByUser(userId: 'user-a');
      await repository.createTask(
        userId: 'user-a',
        draft: TaskMgmtTaskDraft(title: '終えるタスク', statusId: statuses[0].id),
      );

      await pumpPage(tester);
      await dragTaskToColumn(tester, '終えるタスク', '完了');

      final stored = await repository.fetchTasksByUser(userId: 'user-a');
      expect(stored.single.statusId, statuses[2].id);
      expect(stored.single.completedAt, isNotNull);
    });
  });
}

/// In-memory [TaskMgmtRepository] with the same per-user scoping contract
/// as the Supabase implementation.
class _FakeTaskMgmtRepository implements TaskMgmtRepository {
  final Map<String, TaskMgmtStatus> _statuses = <String, TaskMgmtStatus>{};
  final Map<String, TaskMgmtTask> _tasks = <String, TaskMgmtTask>{};
  int _nextStatusId = 1;
  int _nextTaskId = 1;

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
    return const <TaskMgmtSprint>[];
  }

  @override
  Future<TaskMgmtSprint> createSprint({
    required String userId,
    required TaskMgmtSprintDraft draft,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<TaskMgmtSprint> updateSprint({
    required String userId,
    required String sprintId,
    required TaskMgmtSprintDraft draft,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteSprint({
    required String userId,
    required String sprintId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<List<TaskMgmtTask>> fetchTasksBySprint({
    required String userId,
    required String sprintId,
  }) async {
    final tasks = _tasks.values
        .where((task) => task.userId == userId && task.sprintId == sprintId)
        .toList()
      ..sort((a, b) {
        final byPosition = a.position.compareTo(b.position);
        return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
      });
    return List<TaskMgmtTask>.unmodifiable(tasks);
  }

  @override
  Future<TaskMgmtSprint> startSprint({
    required String userId,
    required String sprintId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<TaskMgmtSprint> completeSprint({
    required String userId,
    required String sprintId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<TaskMgmtTask> assignTaskToSprint({
    required String userId,
    required String taskId,
    required String sprintId,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<TaskMgmtTask> unassignTaskFromSprint({
    required String userId,
    required String taskId,
  }) {
    throw UnimplementedError();
  }
}
