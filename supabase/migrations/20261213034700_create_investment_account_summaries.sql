-- Asset management asset-operations detail: per-broker account summaries.
-- One row per (user, broker) holding the latest cash / buying-power
-- snapshot and the funding plan memo. These figures are a breakdown shown
-- inside the investment panel only; they are never added on top of the
-- workbook account balance, which stays the single source for totals.

begin;

create table if not exists public.investment_account_summaries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  broker_label text not null,
  cash_jpy numeric(20, 4),
  buying_power_jpy numeric(20, 4),
  funding_amount_jpy numeric(20, 4),
  funding_day_of_month int,
  next_funding_date date,
  memo text,
  recorded_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint investment_account_summaries_broker_not_blank
    check (length(btrim(broker_label)) > 0),
  constraint investment_account_summaries_user_broker_unique
    unique (user_id, broker_label),
  constraint investment_account_summaries_cash_non_negative
    check (cash_jpy is null or cash_jpy >= 0),
  constraint investment_account_summaries_buying_power_non_negative
    check (buying_power_jpy is null or buying_power_jpy >= 0),
  constraint investment_account_summaries_funding_amount_non_negative
    check (funding_amount_jpy is null or funding_amount_jpy >= 0),
  constraint investment_account_summaries_funding_day_range
    check (funding_day_of_month is null
      or (funding_day_of_month >= 1 and funding_day_of_month <= 31))
);

comment on table public.investment_account_summaries is
  'Latest per-broker cash and buying-power snapshot plus funding plan memo. Display-only breakdown; never summed into workbook totals.';
comment on column public.investment_account_summaries.cash_jpy is
  'Cash held inside the broker account (a component of the workbook account balance, not an additional asset).';
comment on column public.investment_account_summaries.recorded_at is
  'When this snapshot was recorded. Values older than 7 days are treated as stale in the UI.';

alter table public.investment_account_summaries enable row level security;

drop policy if exists investment_account_summaries_select_own
  on public.investment_account_summaries;
create policy investment_account_summaries_select_own
on public.investment_account_summaries
for select
to authenticated
using (auth.uid() = user_id);

drop policy if exists investment_account_summaries_insert_own
  on public.investment_account_summaries;
create policy investment_account_summaries_insert_own
on public.investment_account_summaries
for insert
to authenticated
with check (auth.uid() = user_id);

drop policy if exists investment_account_summaries_update_own
  on public.investment_account_summaries;
create policy investment_account_summaries_update_own
on public.investment_account_summaries
for update
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

drop policy if exists investment_account_summaries_delete_own
  on public.investment_account_summaries;
create policy investment_account_summaries_delete_own
on public.investment_account_summaries
for delete
to authenticated
using (auth.uid() = user_id);

create or replace function public.set_investment_account_summaries_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists investment_account_summaries_updated_at
  on public.investment_account_summaries;
create trigger investment_account_summaries_updated_at
before update on public.investment_account_summaries
for each row execute function public.set_investment_account_summaries_updated_at();

commit;
