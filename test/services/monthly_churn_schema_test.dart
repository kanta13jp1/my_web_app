import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _migrationPath =
    'supabase/migrations/20261218020000_monthly_churn.sql';
const _definitionPath = 'docs/CHURN_DEFINITION.md';

void main() {
  late String sql;
  late String definition;

  setUpAll(() {
    sql = File(
      _migrationPath,
    ).readAsStringSync().replaceAll('\r\n', '\n').toLowerCase();
    definition = File(
      _definitionPath,
    ).readAsStringSync().replaceAll('\r\n', '\n');
  });

  test('defines the monthly churn query over billing_subscriptions', () {
    expect(sql, contains('function public.get_monthly_churn(p_month date)'));
    expect(sql, contains('month_start date'));
    expect(sql, contains('subscribers_at_start integer'));
    expect(sql, contains('churned_subscribers integer'));
    expect(sql, contains('churn_rate numeric'));
    expect(sql, contains('from public.billing_subscriptions'));
    // Paid subscribers are the pro/team tiers, as in the MRR summary.
    expect(sql, contains("tier in ('pro', 'team')"));
    // A churn event is a cancellation recorded inside the target month.
    expect(sql, contains("status = 'canceled'"));
    expect(sql, contains("date_trunc('month', p_month)"));
    expect(sql, contains('billing_subscriptions_churn_idx'));
  });

  test('keeps the rate undefined when nobody was subscribed at month start',
      () {
    expect(sql, contains('c.at_start > 0'));
    expect(sql, contains('else null'));
    expect(sql, contains('c.churned::numeric / c.at_start::numeric'));
  });

  test('exposes real counts only to admins', () {
    expect(sql, contains('security definer'));
    expect(sql, contains('set search_path = public'));
    expect(sql, contains('public.is_user_admin((select auth.uid()))'));
    expect(
      sql,
      contains('revoke all on function public.get_monthly_churn(date)'),
    );
    expect(
      sql,
      contains(
        'grant execute on function public.get_monthly_churn(date) '
        'to authenticated;',
      ),
    );
  });

  test('definition document fixes the terms the query implements', () {
    expect(definition, contains('subscribers_at_start'));
    expect(definition, contains('churned_subscribers'));
    expect(definition, contains('churn_rate'));
    expect(definition, contains('past_due'));
    expect(definition, contains('cancel_at_period_end'));
    expect(definition, contains('#3639'));
  });
}
