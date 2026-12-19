-- Migration for Issue #6870: per-model AI cost aggregation
-- (split from #6684 AI model routing: model-level cost measurement and
-- production application).
--
-- #6835 records every ai-hub call with provider / model / estimated cost
-- in ai_call_cost_records and exposes get_ai_call_cost_aggregates()
-- grouped by agent and by time bucket. #6870 adds the per-model view
-- required for model-level cost measurement: totals grouped by provider
-- and model over the last p_days days.
--
-- Rows whose model has no registered pricing rate keep
-- estimated_cost_usd null; they are never silently counted as 0.
-- priced_call_count exposes how many rows in each group carried a price
-- so consumers can tell measured cost from unmeasured volume.

create or replace function public.get_ai_call_cost_aggregates_by_model(
  p_days integer default 30
)
returns table (
  provider text,
  model text,
  call_count bigint,
  total_input_tokens bigint,
  total_output_tokens bigint,
  total_tokens bigint,
  total_estimated_cost_usd numeric,
  priced_call_count bigint
)
language sql
stable
security invoker
set search_path = public
as $$
  select
    provider,
    model,
    count(*)::bigint as call_count,
    coalesce(sum(input_tokens), 0)::bigint as total_input_tokens,
    coalesce(sum(output_tokens), 0)::bigint as total_output_tokens,
    coalesce(sum(total_tokens), 0)::bigint as total_tokens,
    round(coalesce(sum(estimated_cost_usd), 0), 6)
      as total_estimated_cost_usd,
    count(estimated_cost_usd)::bigint as priced_call_count
  from public.ai_call_cost_records
  where recorded_at >= timezone('utc', now())
    - make_interval(days => greatest(1, least(coalesce(p_days, 30), 365)))
  group by provider, model
  order by total_estimated_cost_usd desc, provider asc, model asc;
$$;

revoke all on function public.get_ai_call_cost_aggregates_by_model(integer)
  from public, anon;
grant execute on function public.get_ai_call_cost_aggregates_by_model(integer)
  to authenticated, service_role;

comment on function public.get_ai_call_cost_aggregates_by_model(integer) is
  'Per-model AI cost aggregates (provider/model totals over the last p_days days) from ai_call_cost_records (#6870). priced_call_count counts rows with a registered pricing rate; unpriced rows keep estimated_cost_usd null and are never silently counted as 0.';
