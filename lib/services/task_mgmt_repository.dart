import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/task_mgmt.dart';

/// Server persistence for the per-user task management model
/// (Issue #6945): tasks, sprints, and statuses.
///
/// Every operation is scoped to the owning user: reads filter on
/// `user_id`, and mutations match on both the row id and `user_id`, on top
/// of the owner-only RLS policies on the `task_mgmt_*` tables.
abstract class TaskMgmtRepository {
  const TaskMgmtRepository();

  Future<List<TaskMgmtTask>> fetchTasksByUser({required String userId});

  Future<TaskMgmtTask> createTask({
    required String userId,
    required TaskMgmtTaskDraft draft,
  });

  Future<TaskMgmtTask> updateTask({
    required String userId,
    required String taskId,
    required TaskMgmtTaskDraft draft,
  });

  Future<void> deleteTask({required String userId, required String taskId});

  Future<List<TaskMgmtStatus>> fetchStatusesByUser({required String userId});

  Future<TaskMgmtStatus> createStatus({
    required String userId,
    required TaskMgmtStatusDraft draft,
  });

  Future<TaskMgmtStatus> updateStatus({
    required String userId,
    required String statusId,
    required TaskMgmtStatusDraft draft,
  });

  Future<void> deleteStatus({required String userId, required String statusId});

  Future<List<TaskMgmtSprint>> fetchSprintsByUser({required String userId});

  Future<TaskMgmtSprint> createSprint({
    required String userId,
    required TaskMgmtSprintDraft draft,
  });

  Future<TaskMgmtSprint> updateSprint({
    required String userId,
    required String sprintId,
    required TaskMgmtSprintDraft draft,
  });

  Future<void> deleteSprint({required String userId, required String sprintId});

  /// Tasks currently assigned to [sprintId], in board order.
  Future<List<TaskMgmtTask>> fetchTasksBySprint({
    required String userId,
    required String sprintId,
  });

  /// Moves a sprint from `planned` to `active`. Throws [StateError] when
  /// the sprint does not exist for the user or is not planned.
  Future<TaskMgmtSprint> startSprint({
    required String userId,
    required String sprintId,
  });

  /// Moves a sprint from `active` to `completed`. Throws [StateError]
  /// when the sprint does not exist for the user or is not active.
  Future<TaskMgmtSprint> completeSprint({
    required String userId,
    required String sprintId,
  });

  /// Assigns a task to a sprint. Throws [StateError] when the task or
  /// sprint does not exist for the user, or when the sprint no longer
  /// accepts assignments (completed / cancelled).
  Future<TaskMgmtTask> assignTaskToSprint({
    required String userId,
    required String taskId,
    required String sprintId,
  });

  /// Removes a task from whichever sprint it is assigned to. A task that
  /// is not assigned to any sprint is returned unchanged.
  Future<TaskMgmtTask> unassignTaskFromSprint({
    required String userId,
    required String taskId,
  });
}

class SupabaseTaskMgmtRepository implements TaskMgmtRepository {
  SupabaseTaskMgmtRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  static const String tasksTableName = 'task_mgmt_tasks';
  static const String statusesTableName = 'task_mgmt_statuses';
  static const String sprintsTableName = 'task_mgmt_sprints';

  static const String taskSelectColumns =
      'id,user_id,title,description,status_id,sprint_id,priority,position,'
      'due_date,completed_at,created_at,updated_at';
  static const String statusSelectColumns =
      'id,user_id,name,color,position,is_done,created_at,updated_at';
  static const String sprintSelectColumns =
      'id,user_id,name,goal,starts_on,ends_on,status,created_at,updated_at';

  static const int _pageSize = 1000;

  final SupabaseClient _client;

  @override
  Future<List<TaskMgmtTask>> fetchTasksByUser({required String userId}) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final tasks = <TaskMgmtTask>[];
    var offset = 0;
    while (true) {
      final rows = await _client
          .from(tasksTableName)
          .select(taskSelectColumns)
          .eq('user_id', normalizedUserId)
          .order('position', ascending: true)
          .order('id', ascending: true)
          .range(offset, offset + _pageSize - 1);
      final page = rows as List;
      tasks.addAll(
        page.whereType<Map>().map(
              (row) => TaskMgmtTask.fromMap(row.cast<String, dynamic>()),
            ),
      );
      if (page.length < _pageSize) break;
      offset += page.length;
    }
    return List<TaskMgmtTask>.unmodifiable(tasks);
  }

  @override
  Future<TaskMgmtTask> createTask({
    required String userId,
    required TaskMgmtTaskDraft draft,
  }) async {
    final row = await _client
        .from(tasksTableName)
        .insert(draft.toInsertMap(userId: userId))
        .select(taskSelectColumns)
        .single();
    return TaskMgmtTask.fromMap(row);
  }

  @override
  Future<TaskMgmtTask> updateTask({
    required String userId,
    required String taskId,
    required TaskMgmtTaskDraft draft,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedTaskId = _requiredId(taskId, 'taskId');
    final row = await _client
        .from(tasksTableName)
        .update(draft.toUpdateMap())
        .eq('id', normalizedTaskId)
        .eq('user_id', normalizedUserId)
        .select(taskSelectColumns)
        .maybeSingle();
    if (row == null) {
      throw StateError('Task management task not found');
    }
    return TaskMgmtTask.fromMap(row);
  }

  @override
  Future<void> deleteTask({
    required String userId,
    required String taskId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedTaskId = _requiredId(taskId, 'taskId');
    await _client
        .from(tasksTableName)
        .delete()
        .eq('id', normalizedTaskId)
        .eq('user_id', normalizedUserId);
  }

  @override
  Future<List<TaskMgmtStatus>> fetchStatusesByUser({
    required String userId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final rows = await _client
        .from(statusesTableName)
        .select(statusSelectColumns)
        .eq('user_id', normalizedUserId)
        .order('position', ascending: true)
        .order('id', ascending: true);
    final page = rows as List;
    return List<TaskMgmtStatus>.unmodifiable(
      page.whereType<Map>().map(
            (row) => TaskMgmtStatus.fromMap(row.cast<String, dynamic>()),
          ),
    );
  }

  @override
  Future<TaskMgmtStatus> createStatus({
    required String userId,
    required TaskMgmtStatusDraft draft,
  }) async {
    final row = await _client
        .from(statusesTableName)
        .insert(draft.toInsertMap(userId: userId))
        .select(statusSelectColumns)
        .single();
    return TaskMgmtStatus.fromMap(row);
  }

  @override
  Future<TaskMgmtStatus> updateStatus({
    required String userId,
    required String statusId,
    required TaskMgmtStatusDraft draft,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedStatusId = _requiredId(statusId, 'statusId');
    final row = await _client
        .from(statusesTableName)
        .update(draft.toUpdateMap())
        .eq('id', normalizedStatusId)
        .eq('user_id', normalizedUserId)
        .select(statusSelectColumns)
        .maybeSingle();
    if (row == null) {
      throw StateError('Task management status not found');
    }
    return TaskMgmtStatus.fromMap(row);
  }

  @override
  Future<void> deleteStatus({
    required String userId,
    required String statusId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedStatusId = _requiredId(statusId, 'statusId');
    await _client
        .from(statusesTableName)
        .delete()
        .eq('id', normalizedStatusId)
        .eq('user_id', normalizedUserId);
  }

  @override
  Future<List<TaskMgmtSprint>> fetchSprintsByUser({
    required String userId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final rows = await _client
        .from(sprintsTableName)
        .select(sprintSelectColumns)
        .eq('user_id', normalizedUserId)
        .order('starts_on', ascending: true)
        .order('id', ascending: true);
    final page = rows as List;
    return List<TaskMgmtSprint>.unmodifiable(
      page.whereType<Map>().map(
            (row) => TaskMgmtSprint.fromMap(row.cast<String, dynamic>()),
          ),
    );
  }

  @override
  Future<TaskMgmtSprint> createSprint({
    required String userId,
    required TaskMgmtSprintDraft draft,
  }) async {
    final row = await _client
        .from(sprintsTableName)
        .insert(draft.toInsertMap(userId: userId))
        .select(sprintSelectColumns)
        .single();
    return TaskMgmtSprint.fromMap(row);
  }

  @override
  Future<TaskMgmtSprint> updateSprint({
    required String userId,
    required String sprintId,
    required TaskMgmtSprintDraft draft,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedSprintId = _requiredId(sprintId, 'sprintId');
    final row = await _client
        .from(sprintsTableName)
        .update(draft.toUpdateMap())
        .eq('id', normalizedSprintId)
        .eq('user_id', normalizedUserId)
        .select(sprintSelectColumns)
        .maybeSingle();
    if (row == null) {
      throw StateError('Task management sprint not found');
    }
    return TaskMgmtSprint.fromMap(row);
  }

  @override
  Future<void> deleteSprint({
    required String userId,
    required String sprintId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedSprintId = _requiredId(sprintId, 'sprintId');
    await _client
        .from(sprintsTableName)
        .delete()
        .eq('id', normalizedSprintId)
        .eq('user_id', normalizedUserId);
  }

  @override
  Future<List<TaskMgmtTask>> fetchTasksBySprint({
    required String userId,
    required String sprintId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedSprintId = _requiredId(sprintId, 'sprintId');
    final tasks = <TaskMgmtTask>[];
    var offset = 0;
    while (true) {
      final rows = await _client
          .from(tasksTableName)
          .select(taskSelectColumns)
          .eq('user_id', normalizedUserId)
          .eq('sprint_id', normalizedSprintId)
          .order('position', ascending: true)
          .order('id', ascending: true)
          .range(offset, offset + _pageSize - 1);
      final page = rows as List;
      tasks.addAll(
        page.whereType<Map>().map(
              (row) => TaskMgmtTask.fromMap(row.cast<String, dynamic>()),
            ),
      );
      if (page.length < _pageSize) break;
      offset += page.length;
    }
    return List<TaskMgmtTask>.unmodifiable(tasks);
  }

  @override
  Future<TaskMgmtSprint> startSprint({
    required String userId,
    required String sprintId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedSprintId = _requiredId(sprintId, 'sprintId');
    final sprint = await _fetchSprint(
      userId: normalizedUserId,
      sprintId: normalizedSprintId,
    );
    if (sprint == null) {
      throw StateError('Task management sprint not found');
    }
    if (!sprint.canStart) {
      throw StateError('Only a planned sprint can be started');
    }
    return updateSprint(
      userId: normalizedUserId,
      sprintId: normalizedSprintId,
      draft: TaskMgmtSprintDraft(
        name: sprint.name,
        goal: sprint.goal,
        startsOn: sprint.startsOn,
        endsOn: sprint.endsOn,
        status: TaskMgmtSprintStatus.active,
      ),
    );
  }

  @override
  Future<TaskMgmtSprint> completeSprint({
    required String userId,
    required String sprintId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedSprintId = _requiredId(sprintId, 'sprintId');
    final sprint = await _fetchSprint(
      userId: normalizedUserId,
      sprintId: normalizedSprintId,
    );
    if (sprint == null) {
      throw StateError('Task management sprint not found');
    }
    if (!sprint.canComplete) {
      throw StateError('Only an active sprint can be completed');
    }
    return updateSprint(
      userId: normalizedUserId,
      sprintId: normalizedSprintId,
      draft: TaskMgmtSprintDraft(
        name: sprint.name,
        goal: sprint.goal,
        startsOn: sprint.startsOn,
        endsOn: sprint.endsOn,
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
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedTaskId = _requiredId(taskId, 'taskId');
    final normalizedSprintId = _requiredId(sprintId, 'sprintId');
    final sprint = await _fetchSprint(
      userId: normalizedUserId,
      sprintId: normalizedSprintId,
    );
    if (sprint == null) {
      throw StateError('Task management sprint not found');
    }
    if (!sprint.acceptsTaskAssignments) {
      throw StateError(
        'Tasks cannot be assigned to a ${sprint.status.storageKey} sprint',
      );
    }
    final task = await _fetchTask(
      userId: normalizedUserId,
      taskId: normalizedTaskId,
    );
    if (task == null) {
      throw StateError('Task management task not found');
    }
    if (task.sprintId == normalizedSprintId) {
      return task;
    }
    return updateTask(
      userId: normalizedUserId,
      taskId: normalizedTaskId,
      draft: _taskDraftWithSprint(task, normalizedSprintId),
    );
  }

  @override
  Future<TaskMgmtTask> unassignTaskFromSprint({
    required String userId,
    required String taskId,
  }) async {
    final normalizedUserId = _requiredId(userId, 'userId');
    final normalizedTaskId = _requiredId(taskId, 'taskId');
    final task = await _fetchTask(
      userId: normalizedUserId,
      taskId: normalizedTaskId,
    );
    if (task == null) {
      throw StateError('Task management task not found');
    }
    if (task.sprintId == null) {
      return task;
    }
    return updateTask(
      userId: normalizedUserId,
      taskId: normalizedTaskId,
      draft: _taskDraftWithSprint(task, null),
    );
  }

  Future<TaskMgmtSprint?> _fetchSprint({
    required String userId,
    required String sprintId,
  }) async {
    final rows = await _client
        .from(sprintsTableName)
        .select(sprintSelectColumns)
        .eq('id', sprintId)
        .eq('user_id', userId);
    final page = rows as List;
    if (page.isEmpty) {
      return null;
    }
    final row = page.first;
    if (row is! Map) {
      return null;
    }
    return TaskMgmtSprint.fromMap(row.cast<String, dynamic>());
  }

  Future<TaskMgmtTask?> _fetchTask({
    required String userId,
    required String taskId,
  }) async {
    final rows = await _client
        .from(tasksTableName)
        .select(taskSelectColumns)
        .eq('id', taskId)
        .eq('user_id', userId);
    final page = rows as List;
    if (page.isEmpty) {
      return null;
    }
    final row = page.first;
    if (row is! Map) {
      return null;
    }
    return TaskMgmtTask.fromMap(row.cast<String, dynamic>());
  }

  TaskMgmtTaskDraft _taskDraftWithSprint(
    TaskMgmtTask task,
    String? sprintId,
  ) {
    return TaskMgmtTaskDraft(
      title: task.title,
      description: task.description,
      statusId: task.statusId,
      sprintId: sprintId,
      priority: task.priority,
      position: task.position,
      dueDate: task.dueDate,
      completedAt: task.completedAt,
    );
  }
}

String _requiredId(String value, String name) {
  final normalized = value.trim();
  if (normalized.isEmpty) {
    throw ArgumentError.value(value, name, 'must not be empty');
  }
  return normalized;
}
