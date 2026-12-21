-- Farmers can delete their own leaf checks from the app (one, or all for a field).
-- The photos are removed by the app through the existing "delete own files" storage policy.
-- Safe to run again (e.g. if this rule was first added in the SQL editor).
drop policy if exists "delete own scans" on public.disease_scans;
create policy "delete own scans" on public.disease_scans
  for delete using (user_id = auth.uid());
