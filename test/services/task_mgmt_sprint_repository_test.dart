import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_web_app/models/task_mgmt.dart';
import 'package:my_web_app/services/task_mgmt_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('SupabaseTaskMgmtRepository sprint operations (Issue #6948)', () {
    test('runs the sprint lifecycle planned to active to completed',
        () async {
      final store = _Store();
      final repository = _repository(store.handle);

      final created = await repository.createSprint(
        userId: 'user-a',
        draft: TaskMgmtSprintDraft(
          name: 'Sprint 1',
          startsOn: DateTime(2026, 12, 16),
          endsOn: DateTime(2026, 12, 29),
        ),
      );
      expect(created.status, TaskMgmtSprintStatus.planned);

      final started = await repository.startSprint(
        userId: 'user-a',
        sprintId: created.id,
      );
      expect(started.status, TaskMgmtSprintStatus.active);
      expect(started.name, 'Sprint 1');
      expect(started.startsOn, DateTime(2026, 12, 16));
      expect(started.endsOn, DateTime(2026, 12, 29));

      final completed = await repository.completeSprint(
        userId: 'user-a',
        sprintId: created.id,
      );
      expect(completed.status, TaskMgmtSprintStatus.completed);

      final sprints = await repository.fetchSprintsByUser(userId: 'user-a');
      expect(sprints.single.status, TaskMgmtSprintStatus.completed);
    });

    test('rejects invalid sprint transitions', () async {
      final store = _Store();
      final repository = _repository(store.handle);

      final planned = await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(name: 'Planned sprint'),
      );
      await expectLater(
        repository.completeSprint(userId: 'user-a', sprintId: planned.id),
        throwsStateError,
      );

      final active = await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(
          name: 'Active sprint',
          status: TaskMgmtSprintStatus.active,
        ),
      );
      await expectLater(
        repository.startSprint(userId: 'user-a', sprintId: active.id),
        throwsStateError,
      );

      final completed = await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(
          name: 'Completed sprint',
          status: TaskMgmtSprintStatus.completed,
        ),
      );
      await expectLater(
        repository.startSprint(userId: 'user-a', sprintId: completed.id),
        throwsStateError,
      );
      await expectLater(
        repository.completeSprint(userId: 'user-a', sprintId: completed.id),
        throwsStateError,
      );

      await expectLater(
        repository.startSprint(userId: 'user-a', sprintId: 'missing'),
        throwsStateError,
      );
    });

    test('scopes sprint transitions to the owner', () async {
      final store = _Store();
      final repository = _repository(store.handle);

      final sprint = await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(name: 'Sprint 1'),
      );

      await expectLater(
        repository.startSprint(userId: 'user-b', sprintId: sprint.id),
        throwsStateError,
      );

      final sprints = await repository.fetchSprintsByUser(userId: 'user-a');
      expect(sprints.single.status, TaskMgmtSprintStatus.planned);
    });

    test('assigns, lists, and unassigns sprint tasks', () async {
      final store = _Store();
      final repository = _repository(store.handle);

      final sprint = await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(name: 'Sprint 1'),
      );
      final otherSprint = await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(name: 'Sprint 2'),
      );
      final assigned = await repository.createTask(
        userId: 'user-a',
        draft: const TaskMgmtTaskDraft(title: 'Assigned task'),
      );
      final other = await repository.createTask(
        userId: 'user-a',
        draft: const TaskMgmtTaskDraft(title: 'Other task'),
      );

      final result = await repository.assignTaskToSprint(
        userId: 'user-a',
        taskId: assigned.id,
        sprintId: sprint.id,
      );
      expect(result.sprintId, sprint.id);
      await repository.assignTaskToSprint(
        userId: 'user-a',
        taskId: other.id,
        sprintId: otherSprint.id,
      );

      final sprintTasks = await repository.fetchTasksBySprint(
        userId: 'user-a',
        sprintId: sprint.id,
      );
      expect(sprintTasks.map((task) => task.id), <String>[assigned.id]);

      final unassigned = await repository.unassignTaskFromSprint(
        userId: 'user-a',
        taskId: assigned.id,
      );
      expect(unassigned.sprintId, isNull);

      final afterUnassign = await repository.fetchTasksBySprint(
        userId: 'user-a',
        sprintId: sprint.id,
      );
      expect(afterUnassign, isEmpty);
    });

    test('rejects assignment to a completed sprint or another user sprint',
        () async {
      final store = _Store();
      final repository = _repository(store.handle);

      final completed = await repository.createSprint(
        userId: 'user-a',
        draft: const TaskMgmtSprintDraft(
          name: 'Completed sprint',
          status: TaskMgmtSprintStatus.completed,
        ),
      );
      final task = await repository.createTask(
        userId: 'user-a',
        draft: const TaskMgmtTaskDraft(title: 'Task'),
      );

      await expectLater(
        repository.assignTaskToSprint(
          userId: 'user-a',
          taskId: task.id,
          sprintId: completed.id,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.assignTaskToSprint(
          userId: 'user-b',
          taskId: task.id,
          sprintId: completed.id,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.unassignTaskFromSprint(
          userId: 'user-b',
          taskId: task.id,
        ),
        throwsStateError,
      );

      final tasks = await repository.fetchTasksByUser(userId: 'user-a');
      expect(tasks.single.sprintId, isNull);
    });
  });
}

SupabaseTaskMgmtRepository _repository(
  Future<http.Response> Function(http.Request request) handler,
) {
  final client = SupabaseClient(
    'https://example.supabase.co',
    'test-anon-key',
    accessToken: () async => 'user-a-jwt',
    httpClient: MockClient(handler),
  );
  return SupabaseTaskMgmtRepository(client: client);
}

/// Minimal in-memory PostgREST stand-in for the task_mgmt tables,
/// honouring the `eq.` filters the repository sends.
class _Store {
  final Map<String, Map<String, dynamic>> _sprints =
      <String, Map<String, dynamic>>{};
  final Map<String, Map<String, dynamic>> _tasks =
      <String, Map<String, dynamic>>{};
  int _nextSprintId = 1;
  int _nextTaskId = 1;

  Future<http.Response> handle(http.Request request) async {
    final isSprints = request.url.path.endsWith('/task_mgmt_sprints');
    final isTasks = request.url.path.endsWith('/task_mgmt_tasks');
    if (!isSprints && !isTasks) {
      return http.Response('not found', 404, request: request);
    }
    final store = isSprints ? _sprints : _tasks;

    if (request.method == 'POST') {
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      final id = isSprints
          ? 'sprint-${_nextSprintId++}'
          : 'task-${_nextTaskId++}';
      final row = <String, dynamic>{
        ...payload,
        'id': id,
        'created_at': '2026-12-16T00:00:00Z',
        'updated_at': '2026-12-16T00:00:00Z',
      };
      store[id] = row;
      return http.Response(
        jsonEncode(row),
        201,
        headers: const {'content-type': 'application/json'},
        request: request,
      );
    }

    if (request.method == 'GET') {
      final rows = store.values.where((row) => _matches(request, row)).toList();
      return http.Response(
        jsonEncode(rows),
        200,
        headers: const {'content-type': 'application/json'},
        request: request,
      );
    }

    if (request.method == 'PATCH') {
      final id = _eqValue(request, 'id');
      final existing = id == null ? null : store[id];
      if (existing == null || !_matches(request, existing)) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'code': 'PGRST116',
            'details': 'The result contains 0 rows',
            'hint': null,
            'message': 'JSON object requested, multiple (or no) rows returned',
          }),
          406,
          headers: const {'content-type': 'application/json'},
          request: request,
        );
      }
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      final row = <String, dynamic>{...existing, ...payload};
      store[existing['id'] as String] = row;
      return http.Response(
        jsonEncode(row),
        200,
        headers: const {'content-type': 'application/json'},
        request: request,
      );
    }

    if (request.method == 'DELETE') {
      final id = _eqValue(request, 'id');
      final existing = id == null ? null : store[id];
      if (existing != null && _matches(request, existing)) {
        store.remove(id);
      }
      return http.Response('', 204, request: request);
    }

    return http.Response('not found', 404, request: request);
  }

  bool _matches(http.Request request, Map<String, dynamic> row) {
    for (final key in <String>['user_id', 'id', 'sprint_id']) {
      final expected = _eqValue(request, key);
      if (expected != null && row[key]?.toString() != expected) {
        return false;
      }
    }
    return true;
  }

  String? _eqValue(http.Request request, String key) {
    final raw = request.url.queryParameters[key];
    if (raw == null) {
      return null;
    }
    return raw.startsWith('eq.') ? raw.substring(3) : raw;
  }
}
