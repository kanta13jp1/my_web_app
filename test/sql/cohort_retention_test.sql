\set ON_ERROR_STOP on
-- Disposable PostgreSQL only: minimal Supabase auth fixture, no live endpoint.
-- Verifies public.get_cohort_retention(date, integer) from
-- supabase/migrations/20261225090000_cohort_retention.sql against the worked
-- example in docs/COHORT_RETENTION.md.
create role anon nologin;
create role authenticated nologin;
create schema auth;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
grant usage on schema auth to anon, authenticated;
grant usage on schema public to anon, authenticated;

-- Minimal billing_subscriptions (same columns the retention query reads).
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

\ir ../../supabase/migrations/20261225090000_cohort_retention.sql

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
  ('10000000-0000-0000-0000-000000000007');

-- Fixture rows (docs/COHORT_RETENTION.md worked example, January 2026 cohort):
--  1 pro  active    joined Jan, stays
--  2 pro  canceled  joined Jan, churns in Jan (out at offset 0)
--  3 team canceled  joined Jan, churns in Feb (in at 0, out at 1)
--  4 pro  past_due  joined Jan, past_due is not churn (retained)
--  5 free canceled  joined Jan but free tier: excluded from cohort
--  6 pro  active    joined Dec: different cohort, excluded
--  7 pro  active    joined Feb: different cohort, excluded
insert into public.billing_subscriptions
  (user_id, tier, status, created_at, updated_at) values
  ('10000000-0000-0000-0000-000000000001', 'pro',  'active',
   '2026-01-05T00:00:00Z', '2026-01-05T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000002', 'pro',  'canceled',
   '2026-01-06T00:00:00Z', '2026-01-20T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000003', 'team', 'canceled',
   '2026-01-07T00:00:00Z', '2026-02-10T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000004', 'pro',  'past_due',
   '2026-01-15T00:00:00Z', '2026-01-15T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000005', 'free', 'canceled',
   '2026-01-08T00:00:00Z', '2026-01-09T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000006', 'pro',  'active',
   '2025-12-10T00:00:00Z', '2025-12-10T00:00:00Z'),
  ('10000000-0000-0000-0000-000000000007', 'pro',  'active',
   '2026-02-01T00:00:00Z', '2026-02-01T00:00:00Z');

-- Call as the admin user.
select set_config('request.jwt.claim.sub',
  '00000000-0000-0000-0000-0000000000a1', false);

-- January 2026 cohort: size 4; retained 3 / 2 / 2 at offsets 0 / 1 / 2.
select test_assert(
  (select cohort_month from public.get_cohort_retention(DATE '2026-01-01', 2)
    where month_offset = 0) = DATE '2026-01-01', 'cohort_month');
select test_assert(
  (select cohort_size from public.get_cohort_retention(DATE '2026-01-01', 2)
    where month_offset = 0) = 4, 'cohort_size');
select test_assert(
  (select retained_subscribers
     from public.get_cohort_retention(DATE '2026-01-01', 2)
    where month_offset = 0) = 3, 'retained offset 0');
select test_assert(
  (select retention_rate from public.get_cohort_retention(DATE '2026-01-01', 2)
    where month_offset = 0) = 0.75::numeric, 'retention_rate offset 0');
select test_assert(
  (select retained_subscribers
     from public.get_cohort_retention(DATE '2026-01-01', 2)
    where month_offset = 1) = 2, 'retained offset 1');
select test_assert(
  (select retention_rate from public.get_cohort_retention(DATE '2026-01-01', 2)
    where month_offset = 1) = 0.5::numeric, 'retention_rate offset 1');
select test_assert(
  (select retained_subscribers
     from public.get_cohort_retention(DATE '2026-01-01', 2)
    where month_offset = 2) = 2, 'retained offset 2');

-- Any date inside the cohort month gives the same cohort.
select test_assert(
  (select cohort_size from public.get_cohort_retention(DATE '2026-01-20', 0))
    = 4, 'any date in cohort month');

-- Row count follows p_max_months, clamped to 0..36.
select test_assert(
  (select count(*) from public.get_cohort_retention(DATE '2026-01-01'))
    = 13, 'default 12 months = 13 rows');
select test_assert(
  (select count(*) from public.get_cohort_retention(DATE '2026-01-01', 100))
    = 37, 'p_max_months clamped to 36');
select test_assert(
  (select count(*) from public.get_cohort_retention(DATE '2026-01-01', -5))
    = 1, 'p_max_months clamped to 0');

-- An empty cohort: size 0, retained 0, rate NULL (not 0, not an error).
select test_assert(
  (select cohort_size from public.get_cohort_retention(DATE '2020-01-01', 1)
    where month_offset = 0) = 0, 'empty cohort_size');
select test_assert(
  (select retained_subscribers
     from public.get_cohort_retention(DATE '2020-01-01', 1)
    where month_offset = 1) = 0, 'empty cohort retained');
select test_assert(
  (select retention_rate from public.get_cohort_retention(DATE '2020-01-01', 1)
    where month_offset = 0) is null, 'empty cohort retention_rate is null');

-- Non-admin authenticated callers get zeroed rows, never real counts.
select set_config('request.jwt.claim.sub',
  '00000000-0000-0000-0000-0000000000a2', false);
set role authenticated;
select test_assert(
  (select cohort_size from public.get_cohort_retention(DATE '2026-01-01', 1)
    where month_offset = 0) = 0, 'non-admin cohort_size hidden');
select test_assert(
  (select retained_subscribers
     from public.get_cohort_retention(DATE '2026-01-01', 1)
    where month_offset = 0) = 0, 'non-admin retained hidden');
select test_assert(
  (select retention_rate from public.get_cohort_retention(DATE '2026-01-01', 1)
    where month_offset = 0) is null, 'non-admin retention_rate hidden');
reset role;

-- Anonymous callers cannot execute the function at all.
set role anon;
select test_denied(
  $q$select * from public.get_cohort_retention(DATE '2026-01-01')$q$, '42501');
reset role;

select 'cohort_retention_test: all assertions passed' as result;
