-- Defense in depth: the app never reads or writes as the unauthenticated anon role.
-- Every policy is scoped to authenticated. This also removes Supabase's default
-- schema grants, so anon has no table surface now or for tables added later.
revoke all privileges on all tables in schema public from anon;
revoke all privileges on all sequences in schema public from anon;
revoke execute on all functions in schema public from anon;

alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;
alter default privileges in schema public revoke execute on functions from anon;
