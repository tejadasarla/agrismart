-- When each state's prices were last pulled from Agmarknet (data.gov.in).
-- Only the prices edge function (service role) reads or writes it.
create table if not exists public.price_imports (
  state       text primary key,
  checked_at  timestamptz,
  ok_at       timestamptz,
  rows        int not null default 0,
  error       text
);
alter table public.price_imports enable row level security;

-- The Market screen asks for one state's recent prices.
  create index if not exists market_prices_state_date on public.market_prices (state, arrival_date desc);
