import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _columnsMigrationPath =
    'supabase/migrations/20261213034500_add_investment_asset_account_type_and_dividend.sql';
const _ordersMigrationPath =
    'supabase/migrations/20261213034600_create_investment_orders.sql';
const _summariesMigrationPath =
    'supabase/migrations/20261213034700_create_investment_account_summaries.sql';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('investment asset account type and dividend migration', () {
    late final String sql;

    setUpAll(() {
      sql = _read(_columnsMigrationPath);
    });

    test('adds account_type with a tokutei default for existing rows', () {
      expect(
        sql,
        contains(
          "add column if not exists account_type text not null default 'tokutei'",
        ),
      );
      expect(
        sql,
        contains("check (account_type in ('tokutei', 'nisa', 'ippan'))"),
      );
    });

    test('adds a nullable non-negative per-share dividend column', () {
      expect(
        sql,
        contains(
          'add column if not exists annual_dividend_per_share_jpy numeric(20, 4)',
        ),
      );
      expect(
        sql,
        contains(
          'check (annual_dividend_per_share_jpy is null\n'
          '      or annual_dividend_per_share_jpy >= 0)',
        ),
      );
    });
  });

  group('investment orders schema migration', () {
    late final String sql;

    setUpAll(() {
      sql = _read(_ordersMigrationPath);
    });

    test('defines orders with lifecycle and reflection fields', () {
      final block = _createTableBlock(sql, 'investment_orders');

      expect(block, contains('id uuid primary key default gen_random_uuid()'));
      expect(
        block,
        contains('user_id uuid not null references auth.users(id)'),
      );
      expect(block, contains('ticker text not null'));
      expect(block, contains("side text not null default 'buy'"));
      expect(
        block,
        contains("order_kind text not null default 'petit_market'"),
      );
      expect(block, contains('quantity numeric(28, 8) not null'));
      expect(
        block,
        contains("account_type text not null default 'tokutei'"),
      );
      expect(block, contains("status text not null default 'reserved'"));
      expect(block, contains('ordered_on date not null'));
      expect(block, contains('execution_date date'));
      expect(block, contains('executed_price_jpy numeric(20, 4)'));
      expect(block, contains('fee_jpy numeric(20, 4) not null default 0'));
      expect(block, contains('applied_at timestamptz'));
    });

    test('enforces status, side, and price guards', () {
      final block = _createTableBlock(sql, 'investment_orders');

      expect(block, contains("check (side in ('buy', 'sell'))"));
      expect(
        block,
        contains("check (status in ('reserved', 'executed', 'cancelled'))"),
      );
      expect(
        block,
        contains("check (account_type in ('tokutei', 'nisa', 'ippan'))"),
      );
      expect(block, contains('check (quantity > 0)'));
      expect(block, contains('check (fee_jpy >= 0)'));
      expect(
        block,
        contains(
          "check (status <> 'executed' or executed_price_jpy is not null)",
        ),
      );
      expect(
        block,
        contains("check (applied_at is null or status = 'executed')"),
      );
    });

    test('enables owner-only RLS for authenticated users', () {
      expect(
        sql,
        contains(
          'alter table public.investment_orders enable row level security;',
        ),
      );

      for (final operation in ['select', 'insert', 'update', 'delete']) {
        expect(
          sql,
          contains('create policy investment_orders_${operation}_own'),
        );
        expect(sql, contains('for $operation\nto authenticated'));
      }

      expect(sql, contains('using (auth.uid() = user_id)'));
      expect(sql, contains('with check (auth.uid() = user_id)'));
    });

    test('touches updated_at through a table-specific trigger', () {
      expect(
        sql,
        contains(
          'create or replace function public.set_investment_orders_updated_at()',
        ),
      );
      expect(sql, contains('create trigger investment_orders_updated_at'));
      expect(
        sql,
        contains(
          'for each row execute function public.set_investment_orders_updated_at();',
        ),
      );
    });
  });

  group('investment account summaries schema migration', () {
    late final String sql;

    setUpAll(() {
      sql = _read(_summariesMigrationPath);
    });

    test('defines one summary row per user and broker', () {
      final block = _createTableBlock(sql, 'investment_account_summaries');

      expect(block, contains('id uuid primary key default gen_random_uuid()'));
      expect(
        block,
        contains('user_id uuid not null references auth.users(id)'),
      );
      expect(block, contains('broker_label text not null'));
      expect(block, contains('cash_jpy numeric(20, 4)'));
      expect(block, contains('buying_power_jpy numeric(20, 4)'));
      expect(block, contains('funding_amount_jpy numeric(20, 4)'));
      expect(block, contains('funding_day_of_month int'));
      expect(block, contains('next_funding_date date'));
      expect(block, contains('recorded_at timestamptz not null default now()'));
      expect(block, contains('unique (user_id, broker_label)'));
    });

    test('enforces non-negative amounts and funding day range', () {
      final block = _createTableBlock(sql, 'investment_account_summaries');

      expect(block, contains('check (cash_jpy is null or cash_jpy >= 0)'));
      expect(
        block,
        contains('check (buying_power_jpy is null or buying_power_jpy >= 0)'),
      );
      expect(
        block,
        contains(
          'check (funding_day_of_month is null\n'
          '      or (funding_day_of_month >= 1 and funding_day_of_month <= 31))',
        ),
      );
    });

    test('enables owner-only RLS for authenticated users', () {
      expect(
        sql,
        contains(
          'alter table public.investment_account_summaries enable row level security;',
        ),
      );

      for (final operation in ['select', 'insert', 'update', 'delete']) {
        expect(
          sql,
          contains(
            'create policy investment_account_summaries_${operation}_own',
          ),
        );
        expect(sql, contains('for $operation\nto authenticated'));
      }

      expect(sql, contains('using (auth.uid() = user_id)'));
      expect(sql, contains('with check (auth.uid() = user_id)'));
    });

    test('touches updated_at through a table-specific trigger', () {
      expect(
        sql,
        contains(
          'create or replace function public.set_investment_account_summaries_updated_at()',
        ),
      );
      expect(
        sql,
        contains('create trigger investment_account_summaries_updated_at'),
      );
      expect(
        sql,
        contains(
          'for each row execute function public.set_investment_account_summaries_updated_at();',
        ),
      );
    });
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
