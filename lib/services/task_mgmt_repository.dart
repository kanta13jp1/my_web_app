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
}

String _requiredId(String value, String name) {
  final normalized = value.trim();
  if (normalized.isEmpty) {
    throw ArgumentError.value(value, name, 'must not be empty');
  }
  return normalized;
}
