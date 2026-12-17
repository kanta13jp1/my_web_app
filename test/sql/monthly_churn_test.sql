\set ON_ERROR_STOP on
-- Disposable PostgreSQL only: minimal Supabase auth fixture, no live endpoint.
-- Verifies public.get_monthly_churn(date) from
-- supabase/migrations/20261218020000_monthly_churn.sql against the worked
-- example in docs/CHURN_DEFINITION.md.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;
create schema auth;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
grant usage on schema auth to anon, authenticated;
grant usage on schema public to anon, authenticated;

-- Minimal billing_subscriptions (same columns the churn query reads).
create table public.billing_subscriptions (
  user_id uuid primary key references auth.users(id) on delete cascade,
  tier text not null default 'free'
    check (tier in ('free', 'pro', 'team')),
  status text not null default 'active'
    check (status in ('active', 'past_due', 'canceled', 'trialing', 'incomplete')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Admin fixture: exactly one admin user id.
create function public.is_user_admin(check_user_id uuid)
returns boolean language sql stable as $$
  select check_user_id = '00000000-0000-0000-0000-0000000000a1'::uuid;
$$;

\ir ../../supabase/migrations/20261218020000_monthly_churn.sql

create function public.test_assert(ok boolean, label text)
returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'ASSERTION: %', label; end if; end $$;
create function public.test_denied(statement text, expected_state text)
returns void language plpgsql as $$
begin
  execute statement;
  raise exception 'Expected rejection: %', statement;
exception when others then
  if sqlstate <> expected_state then raise; end if;
end $$;

insert into auth.users values
  ('00000000-0000-0000-0000-0000000000a1'),
  ('00000000-0000-0000-0000-0000000000a2'),
  ('10000000-0000-0000-0000-000000000001'),
  ('10000000-0000-0000-0000-000000000002'),
  ('10000000-0000-0000-0000-000000000003'),
  ('10000000-0000-0000-0000-000000000004'),
  ('10000000-0000-0000-0000-000000000005'),
  ('10000000-0000-0000-0000-000000000006'),
  ('10000000-0000-0000-0000-000000000007'),
  ('10000000-0000-0000-0000-000000000008');

-- Fixture rows (docs/CHURN_DEFINITION.md worked example, January 2026):
--  1 pro  active    joined 2025-12, stays
--  2 pro  canceled  joined 2025-12, churns in Jan
--  3 pro  canceled  joined 2025-11, already churned in Dec (never at Jan start)
--  4 free canceled  joined 2025-12, churns in Jan but free tier: excluded
--  5 pro  active    joined in Jan (not at Jan start, at Feb start)
--  6 team canceled  joined 2025-12, churns in Jan
--  7 pro  canceled  joined 2025-12, churns in Feb (at Jan and Feb start)
--  8 pro  past_due  joined 2025-12, past_due is not churn
insert into public.billing_subscriptions
  (user_id, tier, status, created_at, updated_at) values
  ('10000000-0000-0000-0000-000000000001', 'pro',  'active',
   '2025-12-10T00:00:00Z', '2025-12-10T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000002', 'pro',  'canceled',
   '2025-12-05T00:00:00Z', '2026-01-15T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000003', 'pro',  'canceled',
   '2025-11-20T00:00:00Z', '2025-12-20T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000004', 'free', 'canceled',
   '2025-12-01T00:00:00Z', '2026-01-10T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000005', 'pro',  'active',
   '2026-01-20T00:00:00Z', '2026-01-20T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000006', 'team', 'canceled',
   '2025-12-15T00:00:00Z', '2026-01-31T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000007', 'pro',  'canceled',
   '2025-12-01T00:00:00Z', '2026-02-10T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000008', 'pro',  'past_due',
   '2025-12-01T00:00:00Z', '2026-01-05T00:00:00Z');

-- Call as the admin user.
select set_config('request.jwt.claim.sub',
  '00000000-0000-0000-0000-0000000000a1', false);

-- January 2026: at start = rows 1,2,6,7,8 = 5; churned = rows 2,6 = 2; rate 0.4.
select test_assert(
  (select month_start from public.get_monthly_churn(DATE '2026-01-01'))
    = DATE '2026-01-01', 'jan month_start');
select test_assert(
  (select subscribers_at_start from public.get_monthly_churn(DATE '2026-01-01'))
    = 5, 'jan subscribers_at_start');
select test_assert(
  (select churned_subscribers from public.get_monthly_churn(DATE '2026-01-01'))
    = 2, 'jan churned_subscribers');
select test_assert(
  (select churn_rate from public.get_monthly_churn(DATE '2026-01-01'))
    = 0.4::numeric, 'jan churn_rate');

-- Any date inside the month gives the same result.
select test_assert(
  (select churn_rate from public.get_monthly_churn(DATE '2026-01-20'))
    = 0.4::numeric, 'any date in month');

-- February 2026: at start = rows 1,5,7,8 = 4; churned = row 7 = 1; rate 0.25.
select test_assert(
  (select subscribers_at_start from public.get_monthly_churn(DATE '2026-02-01'))
    = 4, 'feb subscribers_at_start');
select test_assert(
  (select churned_subscribers from public.get_monthly_churn(DATE '2026-02-01'))
    = 1, 'feb churned_subscribers');
select test_assert(
  (select churn_rate from public.get_monthly_churn(DATE '2026-02-01'))
    = 0.25::numeric, 'feb churn_rate');

-- A month with no subscribers at start: rate is NULL, not 0 and not an error.
select test_assert(
  (select subscribers_at_start from public.get_monthly_churn(DATE '2020-01-01'))
    = 0, 'empty month subscribers_at_start');
select test_assert(
  (select churned_subscribers from public.get_monthly_churn(DATE '2020-01-01'))
    = 0, 'empty month churned_subscribers');
select test_assert(
  (select churn_rate from public.get_monthly_churn(DATE '2020-01-01'))
    is null, 'empty month churn_rate is null');

-- Non-admin authenticated callers get a zeroed row, never real counts.
select set_config('request.jwt.claim.sub',
  '00000000-0000-0000-0000-0000000000a2', false);
set role authenticated;
select test_assert(
  (select subscribers_at_start from public.get_monthly_churn(DATE '2026-01-01'))
    = 0, 'non-admin subscribers_at_start hidden');
select test_assert(
  (select churned_subscribers from public.get_monthly_churn(DATE '2026-01-01'))
    = 0, 'non-admin churned_subscribers hidden');
select test_assert(
  (select churn_rate from public.get_monthly_churn(DATE '2026-01-01'))
    is null, 'non-admin churn_rate hidden');
reset role;

-- Anonymous callers cannot execute the function at all.
set role anon;
select test_denied(
  $q$select * from public.get_monthly_churn(DATE '2026-01-01')$q$, '42501');
reset role;

select 'monthly_churn_test: all assertions passed' as result;
