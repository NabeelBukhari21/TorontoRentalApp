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
grant usage on schema tests to anon, authenticated, service_role;
create table tests.vars (k text primary key, v text);
grant all on tests.vars to anon, authenticated, service_role;
create or replace function tests.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'CHECK FAILED: %', what; end if;
end $$;
create or replace function tests.var(key text) returns text language sql stable as $$ select v from tests.vars where k = key $$;

-- ── Portfolio for Org A (triggers paused: the fixture plays the server) ────
set session_replication_role = replica;
insert into public.properties (id, organization_id, name) values
  ('aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Maple Court'),
  ('aaaaaaaa-0000-0000-0000-00000000a002', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Birch House');
insert into public.units (id, organization_id, property_id, label) values
  ('aaaaaaaa-0000-0000-0000-00000000b001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000a001', '101'),
  ('aaaaaaaa-0000-0000-0000-00000000b002', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000a001', '102'),
  ('aaaaaaaa-0000-0000-0000-00000000b003', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000a002', '1');
-- Tenants and their portal logins: T1 lives in 101, T2 is T1's roommate,
-- T3 used to live in 102, T4 lives in Birch House.
insert into auth.users (id, email) values
  ('11111111-0000-0000-0000-000000000001', 't1@example.com'),
  ('11111111-0000-0000-0000-000000000002', 't2@example.com'),
  ('11111111-0000-0000-0000-000000000003', 't3@example.com'),
  ('11111111-0000-0000-0000-000000000004', 't4@example.com');
insert into public.users (id, email) values
  ('11111111-0000-0000-0000-000000000001', 't1@example.com'),
  ('11111111-0000-0000-0000-000000000002', 't2@example.com'),
  ('11111111-0000-0000-0000-000000000003', 't3@example.com'),
  ('11111111-0000-0000-0000-000000000004', 't4@example.com')
  on conflict (id) do nothing;
insert into public.tenants (id, organization_id, full_name, portal_user_id) values
  ('22222222-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Tara One',   '11111111-0000-0000-0000-000000000001'),
  ('22222222-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Rory Mate',  '11111111-0000-0000-0000-000000000002'),
  ('22222222-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Pat Past',   '11111111-0000-0000-0000-000000000003'),
  ('22222222-0000-0000-0000-000000000004', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Bea Birch',  '11111111-0000-0000-0000-000000000004');
insert into public.leases (id, organization_id, unit_id, property_id, primary_tenant_id, tenant_ids, status, rent, term_start, term_end) values
  ('33333333-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000b001', 'aaaaaaaa-0000-0000-0000-00000000a001',
   '22222222-0000-0000-0000-000000000001', '{22222222-0000-0000-0000-000000000001,22222222-0000-0000-0000-000000000002}', 'active', 2100, '2026-01-01', '2026-12-31'),
  ('33333333-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000b002', 'aaaaaaaa-0000-0000-0000-00000000a001',
   '22222222-0000-0000-0000-000000000003', '{22222222-0000-0000-0000-000000000003}', 'expired', 1900, '2024-01-01', '2024-12-31'),
  ('33333333-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000b003', 'aaaaaaaa-0000-0000-0000-00000000a002',
   '22222222-0000-0000-0000-000000000004', '{22222222-0000-0000-0000-000000000004}', 'active', 2500, '2026-01-01', '2026-12-31');
set session_replication_role = origin;
