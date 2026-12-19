/// Per-user task management model (Issue #6945): tasks, sprints, statuses.
///
/// These classes map to the `task_mgmt_tasks` / `task_mgmt_sprints` /
/// `task_mgmt_statuses` tables. They are intentionally separate from the
/// public roadmap model (`wbs_tasks`, readable by everyone and writable
/// only by admins): task management is user-owned data guarded by
/// owner-only RLS (`auth.uid() = user_id`).
library;

enum TaskMgmtPriority {
  high('high'),
  medium('medium'),
  low('low');

  const TaskMgmtPriority(this.storageKey);

  final String storageKey;

  static TaskMgmtPriority fromStorageKey(String value) {
    return values.firstWhere(
      (priority) => priority.storageKey == value,
      orElse: () => throw FormatException('Unsupported task priority: $value'),
    );
  }
}

enum TaskMgmtSprintStatus {
  planned('planned'),
  active('active'),
  completed('completed'),
  cancelled('cancelled');

  const TaskMgmtSprintStatus(this.storageKey);

  final String storageKey;

  static TaskMgmtSprintStatus fromStorageKey(String value) {
    return values.firstWhere(
      (status) => status.storageKey == value,
      orElse: () => throw FormatException('Unsupported sprint status: $value'),
    );
  }
}

/// A user-defined task status (a Kanban column). [isDone] marks the status
/// as a completion state, so later UI issues can treat tasks in that
/// status as finished without hard-coding status names.
class TaskMgmtStatus {
  const TaskMgmtStatus({
    required this.id,
    required this.userId,
    required this.name,
    this.color = '#6B7280',
    this.position = 0,
    this.isDone = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String name;
  final String color;
  final int position;
  final bool isDone;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory TaskMgmtStatus.fromMap(Map<String, dynamic> row) {
    return TaskMgmtStatus(
      id: _requiredString(row, 'id'),
      userId: _requiredString(row, 'user_id'),
      name: _requiredString(row, 'name'),
      color: _optionalText(row['color']) ?? '#6B7280',
      position: _nullableInt(row['position']) ?? 0,
      isDone: row['is_done'] == true,
      createdAt: _requiredDate(row, 'created_at'),
      updatedAt: _requiredDate(row, 'updated_at'),
    );
  }

  TaskMgmtStatusDraft toDraft() {
    return TaskMgmtStatusDraft(
      name: name,
      color: color,
      position: position,
      isDone: isDone,
    );
  }
}

class TaskMgmtStatusDraft {
  const TaskMgmtStatusDraft({
    required this.name,
    this.color = '#6B7280',
    this.position = 0,
    this.isDone = false,
  });

  final String name;
  final String color;
  final int position;
  final bool isDone;

  /// The default status set offered to a user who has not defined any
  /// statuses yet (used by the later Kanban UI issue).
  static const List<TaskMgmtStatusDraft> defaults = <TaskMgmtStatusDraft>[
    TaskMgmtStatusDraft(name: '未着手', color: '#6B7280', position: 0),
    TaskMgmtStatusDraft(name: '進行中', color: '#2563EB', position: 1),
    TaskMgmtStatusDraft(
      name: '完了',
      color: '#16A34A',
      position: 2,
      isDone: true,
    ),
  ];

  Map<String, dynamic> toInsertMap({required String userId}) {
    _validateUserId(userId);
    return <String, dynamic>{'user_id': userId.trim(), ...toUpdateMap()};
  }

  Map<String, dynamic> toUpdateMap() {
    _validate();
    return <String, dynamic>{
      'name': name.trim(),
      'color': color.trim(),
      'position': position,
      'is_done': isDone,
    };
  }

  void _validate() {
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }
    if (color.trim().isEmpty) {
      throw ArgumentError.value(color, 'color', 'must not be empty');
    }
    if (position < 0) {
      throw ArgumentError.value(position, 'position', 'must be non-negative');
    }
  }
}

/// A user-owned sprint: a named time box that tasks can be assigned to.
class TaskMgmtSprint {
  const TaskMgmtSprint({
    required this.id,
    required this.userId,
    required this.name,
    this.goal,
    this.startsOn,
    this.endsOn,
    this.status = TaskMgmtSprintStatus.planned,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String name;
  final String? goal;
  final DateTime? startsOn;
  final DateTime? endsOn;
  final TaskMgmtSprintStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Only a planned sprint can be started (Issue #6948).
  bool get canStart => status == TaskMgmtSprintStatus.planned;

  /// Only an active sprint can be completed (Issue #6948).
  bool get canComplete => status == TaskMgmtSprintStatus.active;

  /// Tasks can be assigned to (or unassigned from) a sprint while it is
  /// planned or active; a completed or cancelled sprint is closed
  /// (Issue #6948).
  bool get acceptsTaskAssignments =>
      status == TaskMgmtSprintStatus.planned ||
      status == TaskMgmtSprintStatus.active;

  factory TaskMgmtSprint.fromMap(Map<String, dynamic> row) {
    return TaskMgmtSprint(
      id: _requiredString(row, 'id'),
      userId: _requiredString(row, 'user_id'),
      name: _requiredString(row, 'name'),
      goal: _optionalText(row['goal']),
      startsOn: _nullableDate(row['starts_on']),
      endsOn: _nullableDate(row['ends_on']),
      status: TaskMgmtSprintStatus.fromStorageKey(
        _optionalKey(row['status'], TaskMgmtSprintStatus.planned.storageKey),
      ),
      createdAt: _requiredDate(row, 'created_at'),
      updatedAt: _requiredDate(row, 'updated_at'),
    );
  }

  TaskMgmtSprintDraft toDraft() {
    return TaskMgmtSprintDraft(
      name: name,
      goal: goal,
      startsOn: startsOn,
      endsOn: endsOn,
      status: status,
    );
  }
}

class TaskMgmtSprintDraft {
  const TaskMgmtSprintDraft({
    required this.name,
    this.goal,
    this.startsOn,
    this.endsOn,
    this.status = TaskMgmtSprintStatus.planned,
  });

  final String name;
  final String? goal;
  final DateTime? startsOn;
  final DateTime? endsOn;
  final TaskMgmtSprintStatus status;

  Map<String, dynamic> toInsertMap({required String userId}) {
    _validateUserId(userId);
    return <String, dynamic>{'user_id': userId.trim(), ...toUpdateMap()};
  }

  Map<String, dynamic> toUpdateMap() {
    _validate();
    return <String, dynamic>{
      'name': name.trim(),
      'goal': _optionalText(goal),
      'starts_on': _dateOnly(startsOn),
      'ends_on': _dateOnly(endsOn),
      'status': status.storageKey,
    };
  }

  void _validate() {
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }
    final starts = startsOn;
    final ends = endsOn;
    if (starts != null && ends != null && ends.isBefore(starts)) {
      throw ArgumentError('endsOn must not be before startsOn');
    }
  }
}

/// A user-owned task. [statusId] and [sprintId] reference the user's own
/// statuses and sprints; both are nullable so a task can exist before any
/// status or sprint is defined (the columns are `on delete set null`).
class TaskMgmtTask {
  const TaskMgmtTask({
    required this.id,
    required this.userId,
    required this.title,
    this.description,
    this.statusId,
    this.sprintId,
    this.priority = TaskMgmtPriority.medium,
    this.position = 0,
    this.dueDate,
    this.completedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String title;
  final String? description;
  final String? statusId;
  final String? sprintId;
  final TaskMgmtPriority priority;
  final int position;
  final DateTime? dueDate;
  final DateTime? completedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isCompleted => completedAt != null;

  factory TaskMgmtTask.fromMap(Map<String, dynamic> row) {
    return TaskMgmtTask(
      id: _requiredString(row, 'id'),
      userId: _requiredString(row, 'user_id'),
      title: _requiredString(row, 'title'),
      description: _optionalText(row['description']),
      statusId: _optionalText(row['status_id']),
      sprintId: _optionalText(row['sprint_id']),
      priority: TaskMgmtPriority.fromStorageKey(
        _optionalKey(row['priority'], TaskMgmtPriority.medium.storageKey),
      ),
      position: _nullableInt(row['position']) ?? 0,
      dueDate: _nullableDate(row['due_date']),
      completedAt: _nullableDate(row['completed_at']),
      createdAt: _requiredDate(row, 'created_at'),
      updatedAt: _requiredDate(row, 'updated_at'),
    );
  }

  TaskMgmtTaskDraft toDraft() {
    return TaskMgmtTaskDraft(
      title: title,
      description: description,
      statusId: statusId,
      sprintId: sprintId,
      priority: priority,
      position: position,
      dueDate: dueDate,
      completedAt: completedAt,
    );
  }
}

class TaskMgmtTaskDraft {
  const TaskMgmtTaskDraft({
    required this.title,
    this.description,
    this.statusId,
    this.sprintId,
    this.priority = TaskMgmtPriority.medium,
    this.position = 0,
    this.dueDate,
    this.completedAt,
  });

  final String title;
  final String? description;
  final String? statusId;
  final String? sprintId;
  final TaskMgmtPriority priority;
  final int position;
  final DateTime? dueDate;
  final DateTime? completedAt;

  Map<String, dynamic> toInsertMap({required String userId}) {
    _validateUserId(userId);
    return <String, dynamic>{'user_id': userId.trim(), ...toUpdateMap()};
  }

  Map<String, dynamic> toUpdateMap() {
    _validate();
    return <String, dynamic>{
      'title': title.trim(),
      'description': _optionalText(description),
      'status_id': _optionalText(statusId),
      'sprint_id': _optionalText(sprintId),
      'priority': priority.storageKey,
      'position': position,
      'due_date': _dateOnly(dueDate),
      'completed_at': completedAt?.toUtc().toIso8601String(),
    };
  }

  void _validate() {
    if (title.trim().isEmpty) {
      throw ArgumentError.value(title, 'title', 'must not be empty');
    }
    if (position < 0) {
      throw ArgumentError.value(position, 'position', 'must be non-negative');
    }
  }
}

void _validateUserId(String userId) {
  if (userId.trim().isEmpty) {
    throw ArgumentError.value(userId, 'userId', 'must not be empty');
  }
}

String _requiredString(Map<String, dynamic> row, String key) {
  final value = row[key]?.toString().trim() ?? '';
  if (value.isEmpty) {
    throw FormatException('Missing $key in task management row');
  }
  return value;
}

String _optionalKey(Object? value, String fallback) {
  final key = value?.toString().trim() ?? '';
  return key.isEmpty ? fallback : key;
}

String? _optionalText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

int? _nullableInt(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse(value.toString());
}

DateTime _requiredDate(Map<String, dynamic> row, String key) {
  final value = _nullableDate(row[key]);
  if (value == null) {
    throw FormatException('Missing or invalid $key in task management row');
  }
  return value;
}

DateTime? _nullableDate(Object? value) {
  if (value == null) {
    return null;
  }
  return DateTime.tryParse(value.toString());
}

String? _dateOnly(DateTime? value) {
  if (value == null) {
    return null;
  }
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '${value.year}-$month-$day';
}
