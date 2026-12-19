-- AgriSmart AI - initial schema
-- Every farmer-owned table has row-level security: a farmer can only see their own rows.


-- ---------- Profiles and roles ----------
create table public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  full_name   text,
  phone       text,
  village     text,
  district    text,
  state       text default 'Telangana',
  language    text not null default 'en' check (language in ('en', 'hi', 'te')),
  role        text not null default 'farmer' check (role in ('farmer', 'expert', 'admin')),
  age_band    text check (age_band in ('18-40', '41-59', '60+')),
  created_at  timestamptz not null default now()
);

create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid()
$$;

-- Create a profile row whenever someone signs up (name, village etc. come from sign-up metadata).
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name, village, district, state)
  values (new.id,
          new.raw_user_meta_data ->> 'full_name',
          new.raw_user_meta_data ->> 'village',
          new.raw_user_meta_data ->> 'district',
          coalesce(new.raw_user_meta_data ->> 'state', 'Telangana'));
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end $$;

-- ---------- Fields ----------
create table public.fields (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name          text not null,
  boundary      jsonb not null,                      -- GeoJSON Polygon
  area_acres    numeric(10, 3) not null check (area_acres > 0),
  perimeter_km  numeric(10, 3),
  centroid_lat  double precision not null check (centroid_lat between -90 and 90),
  centroid_lng  double precision not null check (centroid_lng between -180 and 180),
  soil_type     text check (soil_type in ('black', 'red', 'sandy', 'alluvial', 'loamy', 'clay', 'other')),
  crop          text,
  season        text check (season in ('kharif', 'rabi', 'zaid')),
  water_source  text check (water_source in ('borewell', 'canal', 'well', 'tank', 'rainfed', 'other')),
  sowing_date   date,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index on public.fields (user_id);
create trigger fields_touch before update on public.fields for each row execute function public.touch_updated_at();

-- ---------- Soil Health Card values ----------
create table public.soil_tests (
  id                  uuid primary key default gen_random_uuid(),
  user_id             uuid not null default auth.uid() references auth.users (id) on delete cascade,
  field_id            uuid not null references public.fields (id) on delete cascade,
  test_date           date,
  source              text not null default 'shc' check (source in ('shc', 'lab', 'estimated')),
  n numeric, p numeric, k numeric,                   -- kg/ha (available)
  s numeric, zn numeric, fe numeric, cu numeric, mn numeric, b numeric,  -- mg/kg
  ph numeric, ec numeric, oc numeric,                -- pH; dS/m; %
  ratings             jsonb not null default '{}',   -- {"n":"low","p":"medium",...} as printed on the card
  card_file_path      text,
  confirmed_by_farmer boolean not null default false,
  created_at          timestamptz not null default now()
);
create index on public.soil_tests (field_id, test_date desc);

-- ---------- Weather cache (server only) ----------
create table public.weather_cache (
  lat_round   numeric(6, 2) not null,
  lng_round   numeric(6, 2) not null,
  payload     jsonb not null,
  fetched_at  timestamptz not null default now(),
  primary key (lat_round, lng_round)
);

-- ---------- Advice and leaf scans ----------
create table public.advisories (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null default auth.uid() references auth.users (id) on delete cascade,
  field_id       uuid references public.fields (id) on delete cascade,
  type           text not null check (type in ('crop', 'fertilizer', 'irrigation', 'yield', 'chat')),
  language       text not null default 'en',
  inputs         jsonb not null default '{}',
  result         jsonb not null default '{}',
  confidence     numeric,
  model_version  text,
  created_at     timestamptz not null default now()
);
create index on public.advisories (field_id, type, created_at desc);

create table public.disease_scans (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  field_id     uuid references public.fields (id) on delete set null,
  crop         text,
  image_paths  text[] not null default '{}',
  cnn_result   jsonb,
  llm_result   jsonb,
  final_label  text,
  confidence   numeric,
  status       text not null default 'ok' check (status in ('ok', 'low_confidence', 'needs_expert', 'reviewed')),
  expert_note  text,
  reviewed_by  uuid references auth.users (id),
  created_at   timestamptz not null default now()
);

-- ---------- Reference data ----------
create table public.fertilizer_rules (
  id            serial primary key,
  crop          text not null,
  soil_type     text not null default 'any',
  season        text not null default 'any',
  n_kg_acre     numeric not null,
  p2o5_kg_acre  numeric not null,
  k2o_kg_acre   numeric not null,
  n_splits      jsonb not null default '[]',   -- [{"stage":"Transplanting","share":0.33}, ...]
  method        text,
  source        text not null,
  unique (crop, soil_type, season)
);

create table public.market_prices (
  id            bigserial primary key,
  state         text, district text, market text not null,
  commodity     text not null, variety text not null default '',
  min_price     numeric, max_price numeric, modal_price numeric not null,
  unit          text not null default 'quintal',
  arrival_date  date not null,
  source        text not null default 'Agmarknet',
  unique (market, commodity, variety, arrival_date)
);
create index on public.market_prices (commodity, market, arrival_date desc);

create table public.schemes (
  id                 text primary key,
  name               text not null,
  name_hi            text,
  category           text not null,
  state              text,                      -- null = central scheme
  summary            text not null,
  benefit            text,
  eligibility        text,
  official_url       text,
  status_url         text,
  status             text not null default 'active' check (status in ('active', 'verify')),
  eligibility_rules  jsonb not null default '{}',
  last_checked       date,
  source             text
);

create table public.scheme_events (
  id          serial primary key,
  scheme_id   text not null references public.schemes (id) on delete cascade,
  type        text not null check (type in ('deadline', 'instalment', 'renewal')),
  title       text not null,
  event_date  date not null,
  state       text, district text, season text
);

create table public.farmer_schemes (
  user_id        uuid not null default auth.uid() references auth.users (id) on delete cascade,
  scheme_id      text not null references public.schemes (id) on delete cascade,
  status         text not null default 'not_checked'
                 check (status in ('not_checked', 'likely_eligible', 'not_eligible', 'applied', 'enrolled', 'received', 'rejected')),
  applied_on     date, enrolled_on date, next_due_date date,
  notes          text,
  updated_at     timestamptz not null default now(),
  primary key (user_id, scheme_id)
);

create table public.notifications (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users (id) on delete cascade,
  type        text not null check (type in ('weather', 'crop', 'scheme', 'price', 'soil')),
  title       text not null,
  body        text,
  link        text,
  is_read     boolean not null default false,
  created_at  timestamptz not null default now()
);
create index on public.notifications (user_id, created_at desc);

create table public.device_tokens (
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  fcm_token   text not null,
  platform    text,
  updated_at  timestamptz not null default now(),
  primary key (user_id, fcm_token)
);

-- ---------- Row-level security ----------
alter table public.profiles        enable row level security;
alter table public.fields          enable row level security;
alter table public.soil_tests      enable row level security;
alter table public.weather_cache   enable row level security;   -- no policies: only the service role reads/writes
alter table public.advisories      enable row level security;
alter table public.disease_scans   enable row level security;
alter table public.fertilizer_rules enable row level security;
alter table public.market_prices   enable row level security;
alter table public.schemes         enable row level security;
alter table public.scheme_events   enable row level security;
alter table public.farmer_schemes  enable row level security;
alter table public.notifications   enable row level security;
alter table public.device_tokens   enable row level security;

create policy "own profile" on public.profiles for select using (id = auth.uid() or public.my_role() = 'admin');
create policy "edit own profile" on public.profiles for update using (id = auth.uid()) with check (id = auth.uid() and role = public.my_role());  -- farmers cannot promote themselves

create policy "own fields" on public.fields for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "experts read fields" on public.fields for select using (public.my_role() in ('expert', 'admin'));

create policy "own soil tests" on public.soil_tests for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy "own advisories" on public.advisories for select using (user_id = auth.uid());
create policy "insert own advisories" on public.advisories for insert with check (user_id = auth.uid());

create policy "own scans" on public.disease_scans for select using (user_id = auth.uid());
create policy "insert own scans" on public.disease_scans for insert with check (user_id = auth.uid());
create policy "experts read flagged scans" on public.disease_scans for select
  using (public.my_role() in ('expert', 'admin') and status in ('needs_expert', 'low_confidence', 'reviewed'));
create policy "experts review scans" on public.disease_scans for update
  using (public.my_role() in ('expert', 'admin')) with check (public.my_role() in ('expert', 'admin'));

create policy "read rules" on public.fertilizer_rules for select to authenticated using (true);
create policy "admin rules" on public.fertilizer_rules for all using (public.my_role() = 'admin') with check (public.my_role() = 'admin');
create policy "read prices" on public.market_prices for select to authenticated using (true);
create policy "read schemes" on public.schemes for select to authenticated using (true);
create policy "admin schemes" on public.schemes for all using (public.my_role() = 'admin') with check (public.my_role() = 'admin');
create policy "read scheme events" on public.scheme_events for select to authenticated using (true);
create policy "admin scheme events" on public.scheme_events for all using (public.my_role() = 'admin') with check (public.my_role() = 'admin');

create policy "own tracker" on public.farmer_schemes for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own notifications" on public.notifications for select using (user_id = auth.uid());
create policy "mark own notifications read" on public.notifications for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own device tokens" on public.device_tokens for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- Storage: private leaf photos and soil cards, one folder per user ----------
insert into storage.buckets (id, name, public) values ('leaf-images', 'leaf-images', false) on conflict (id) do nothing;
insert into storage.buckets (id, name, public) values ('soil-cards', 'soil-cards', false) on conflict (id) do nothing;

create policy "read own files" on storage.objects for select
  using (bucket_id in ('leaf-images', 'soil-cards') and (storage.foldername(name))[1] = auth.uid()::text);
create policy "upload own files" on storage.objects for insert
  with check (bucket_id in ('leaf-images', 'soil-cards') and (storage.foldername(name))[1] = auth.uid()::text);
create policy "delete own files" on storage.objects for delete
  using (bucket_id in ('leaf-images', 'soil-cards') and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------- API access (RLS above still limits which rows each user sees) ----------
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;
grant execute on function public.my_role() to authenticated;
