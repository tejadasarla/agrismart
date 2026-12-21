-- Satellite crop health: the latest Sentinel-2 greenness (NDVI) picture and history per field,
-- written by the crop-health edge function (as the farmer, so RLS applies) and kept for two days.
create table if not exists public.crop_health (
  field_id    uuid primary key references public.fields (id) on delete cascade,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  image_date  date,                           -- newest mostly cloud-free day, null if none
  series      jsonb not null default '[]',    -- [{date, mean, clear}] for each clear day
  grid_png    text,                           -- base64 PNG, one pixel per 10 m: red = NDVI byte, alpha = clear
  bbox        jsonb,                          -- [west, south, east, north] of the PNG
  fetched_at  timestamptz not null default now()
);
create index if not exists crop_health_user on public.crop_health (user_id);

alter table public.crop_health enable row level security;
drop policy if exists "own crop health" on public.crop_health;
create policy "own crop health" on public.crop_health
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- The first migration granted access to the tables that existed then; later tables need their own grant.
grant select, insert, update, delete on public.crop_health to authenticated;
