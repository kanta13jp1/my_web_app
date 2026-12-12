-- Asset management asset-operations detail: investment orders.
-- Orders have their own lifecycle (reserved -> executed/cancelled) and are
-- kept separate from holdings. applied_at records when an executed order
-- was reflected into investment_assets; only executed orders with
-- applied_at null may be applied, which makes the reflection idempotent
-- and prevents double counting.

begin;

create table if not exists public.investment_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  ticker text not null,
  display_name text,
  side text not null default 'buy',
  order_kind text not null default 'petit_market',
  quantity numeric(28, 8) not null,
  account_type text not null default 'tokutei',
  status text not null default 'reserved',
  ordered_on date not null,
  execution_date date,
  executed_price_jpy numeric(20, 4),
  fee_jpy numeric(20, 4) not null default 0,
  note text,
  applied_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint investment_orders_ticker_not_blank
    check (length(btrim(ticker)) > 0),
  constraint investment_orders_side_check
    check (side in ('buy', 'sell')),
  constraint investment_orders_account_type_check
    check (account_type in ('tokutei', 'nisa', 'ippan')),
  constraint investment_orders_status_check
    check (status in ('reserved', 'executed', 'cancelled')),
  constraint investment_orders_quantity_positive
    check (quantity > 0),
  constraint investment_orders_executed_price_non_negative
    check (executed_price_jpy is null or executed_price_jpy >= 0),
  constraint investment_orders_fee_non_negative
    check (fee_jpy >= 0),
  constraint investment_orders_executed_requires_price
    check (status <> 'executed' or executed_price_jpy is not null),
  constraint investment_orders_applied_requires_executed
    check (applied_at is null or status = 'executed')
);

create index if not exists investment_orders_user_status_idx
  on public.investment_orders (user_id, status, ordered_on desc);

comment on table public.investment_orders is
  'Investment orders (for example petit-stock market orders) tracked separately from holdings until execution is reflected.';
comment on column public.investment_orders.applied_at is
  'When an executed order was reflected into investment_assets. Null means not yet reflected; reflection is only allowed while null.';

alter table public.investment_orders enable row level security;

drop policy if exists investment_orders_select_own
  on public.investment_orders;
create policy investment_orders_select_own
on public.investment_orders
for select
to authenticated
using (auth.uid() = user_id);

drop policy if exists investment_orders_insert_own
  on public.investment_orders;
create policy investment_orders_insert_own
on public.investment_orders
for insert
to authenticated
with check (auth.uid() = user_id);

drop policy if exists investment_orders_update_own
  on public.investment_orders;
create policy investment_orders_update_own
on public.investment_orders
for update
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

drop policy if exists investment_orders_delete_own
  on public.investment_orders;
create policy investment_orders_delete_own
on public.investment_orders
for delete
to authenticated
using (auth.uid() = user_id);

create or replace function public.set_investment_orders_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists investment_orders_updated_at
  on public.investment_orders;
create trigger investment_orders_updated_at
before update on public.investment_orders
for each row execute function public.set_investment_orders_updated_at();

commit;
