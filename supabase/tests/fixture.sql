-- Two organizations, one staff member each. Runs as the superuser.
insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a@example.com'),
  ('bbbbbbbb-0000-0000-0000-000000000001', 'b@example.com');
insert into public.organizations (id, name, slug) values
  ('aaaaaaaa-0000-0000-0000-0000000000aa', 'Org A', 'org-a'),
  ('bbbbbbbb-0000-0000-0000-0000000000bb', 'Org B', 'org-b');
insert into public.users (id, organization_id, email, role)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'a@example.com', 'owner')
  on conflict (id) do update set organization_id = excluded.organization_id, role = excluded.role;
insert into public.users (id, organization_id, email, role)
  values ('bbbbbbbb-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-0000000000bb', 'b@example.com', 'owner')
  on conflict (id) do update set organization_id = excluded.organization_id, role = excluded.role;

-- Test helpers, usable from any role.
create schema tests;
grant usage on schema tests to anon, authenticated;
create table tests.vars (k text primary key, v text);
grant all on tests.vars to anon, authenticated;
create or replace function tests.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'CHECK FAILED: %', what; end if;
end $$;
create or replace function tests.var(key text) returns text language sql stable as $$ select v from tests.vars where k = key $$;
