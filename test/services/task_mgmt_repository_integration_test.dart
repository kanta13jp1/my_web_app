import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_web_app/models/task_mgmt.dart';
import 'package:my_web_app/services/task_mgmt_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('SupabaseTaskMgmtRepository PostgREST integration', () {
    test('reads only the requested user tasks with its authenticated JWT',
        () async {
      late http.Request captured;
      final repository = _repository((request) async {
        captured = request;
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[_taskRow()]),
          200,
          headers: const {'content-type': 'application/json'},
          request: request,
        );
      });

      final tasks = await repository.fetchTasksByUser(userId: ' user-a ');

      expect(tasks.single.id, 'task-1');
      expect(tasks.single.statusId, 'status-1');
      expect(captured.method, 'GET');
      expect(captured.url.path, '/rest/v1/task_mgmt_tasks');
      expect(captured.url.queryParameters['user_id'], 'eq.user-a');
      expect(
        captured.url.queryParameters['order'],
        'position.asc.nullslast,id.asc.nullslast',
      );
      expect(captured.url.queryParameters['offset'], '0');
      expect(captured.url.queryParameters['limit'], '1000');
      expect(captured.headers['authorization'], 'Bearer user-a-jwt');
    });

    test('creates tasks with the authenticated owner id', () async {
      late http.Request captured;
      final repository = _repository((request) async {
        captured = request;
        return http.Response(
          jsonEncode(_taskRow()),
          201,
          headers: const {'content-type': 'application/json'},
          request: request,
        );
      });

      final created = await repository.createTask(
        userId: ' user-a ',
        draft: _taskDraft(),
      );

      final payload = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(created.userId, 'user-a');
      expect(captured.method, 'POST');
      expect(captured.url.path, '/rest/v1/task_mgmt_tasks');
      expect(payload['user_id'], 'user-a');
      expect(payload['title'], 'Write the spec');
      expect(payload['status_id'], 'status-1');
      expect(payload['sprint_id'], 'sprint-1');
      expect(captured.headers['authorization'], 'Bearer user-a-jwt');
    });

    test('scopes task update and delete mutations to both task and owner',
        () async {
      final captured = <http.Request>[];
      final repository = _repository((request) async {
        captured.add(request);
        if (request.method == 'PATCH') {
          return http.Response(
            jsonEncode(_taskRow(title: 'Updated title')),
            200,
            headers: const {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response('', 204, request: request);
      });

      final updated = await repository.updateTask(
        userId: ' user-a ',
        taskId: ' task-1 ',
        draft: _taskDraft(title: 'Updated title'),
      );
      await repository.deleteTask(userId: ' user-a ', taskId: ' task-1 ');

      expect(updated.title, 'Updated title');
      expect(captured, hasLength(2));
      for (final request in captured) {
        expect(request.url.queryParameters['id'], 'eq.task-1');
        expect(request.url.queryParameters['user_id'], 'eq.user-a');
        expect(request.headers['authorization'], 'Bearer user-a-jwt');
      }
      expect(captured[0].method, 'PATCH');
      expect(captured[1].method, 'DELETE');
    });

    test('delete by another user does not remove the owner task', () async {
      final store = <String, Map<String, dynamic>>{'task-1': _taskRow()};
      final repository = _repository((request) async {
        if (request.method == 'GET') {
          final owner = request.url.queryParameters['user_id'];
          final rows = store.values
              .where((row) => 'eq.${row['user_id']}' == owner)
              .toList();
          return http.Response(
            jsonEncode(rows),
            200,
            headers: const {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.method == 'DELETE') {
          final id = request.url.queryParameters['id']!.substring(3);
          final owner = request.url.queryParameters['user_id'];
          final existing = store[id];
          if (existing != null && 'eq.${existing['user_id']}' == owner) {
            store.remove(id);
          }
          return http.Response('', 204, request: request);
        }
        return http.Response('not found', 404, request: request);
      });

      await repository.deleteTask(userId: 'user-b', taskId: 'task-1');
      final stillThere = await repository.fetchTasksByUser(userId: 'user-a');
      expect(stillThere.map((task) => task.id), <String>['task-1']);

      await repository.deleteTask(userId: 'user-a', taskId: 'task-1');
      final afterOwnerDelete =
          await repository.fetchTasksByUser(userId: 'user-a');
      expect(afterOwnerDelete, isEmpty);
    });

    test('runs the full task CRUD cycle against the persistence layer',
        () async {
      final store = <String, Map<String, dynamic>>{};
      final repository = _repository((request) async {
        final path = request.url.path;
        if (path.endsWith('/task_mgmt_tasks')) {
          if (request.method == 'POST') {
            final payload = jsonDecode(request.body) as Map<String, dynamic>;
            final row = <String, dynamic>{
              ...payload,
              'id': 'task-new',
              'created_at': '2026-12-15T00:00:00Z',
              'updated_at': '2026-12-15T00:00:00Z',
            };
            store['task-new'] = row;
            return http.Response(
              jsonEncode(row),
              201,
              headers: const {'content-type': 'application/json'},
              request: request,
            );
          }
          if (request.method == 'GET') {
            final owner = request.url.queryParameters['user_id'];
            final rows = store.values
                .where((row) => 'eq.${row['user_id']}' == owner)
                .toList();
            return http.Response(
              jsonEncode(rows),
              200,
              headers: const {'content-type': 'application/json'},
              request: request,
            );
          }
          if (request.method == 'PATCH') {
            final id = request.url.queryParameters['id']!.substring(3);
            final owner = request.url.queryParameters['user_id'];
            final existing = store[id];
            if (existing == null || 'eq.${existing['user_id']}' != owner) {
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'code': 'PGRST116',
                  'details': 'The result contains 0 rows',
                  'hint': null,
                  'message':
                      'JSON object requested, multiple (or no) rows returned',
                }),
                406,
                headers: const {'content-type': 'application/json'},
                request: request,
              );
            }
            final payload = jsonDecode(request.body) as Map<String, dynamic>;
            final row = <String, dynamic>{...existing, ...payload};
            store[id] = row;
            return http.Response(
              jsonEncode(row),
              200,
              headers: const {'content-type': 'application/json'},
              request: request,
            );
          }
          if (request.method == 'DELETE') {
            final id = request.url.queryParameters['id']!.substring(3);
            final owner = request.url.queryParameters['user_id'];
            final existing = store[id];
            if (existing != null && 'eq.${existing['user_id']}' == owner) {
              store.remove(id);
            }
            return http.Response('', 204, request: request);
          }
        }
        return http.Response('not found', 404, request: request);
      });

      final created = await repository.createTask(
        userId: 'user-a',
        draft: _taskDraft(),
      );
      expect(created.id, 'task-new');

      final listed = await repository.fetchTasksByUser(userId: 'user-a');
      expect(listed.map((task) => task.id), <String>['task-new']);
      final otherUser = await repository.fetchTasksByUser(userId: 'user-b');
      expect(otherUser, isEmpty);

      final updated = await repository.updateTask(
        userId: 'user-a',
        taskId: created.id,
        draft: _taskDraft(
          title: 'Done task',
          completedAt: DateTime.utc(2026, 12, 15, 12),
        ),
      );
      expect(updated.title, 'Done task');
      expect(updated.isCompleted, isTrue);

      await repository.deleteTask(userId: 'user-a', taskId: created.id);
      final afterDelete = await repository.fetchTasksByUser(userId: 'user-a');
      expect(afterDelete, isEmpty);
    });

    test('creates and lists statuses and sprints for the owner', () async {
      final captured = <http.Request>[];
      final repository = _repository((request) async {
        captured.add(request);
        if (request.url.path.endsWith('/task_mgmt_statuses')) {
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode(_statusRow()),
              201,
              headers: const {'content-type': 'application/json'},
              request: request,
            );
          }
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[_statusRow()]),
            200,
            headers: const {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.url.path.endsWith('/task_mgmt_sprints')) {
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode(_sprintRow()),
              201,
              headers: const {'content-type': 'application/json'},
              request: request,
            );
          }
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[_sprintRow()]),
            200,
            headers: const {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response('not found', 404, request: request);
      });

      final status = await repository.createStatus(
        userId: 'user-a',
        draft: const TaskMgmtStatusDraft(name: '進行中', position: 1),
      );
      expect(status.id, 'status-1');

      final statuses = await repository.fetchStatusesByUser(userId: 'user-a');
      expect(statuses.single.name, '進行中');

      final sprint = await repository.createSprint(
        userId: 'user-a',
        draft: TaskMgmtSprintDraft(
          name: 'Sprint 1',
          startsOn: DateTime(2026, 12, 15),
          endsOn: DateTime(2026, 12, 28),
          status: TaskMgmtSprintStatus.active,
        ),
      );
      expect(sprint.status, TaskMgmtSprintStatus.active);

      final sprints = await repository.fetchSprintsByUser(userId: 'user-a');
      expect(sprints.single.name, 'Sprint 1');

      for (final request in captured) {
        expect(request.headers['authorization'], 'Bearer user-a-jwt');
        if (request.method == 'POST') {
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          expect(payload['user_id'], 'user-a');
        }
        if (request.method == 'GET') {
          expect(request.url.queryParameters['user_id'], 'eq.user-a');
        }
      }
    });

    test('scopes status and sprint mutations to the owner', () async {
      final captured = <http.Request>[];
      final repository = _repository((request) async {
        captured.add(request);
        if (request.method == 'PATCH') {
          final isStatus = request.url.path.endsWith('/task_mgmt_statuses');
          return http.Response(
            jsonEncode(isStatus ? _statusRow() : _sprintRow()),
            200,
            headers: const {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response('', 204, request: request);
      });

      await repository.updateStatus(
        userId: 'user-a',
        statusId: 'status-1',
        draft: const TaskMgmtStatusDraft(name: '進行中', position: 1),
      );
      await repository.deleteStatus(userId: 'user-a', statusId: 'status-1');
      await repository.updateSprint(
        userId: 'user-a',
        sprintId: 'sprint-1',
        draft: const TaskMgmtSprintDraft(name: 'Sprint 1'),
      );
      await repository.deleteSprint(userId: 'user-a', sprintId: 'sprint-1');

      expect(captured, hasLength(4));
      for (final request in captured) {
        expect(request.url.queryParameters['user_id'], 'eq.user-a');
        expect(request.headers['authorization'], 'Bearer user-a-jwt');
      }
      expect(captured[0].url.queryParameters['id'], 'eq.status-1');
      expect(captured[2].url.queryParameters['id'], 'eq.sprint-1');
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

TaskMgmtTaskDraft _taskDraft({
  String title = 'Write the spec',
  DateTime? completedAt,
}) {
  return TaskMgmtTaskDraft(
    title: title,
    description: 'Draft the data model section',
    statusId: 'status-1',
    sprintId: 'sprint-1',
    priority: TaskMgmtPriority.high,
    position: 0,
    dueDate: DateTime(2026, 12, 20),
    completedAt: completedAt,
  );
}

Map<String, dynamic> _taskRow({String title = 'Write the spec'}) {
  return <String, dynamic>{
    'id': 'task-1',
    'user_id': 'user-a',
    'title': title,
    'description': 'Draft the data model section',
    'status_id': 'status-1',
    'sprint_id': 'sprint-1',
    'priority': 'high',
    'position': 0,
    'due_date': '2026-12-20',
    'completed_at': null,
    'created_at': '2026-12-15T00:00:00Z',
    'updated_at': '2026-12-15T00:00:00Z',
  };
}

Map<String, dynamic> _statusRow() {
  return <String, dynamic>{
    'id': 'status-1',
    'user_id': 'user-a',
    'name': '進行中',
    'color': '#2563EB',
    'position': 1,
    'is_done': false,
    'created_at': '2026-12-15T00:00:00Z',
    'updated_at': '2026-12-15T00:00:00Z',
  };
}

Map<String, dynamic> _sprintRow() {
  return <String, dynamic>{
    'id': 'sprint-1',
    'user_id': 'user-a',
    'name': 'Sprint 1',
    'goal': null,
    'starts_on': '2026-12-15',
    'ends_on': '2026-12-28',
    'status': 'active',
    'created_at': '2026-12-15T00:00:00Z',
    'updated_at': '2026-12-15T00:00:00Z',
  };
}
