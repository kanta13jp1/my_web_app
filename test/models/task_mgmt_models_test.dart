import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/task_mgmt.dart';

void main() {
  group('TaskMgmtTask', () {
    test('round-trips a fully populated row', () {
      final task = TaskMgmtTask.fromMap(_taskRow());

      expect(task.id, 'task-1');
      expect(task.userId, 'user-a');
      expect(task.title, 'Write the spec');
      expect(task.description, 'Draft the data model section');
      expect(task.statusId, 'status-1');
      expect(task.sprintId, 'sprint-1');
      expect(task.priority, TaskMgmtPriority.high);
      expect(task.position, 3);
      expect(task.dueDate, DateTime(2026, 12, 20));
      expect(task.completedAt, DateTime.utc(2026, 12, 19, 9));
      expect(task.isCompleted, isTrue);

      final draft = task.toDraft();
      expect(draft.title, task.title);
      expect(draft.statusId, task.statusId);
      expect(draft.sprintId, task.sprintId);
      expect(draft.priority, task.priority);
    });

    test('applies column defaults for a minimal row', () {
      final task = TaskMgmtTask.fromMap(<String, dynamic>{
        'id': 'task-2',
        'user_id': 'user-a',
        'title': 'Minimal',
        'created_at': '2026-12-15T00:00:00Z',
        'updated_at': '2026-12-15T00:00:00Z',
      });

      expect(task.priority, TaskMgmtPriority.medium);
      expect(task.position, 0);
      expect(task.statusId, isNull);
      expect(task.sprintId, isNull);
      expect(task.isCompleted, isFalse);
    });

    test('rejects rows without id, user, or title', () {
      expect(
        () => TaskMgmtTask.fromMap(<String, dynamic>{
          'user_id': 'user-a',
          'title': 'No id',
          'created_at': '2026-12-15T00:00:00Z',
          'updated_at': '2026-12-15T00:00:00Z',
        }),
        throwsFormatException,
      );
      expect(
        () => TaskMgmtTask.fromMap(<String, dynamic>{
          'id': 'task-3',
          'user_id': 'user-a',
          'title': '  ',
          'created_at': '2026-12-15T00:00:00Z',
          'updated_at': '2026-12-15T00:00:00Z',
        }),
        throwsFormatException,
      );
    });
  });

  group('TaskMgmtTaskDraft', () {
    test('builds an insert map scoped to the owner', () {
      final map = TaskMgmtTaskDraft(
        title: '  Ship it  ',
        statusId: 'status-1',
        priority: TaskMgmtPriority.low,
        position: 1,
        dueDate: DateTime(2026, 12, 31),
      ).toInsertMap(userId: ' user-a ');

      expect(map['user_id'], 'user-a');
      expect(map['title'], 'Ship it');
      expect(map['status_id'], 'status-1');
      expect(map['sprint_id'], isNull);
      expect(map['priority'], 'low');
      expect(map['due_date'], '2026-12-31');
      expect(map['completed_at'], isNull);
    });

    test('rejects blank titles, negative positions, and blank owners', () {
      expect(
        () => const TaskMgmtTaskDraft(title: ' ').toUpdateMap(),
        throwsArgumentError,
      );
      expect(
        () => const TaskMgmtTaskDraft(title: 'Ok', position: -1).toUpdateMap(),
        throwsArgumentError,
      );
      expect(
        () => const TaskMgmtTaskDraft(title: 'Ok').toInsertMap(userId: ' '),
        throwsArgumentError,
      );
    });
  });

  group('TaskMgmtStatus', () {
    test('round-trips a row and its draft', () {
      final status = TaskMgmtStatus.fromMap(<String, dynamic>{
        'id': 'status-1',
        'user_id': 'user-a',
        'name': '完了',
        'color': '#16A34A',
        'position': 2,
        'is_done': true,
        'created_at': '2026-12-15T00:00:00Z',
        'updated_at': '2026-12-15T00:00:00Z',
      });

      expect(status.name, '完了');
      expect(status.isDone, isTrue);
      final map = status.toDraft().toInsertMap(userId: 'user-a');
      expect(map['name'], '完了');
      expect(map['is_done'], isTrue);
      expect(map['position'], 2);
    });

    test('provides the default status set in column order', () {
      const defaults = TaskMgmtStatusDraft.defaults;

      expect(defaults, hasLength(3));
      expect(defaults.map((d) => d.position), <int>[0, 1, 2]);
      expect(defaults.where((d) => d.isDone), hasLength(1));
      expect(defaults.last.isDone, isTrue);
    });

    test('rejects blank names and negative positions', () {
      expect(
        () => const TaskMgmtStatusDraft(name: '').toUpdateMap(),
        throwsArgumentError,
      );
      expect(
        () => const TaskMgmtStatusDraft(name: 'Ok', position: -1).toUpdateMap(),
        throwsArgumentError,
      );
    });
  });

  group('TaskMgmtSprint', () {
    test('round-trips a row and its draft', () {
      final sprint = TaskMgmtSprint.fromMap(<String, dynamic>{
        'id': 'sprint-1',
        'user_id': 'user-a',
        'name': 'Sprint 1',
        'goal': 'Ship the model',
        'starts_on': '2026-12-15',
        'ends_on': '2026-12-28',
        'status': 'active',
        'created_at': '2026-12-15T00:00:00Z',
        'updated_at': '2026-12-15T00:00:00Z',
      });

      expect(sprint.status, TaskMgmtSprintStatus.active);
      expect(sprint.startsOn, DateTime(2026, 12, 15));
      final map = sprint.toDraft().toInsertMap(userId: 'user-a');
      expect(map['starts_on'], '2026-12-15');
      expect(map['ends_on'], '2026-12-28');
      expect(map['status'], 'active');
    });

    test('rejects an end date before the start date', () {
      expect(
        () => TaskMgmtSprintDraft(
          name: 'Broken',
          startsOn: DateTime(2026, 12, 28),
          endsOn: DateTime(2026, 12, 15),
        ).toUpdateMap(),
        throwsArgumentError,
      );
    });

    test('rejects unknown enum storage keys', () {
      expect(
        () => TaskMgmtSprintStatus.fromStorageKey('archived'),
        throwsFormatException,
      );
      expect(
        () => TaskMgmtPriority.fromStorageKey('urgent'),
        throwsFormatException,
      );
    });
  });
}

Map<String, dynamic> _taskRow() {
  return <String, dynamic>{
    'id': 'task-1',
    'user_id': 'user-a',
    'title': 'Write the spec',
    'description': 'Draft the data model section',
    'status_id': 'status-1',
    'sprint_id': 'sprint-1',
    'priority': 'high',
    'position': 3,
    'due_date': '2026-12-20',
    'completed_at': '2026-12-19T09:00:00Z',
    'created_at': '2026-12-15T00:00:00Z',
    'updated_at': '2026-12-15T00:00:00Z',
  };
}
