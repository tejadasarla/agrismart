-- Leaf check history: one field's checks, newest first (Field details -> Leaf check history),
-- and the farmer's own checks on the Scan tab.
create index if not exists disease_scans_field_created_idx
  on public.disease_scans (field_id, created_at desc);
create index if not exists disease_scans_user_created_idx
  on public.disease_scans (user_id, created_at desc);
