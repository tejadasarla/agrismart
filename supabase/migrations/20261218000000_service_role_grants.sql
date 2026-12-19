-- Edge functions write with the service role (Agmarknet prices, weather cache, imports).
-- New Supabase projects no longer grant it table access by default, so writes failed
-- with 42501 "permission denied". The service role key never leaves the server.
grant usage on schema public to service_role;
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
grant execute on all functions in schema public to service_role;

-- Tables added later get the same access.
alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant all on sequences to service_role;
