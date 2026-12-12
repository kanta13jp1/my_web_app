-- Asset management asset-operations detail: account type and per-share
-- annual dividend on investment holdings. Existing rows default to the
-- tokutei (specific) account; the dividend stays null until entered so
-- unentered holdings are excluded from dividend totals explicitly.

begin;

alter table public.investment_assets
  add column if not exists account_type text not null default 'tokutei',
  add column if not exists annual_dividend_per_share_jpy numeric(20, 4);

alter table public.investment_assets
  drop constraint if exists investment_assets_account_type_check;
alter table public.investment_assets
  add constraint investment_assets_account_type_check
    check (account_type in ('tokutei', 'nisa', 'ippan'));

alter table public.investment_assets
  drop constraint if exists investment_assets_annual_dividend_non_negative;
alter table public.investment_assets
  add constraint investment_assets_annual_dividend_non_negative
    check (annual_dividend_per_share_jpy is null
      or annual_dividend_per_share_jpy >= 0);

comment on column public.investment_assets.account_type is
  'Account classification of the holding: tokutei (specific account), nisa, or ippan (general account). Existing rows default to tokutei.';
comment on column public.investment_assets.annual_dividend_per_share_jpy is
  'Expected annual dividend per share in JPY (company forecast). Null when not entered; null rows are excluded from expected-dividend totals.';

commit;
