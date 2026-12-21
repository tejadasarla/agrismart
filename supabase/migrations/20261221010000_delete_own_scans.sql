-- Farmers can delete their own leaf checks from the app (one, or all for a field).
-- The photos are removed by the app through the existing "delete own files" storage policy.
create policy "delete own scans" on public.disease_scans
  for delete using (user_id = auth.uid());
