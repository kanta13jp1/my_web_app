import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _migrationPath =
    'supabase/migrations/20261215160000_create_task_mgmt_tables.sql';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('task management schema migration', () {
    late final String sql;

    setUpAll(() {
      sql = _read(_migrationPath);
    });

    test('defines statuses with ordering and a done flag', () {
      final block = _createTableBlock(sql, 'task_mgmt_statuses');

      expect(block, contains('id uuid primary key default gen_random_uuid()'));
      expect(
        block,
        contains('user_id uuid not null references auth.users(id)'),
      );
      expect(block, contains('name text not null'));
      expect(block, contains("color text not null default '#6B7280'"));
      expect(block, contains('position int not null default 0'));
      expect(block, contains('is_done boolean not null default false'));
      expect(block, contains('unique (user_id, name)'));
      expect(block, contains('check (length(btrim(name)) > 0)'));
      expect(block, contains('check (position >= 0)'));
    });

    test('defines sprints with a lifecycle status and date range guard', () {
      final block = _createTableBlock(sql, 'task_mgmt_sprints');

      expect(block, contains('id uuid primary key default gen_random_uuid()'));
      expect(
        block,
        contains('user_id uuid not null references auth.users(id)'),
      );
      expect(block, contains('name text not null'));
      expect(block, contains('starts_on date'));
      expect(block, contains('ends_on date'));
      expect(block, contains("status text not null default 'planned'"));
      expect(
        block,
        contains(
          "check (status in ('planned', 'active', 'completed', 'cancelled'))",
        ),
      );
      expect(
        block,
        contains(
          'check (starts_on is null or ends_on is null or ends_on >= starts_on)',
        ),
      );
    });

    test('defines tasks referencing the owner statuses and sprints', () {
      final block = _createTableBlock(sql, 'task_mgmt_tasks');

      expect(block, contains('id uuid primary key default gen_random_uuid()'));
      expect(
        block,
        contains('user_id uuid not null references auth.users(id)'),
      );
      expect(block, contains('title text not null'));
      expect(
        block,
        contains(
          'status_id uuid references public.task_mgmt_statuses(id) on delete set null',
        ),
      );
      expect(
        block,
        contains(
          'sprint_id uuid references public.task_mgmt_sprints(id) on delete set null',
        ),
      );
      expect(block, contains("priority text not null default 'medium'"));
      expect(block, contains("check (priority in ('high', 'medium', 'low'))"));
      expect(block, contains('position int not null default 0'));
      expect(block, contains('due_date date'));
      expect(block, contains('completed_at timestamptz'));
      expect(block, contains('check (length(btrim(title)) > 0)'));
    });

    test('is additive only and does not alter existing tables', () {
      expect(sql, isNot(contains('drop table')));
      expect(sql, isNot(contains('alter table public.wbs_tasks')));
      expect(sql, isNot(contains('alter table public.wbs_milestones')));
      expect(sql, isNot(contains('create table if not exists public.tasks')));
    });

    for (final table in <String>[
      'task_mgmt_statuses',
      'task_mgmt_sprints',
      'task_mgmt_tasks',
    ]) {
      test('enables owner-only RLS for $table', () {
        expect(
          sql,
          contains('alter table public.$table enable row level security;'),
        );

        for (final operation in <String>[
          'select',
          'insert',
          'update',
          'delete',
        ]) {
          expect(sql, contains('create policy ${table}_${operation}_own'));
          expect(sql, contains('for $operation\nto authenticated'));
        }

        expect(sql, contains('using (auth.uid() = user_id)'));
        expect(sql, contains('with check (auth.uid() = user_id)'));
      });

      test(
        'touches updated_at through a table-specific trigger for $table',
        () {
          expect(
            sql,
            contains(
              'create or replace function public.set_${table}_updated_at()',
            ),
          );
          expect(sql, contains('create trigger ${table}_updated_at'));
          expect(
            sql,
            contains(
              'for each row execute function public.set_${table}_updated_at();',
            ),
          );
        },
      );
    }
  });
}

String _createTableBlock(String sql, String table) {
  final start = sql.indexOf('create table if not exists public.$table');
  expect(start, isNonNegative, reason: 'missing create table for $table');

  final end = sql.indexOf('\n);', start);
  expect(
    end,
    isNonNegative,
    reason: 'missing create table terminator for $table',
  );

  return sql.substring(start, end);
}
