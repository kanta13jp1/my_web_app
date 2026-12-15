-- Migration for Issue #6835: per-call AI cost recording middleware
-- (split from #1380 multi-layer cost circuit breaker).
--
-- Stores one row per agent/provider call (agent, provider, model, token
-- usage, estimated cost) written by
-- supabase/functions/_shared/ai_call_cost_middleware.ts, and exposes
-- get_ai_call_cost_aggregates() for aggregation by agent and by time
-- bucket (hour / day). Thresholds and automatic shutoff are out of scope
-- here (follow-up issues #6836 / #6837); this migration only records
-- and aggregates.

create table if not exists public.ai_call_cost_records (
  id uuid primary key default gen_random_uuid(),
  agent_name text not null
    check (char_length(trim(agent_name)) between 1 and 80),
  action text not null default 'unknown'
    check (char_length(trim(action)) between 1 and 80),
  provider text not null default 'unknown'
    check (
      provider in ('gemini', 'openai', 'anthropic', 'deepseek', 'unknown')
    ),
  model text not null default 'unknown'
    check (char_length(trim(model)) between 1 and 120),
  user_id uuid references auth.users(id) on delete set null,
  input_tokens integer not null default 0
    check (input_tokens >= 0),
  output_tokens integer not null default 0
    check (output_tokens >= 0),
  total_tokens integer not null default 0
    check (total_tokens >= 0),
  -- Null when the model has no registered pricing rate; never silently 0.
  estimated_cost_usd numeric(12, 6),
  known_pricing boolean not null default false,
  latency_ms integer not null default 0
    check (latency_ms >= 0),
  recorded_at timestamptz not null default timezone('utc', now())
);

create index if not exists idx_ai_call_cost_records_recorded
  on public.ai_call_cost_records (recorded_at desc);

create index if not exists idx_ai_call_cost_records_agent_recorded
  on public.ai_call_cost_records (agent_name, recorded_at desc);

create index if not exists idx_ai_call_cost_records_user_recorded
  on public.ai_call_cost_records (user_id, recorded_at desc)
  where user_id is not null;

alter table public.ai_call_cost_records enable row level security;

-- Writes happen from Edge Functions with the service role (which bypasses
-- RLS). Authenticated users may only read rows attributed to themselves;
-- there is no client-side insert/update/delete path.
revoke all on table public.ai_call_cost_records from public, anon, authenticated;
grant select on table public.ai_call_cost_records to authenticated;
grant all on table public.ai_call_cost_records to service_role;

drop policy if exists "ai_call_cost_records_select_own"
  on public.ai_call_cost_records;
create policy "ai_call_cost_records_select_own"
  on public.ai_call_cost_records
  for select
  to authenticated
  using (user_id is not null and auth.uid() = user_id);

-- Aggregation by agent and by time bucket (hour / day, UTC).
-- Mirrors the TS helpers aggregateAiCallCostsByAgent /
-- aggregateAiCallCostsByTimeBucket in _shared/ai_call_cost_middleware.ts.
create or replace function public.get_ai_call_cost_aggregates(
  p_days integer default 30
)
returns table (
  bucket_type text,
  bucket_key text,
  call_count bigint,
  total_input_tokens bigint,
  total_output_tokens bigint,
  total_tokens bigint,
  total_estimated_cost_usd numeric
)
language sql
stable
security invoker
set search_path = public
as $$
  with scoped as (
    select *
    from public.ai_call_cost_records
    where recorded_at >= timezone('utc', now())
      - make_interval(days => greatest(1, least(coalesce(p_days, 30), 365)))
  )
  select
    'agent'::text as bucket_type,
    agent_name as bucket_key,
    count(*)::bigint as call_count,
    coalesce(sum(input_tokens), 0)::bigint as total_input_tokens,
    coalesce(sum(output_tokens), 0)::bigint as total_output_tokens,
    coalesce(sum(total_tokens), 0)::bigint as total_tokens,
    round(coalesce(sum(estimated_cost_usd), 0), 6) as total_estimated_cost_usd
  from scoped
  group by 1, 2
  union all
  select
    'hour'::text as bucket_type,
    to_char(date_trunc('hour', recorded_at at time zone 'UTC'),
      'YYYY-MM-DD"T"HH24') as bucket_key,
    count(*)::bigint as call_count,
    coalesce(sum(input_tokens), 0)::bigint as total_input_tokens,
    coalesce(sum(output_tokens), 0)::bigint as total_output_tokens,
    coalesce(sum(total_tokens), 0)::bigint as total_tokens,
    round(coalesce(sum(estimated_cost_usd), 0), 6) as total_estimated_cost_usd
  from scoped
  group by 1, 2
  union all
  select
    'day'::text as bucket_type,
    to_char(date_trunc('day', recorded_at at time zone 'UTC'),
      'YYYY-MM-DD') as bucket_key,
    count(*)::bigint as call_count,
    coalesce(sum(input_tokens), 0)::bigint as total_input_tokens,
    coalesce(sum(output_tokens), 0)::bigint as total_output_tokens,
    coalesce(sum(total_tokens), 0)::bigint as total_tokens,
    round(coalesce(sum(estimated_cost_usd), 0), 6) as total_estimated_cost_usd
  from scoped
  group by 1, 2
  order by 1 asc, 2 asc;
$$;

revoke all on function public.get_ai_call_cost_aggregates(integer)
  from public, anon;
grant execute on function public.get_ai_call_cost_aggregates(integer)
  to authenticated, service_role;

comment on table public.ai_call_cost_records is
  'Per-call AI agent cost records (agent, provider, model, tokens, estimated USD cost) written by the ai_call_cost_middleware (#6835). Recording only; thresholds/shutoff live in #6836/#6837.';
comment on function public.get_ai_call_cost_aggregates(integer) is
  'Aggregates ai_call_cost_records by agent and by UTC hour/day bucket over the last p_days days (#6835).';
