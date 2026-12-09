-- Live data, part 1: tenants and leases from the database, written in one
-- transaction each.
@as admin
set session_replication_role = replica;
insert into auth.users (id, email) values
  ('eeeeeeee-0000-0000-0000-000000000001', 'own@example.com'),
  ('eeeeeeee-0000-0000-0000-000000000002', 'view@example.com'),
  ('ffffffff-0000-0000-0000-000000000001', 'other@example.com');
insert into public.organizations (id, name, slug) values
  ('eeeeeeee-0000-0000-0000-0000000000ee', 'Org E', 'org-e'),
  ('ffffffff-0000-0000-0000-0000000000ff', 'Org F', 'org-f');
insert into public.users (id, organization_id, email, role) values
  ('eeeeeeee-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-0000000000ee', 'own@example.com', 'owner'),
  ('eeeeeeee-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-0000000000ee', 'view@example.com', 'viewer'),
  ('ffffffff-0000-0000-0000-000000000001', 'ffffffff-0000-0000-0000-0000000000ff', 'other@example.com', 'owner')
  on conflict (id) do update set organization_id = excluded.organization_id, role = excluded.role;
insert into public.properties (id, organization_id, name, year_built) values
  ('eeeeeeee-0000-0000-0000-00000000e001', 'eeeeeeee-0000-0000-0000-0000000000ee', 'Elm Flats', 1980),
  ('eeeeeeee-0000-0000-0000-00000000e002', 'eeeeeeee-0000-0000-0000-0000000000ee', 'New Tower', 2021);
insert into public.units (id, organization_id, property_id, label, bedrooms, market_rent) values
  ('eeeeeeee-0000-0000-0000-00000000f001', 'eeeeeeee-0000-0000-0000-0000000000ee', 'eeeeeeee-0000-0000-0000-00000000e001', '1A', 1, 1900),
  ('eeeeeeee-0000-0000-0000-00000000f002', 'eeeeeeee-0000-0000-0000-0000000000ee', 'eeeeeeee-0000-0000-0000-00000000e001', '2A', 2, 2400),
  ('eeeeeeee-0000-0000-0000-00000000f003', 'eeeeeeee-0000-0000-0000-0000000000ee', 'eeeeeeee-0000-0000-0000-00000000e002', '901', 1, 2600);
set session_replication_role = origin;

@as user eeeeeeee-0000-0000-0000-000000000001
select tests.check((select count(*) from public.vacant_units) = 3, 'three vacant units');
insert into tests.vars select 'tn', public.create_tenant_with_lease('Nia Elm', 'Nia@Example.com ', '416-555-0101',
  'eeeeeeee-0000-0000-0000-00000000f001', 1950, '2026-01-01', '2026-12-31')::text;
select tests.check(full_name = 'Nia Elm' and email = 'nia@example.com' and unit_label = '1A' and property_name = 'Elm Flats'
  and rent = 1950 and deposit = 1950 and standing = 'overdue' and not rent_control_exempt, 'tenant listed with their lease')
  from public.tenant_directory where id = tests.var('tn')::uuid;
select tests.check((select count(*) from public.vacant_units) = 2, 'the unit is taken');
do $$ begin
  perform public.create_tenant_with_lease('Second', '', '', 'eeeeeeee-0000-0000-0000-00000000f001', 1900, '2026-02-01', '2027-01-31');
  raise exception 'CHECK FAILED: double-booked a unit';
exception when unique_violation then null; end $$;
select tests.check((select count(*) from public.tenants where full_name = 'Second') = 0, 'nothing half-written');

-- Renewal: same unit, follows the current lease.
do $$ begin
  perform public.renew_lease(tests.var('tn')::uuid, 'fixed_term', '2025-06-01', '2026-06-01', 2000);
  raise exception 'CHECK FAILED: renewal before the lease started';
exception when invalid_parameter_value then null; end $$;
insert into tests.vars select 'renewed', public.renew_lease(tests.var('tn')::uuid, 'month_to_month', '2027-01-01', null, 2010)::text;
select tests.check(lease_id = tests.var('renewed')::uuid and rent = 2010 and lease_kind = 'month_to_month' and deposit = 1950, 'renewal is the current lease')
  from public.tenant_directory where id = tests.var('tn')::uuid;
select tests.check(status = 'renewed' and renewed_into_lease_id = tests.var('renewed')::uuid, 'old lease points to the new one')
  from public.leases where primary_tenant_id = tests.var('tn')::uuid and id <> tests.var('renewed')::uuid;

-- Move: to the new tower; the deposit carried can't exceed the new rent.
select public.move_tenant(tests.var('tn')::uuid, 'eeeeeeee-0000-0000-0000-00000000f003', '2027-03-01', 1800, true);
select tests.check(unit_label = '901' and rent = 1800 and deposit = 1800 and rent_control_exempt, 'moved, deposit capped at the new rent')
  from public.tenant_directory where id = tests.var('tn')::uuid;
select tests.check(exists (select 1 from public.vacant_units where unit_label = '1A'), 'old unit vacant again');
select tests.check((select count(*) from public.tenant_timeline(tests.var('tn')::uuid)) >= 3, 'timeline has the leases');
select tests.check(not exists (select 1 from public.notifications where title = 'Lease terminated'), 'a move isn''t a termination alert');
-- An expiring lease still alerts staff (the cast bug made this fail).
update public.leases set status = 'expiring' where id = (select lease_id from public.tenant_directory where id = tests.var('tn')::uuid);
select tests.check(exists (select 1 from public.notifications where title = 'Lease expiring soon'), 'expiring lease alerts staff');

-- A viewer can read but not change leases; another organization sees nothing.
@as user eeeeeeee-0000-0000-0000-000000000002
select tests.check((select count(*) from public.tenant_directory) = 1, 'viewer reads');
do $$ begin
  perform public.create_tenant_with_lease('Nope', '', '', 'eeeeeeee-0000-0000-0000-00000000f002', 1900, '2026-02-01', '2027-01-31');
  raise exception 'CHECK FAILED: a viewer added a tenant';
exception when insufficient_privilege then null; end $$;
@as user ffffffff-0000-0000-0000-000000000001
select tests.check((select count(*) from public.tenant_directory) = 0 and (select count(*) from public.vacant_units) = 0, 'other org sees nothing');
do $$ begin
  perform public.create_tenant_with_lease('Intruder', '', '', 'eeeeeeee-0000-0000-0000-00000000f002', 1900, '2026-02-01', '2027-01-31');
  raise exception 'CHECK FAILED: wrote into another organization';
exception when no_data_found then null; end $$;

@as admin
select 'live data: tenants and leases' as passed;
