-- Live data, part 3: one repair, seen and moved by staff, tenant and vendor.
@as admin
set session_replication_role = replica;
insert into auth.users (id, email) values
  ('cdcd0000-0000-0000-0000-000000000001', 'h@example.com'),
  ('cdcd0000-0000-0000-0000-000000000002', 'tenant-h@example.com'),
  ('cdcd0000-0000-0000-0000-000000000003', 'vendor-h@example.com'),
  ('cdcd0000-0000-0000-0000-000000000004', 'tenant-h2@example.com');
insert into public.organizations (id, name, slug) values ('cdcd0000-0000-0000-0000-0000000000cd', 'Org H', 'org-h');
insert into public.users (id, organization_id, email, full_name, role) values
  ('cdcd0000-0000-0000-0000-000000000001', 'cdcd0000-0000-0000-0000-0000000000cd', 'h@example.com', 'Hana Owner', 'owner')
  on conflict (id) do update set organization_id = excluded.organization_id, role = excluded.role, full_name = excluded.full_name;
insert into public.users (id, email) values
  ('cdcd0000-0000-0000-0000-000000000002', 'tenant-h@example.com'),
  ('cdcd0000-0000-0000-0000-000000000003', 'vendor-h@example.com'),
  ('cdcd0000-0000-0000-0000-000000000004', 'tenant-h2@example.com') on conflict (id) do nothing;
insert into public.properties (id, organization_id, name) values ('cdcd0000-0000-0000-0000-00000000a001', 'cdcd0000-0000-0000-0000-0000000000cd', 'Cedar Court');
insert into public.units (id, organization_id, property_id, label) values
  ('cdcd0000-0000-0000-0000-00000000b001', 'cdcd0000-0000-0000-0000-0000000000cd', 'cdcd0000-0000-0000-0000-00000000a001', '3B'),
  ('cdcd0000-0000-0000-0000-00000000b002', 'cdcd0000-0000-0000-0000-0000000000cd', 'cdcd0000-0000-0000-0000-00000000a001', '4B');
insert into public.tenants (id, organization_id, full_name, portal_user_id) values
  ('cdcd0000-0000-0000-0000-00000000c001', 'cdcd0000-0000-0000-0000-0000000000cd', 'Tess Tenant', 'cdcd0000-0000-0000-0000-000000000002'),
  ('cdcd0000-0000-0000-0000-00000000c002', 'cdcd0000-0000-0000-0000-0000000000cd', 'Nell Neighbour', 'cdcd0000-0000-0000-0000-000000000004');
insert into public.leases (organization_id, unit_id, property_id, primary_tenant_id, tenant_ids, status, rent, term_start, term_end) values
  ('cdcd0000-0000-0000-0000-0000000000cd', 'cdcd0000-0000-0000-0000-00000000b001', 'cdcd0000-0000-0000-0000-00000000a001',
   'cdcd0000-0000-0000-0000-00000000c001', '{cdcd0000-0000-0000-0000-00000000c001}', 'active', 1800, '2026-01-01', '2027-12-31'),
  ('cdcd0000-0000-0000-0000-0000000000cd', 'cdcd0000-0000-0000-0000-00000000b002', 'cdcd0000-0000-0000-0000-00000000a001',
   'cdcd0000-0000-0000-0000-00000000c002', '{cdcd0000-0000-0000-0000-00000000c002}', 'active', 1800, '2026-01-01', '2027-12-31');
insert into public.vendors (id, organization_id, company_name, contact_name, trades, portal_user_id) values
  ('cdcd0000-0000-0000-0000-00000000e001', 'cdcd0000-0000-0000-0000-0000000000cd', 'Pipe Pros', 'Pat Plumber', '{plumbing}', 'cdcd0000-0000-0000-0000-000000000003');
set session_replication_role = origin;

-- The tenant reports a leak in their own unit, not their neighbour's.
@as user cdcd0000-0000-0000-0000-000000000002
insert into tests.vars select 'mreq', public.create_maintenance_request('cdcd0000-0000-0000-0000-00000000a001', 'cdcd0000-0000-0000-0000-00000000b001',
  'Kitchen tap leaking', 'Drips all night', 'plumbing', 'high', true, 'Weekdays')::text;
do $$ begin
  perform public.create_maintenance_request('cdcd0000-0000-0000-0000-00000000a001', 'cdcd0000-0000-0000-0000-00000000b002',
    'Not my unit', null, 'general', 'low');
  raise exception 'CHECK FAILED: reported for someone else''s unit';
exception when insufficient_privilege then null; end $$;
select public.attach_request_media(tests.var('mreq')::uuid,
  array['cdcd0000-0000-0000-0000-0000000000cd/' || tests.var('mreq') || '/photo-1.jpg'],
  'cdcd0000-0000-0000-0000-0000000000cd/' || tests.var('mreq') || '/video.mov');
do $$ begin
  perform public.attach_request_media(tests.var('mreq')::uuid, array['someone-else/x.jpg']);
  raise exception 'CHECK FAILED: attached a file from another folder';
exception when invalid_parameter_value then null; end $$;
select tests.check(tenant_name = 'Tess Tenant' and unit_label = '3B' and access_window = 'Weekdays'
  and jsonb_array_length(photos) = 1 and video_path like '%video.mov', 'tenant sees their request with media')
  from public.maintenance_board where id = tests.var('mreq')::uuid;
@as user cdcd0000-0000-0000-0000-000000000004
select tests.check((select count(*) from public.maintenance_board where id = tests.var('mreq')::uuid) = 0, 'the neighbour can''t see it');

-- Staff assign the plumber and leave an internal note.
@as user cdcd0000-0000-0000-0000-000000000001
select public.assign_request_vendor(tests.var('mreq')::uuid, 'cdcd0000-0000-0000-0000-00000000e001');
select public.add_request_comment(tests.var('mreq')::uuid, 'Tenant mentioned water under the sink too', true);
select public.add_request_comment(tests.var('mreq')::uuid, 'Pipe Pros will be in touch', false);
select public.mark_request_reply_sent(tests.var('mreq')::uuid);
select tests.check(status = 'in_progress' and vendor_company = 'Pipe Pros', 'assigned and in progress')
  from public.maintenance_board where id = tests.var('mreq')::uuid;

-- The vendor sees it, not the internal note; books, then finishes.
@as user cdcd0000-0000-0000-0000-000000000003
select tests.check(jsonb_array_length(comments) = 1 and comments->0->>'author' = 'Hana Owner', 'vendor reads the public comment only')
  from public.maintenance_board where id = tests.var('mreq')::uuid;
do $$ begin
  update public.maintenance_requests set actual_cost = 99999 where id = tests.var('mreq')::uuid;
  if found then raise exception 'CHECK FAILED: vendor edited the request directly'; end if;
end $$;
do $$ begin
  perform public.book_request_visit(tests.var('mreq')::uuid, now() - interval '1 hour');
  raise exception 'CHECK FAILED: booked in the past';
exception when invalid_parameter_value then null; end $$;
select public.book_request_visit(tests.var('mreq')::uuid, now() + interval '2 days', 'Bring a new cartridge');
do $$ begin
  perform public.vendor_complete_job(tests.var('mreq')::uuid, '   ');
  raise exception 'CHECK FAILED: finished without saying what was done';
exception when invalid_parameter_value then null; end $$;
select public.vendor_complete_job(tests.var('mreq')::uuid, 'Replaced the cartridge');
do $$ begin
  perform public.set_request_status(tests.var('mreq')::uuid, 'new');
  raise exception 'CHECK FAILED: vendor used a staff action';
exception when insufficient_privilege then null; end $$;

-- The tenant sees the progress in plain words, without the internal note.
@as user cdcd0000-0000-0000-0000-000000000002
select tests.check(status = 'completed' and scheduled_for is not null, 'tenant sees it done') from public.maintenance_board where id = tests.var('mreq')::uuid;
select tests.check(not exists (select 1 from jsonb_array_elements(comments) c where c->>'body' like '%under the sink%'), 'internal note hidden from the tenant')
  from public.maintenance_board where id = tests.var('mreq')::uuid;
select tests.check(exists (select 1 from jsonb_array_elements(comments) c where c->>'author' = 'Pat Plumber' and c->>'body' like 'Marked done%'), 'vendor''s note by name')
  from public.maintenance_board where id = tests.var('mreq')::uuid;
select tests.check((select count(*) from public.request_timeline(tests.var('mreq')::uuid)) >= 4, 'timeline: received, assigned, booked, done');

-- A second job: the vendor declines, staff hear about it.
@as user cdcd0000-0000-0000-0000-000000000001
insert into tests.vars select 'mreq2', public.create_maintenance_request('cdcd0000-0000-0000-0000-00000000a001', null,
  'Hallway light out', null, 'electrical', 'low')::text;
select public.assign_request_vendor(tests.var('mreq2')::uuid, 'cdcd0000-0000-0000-0000-00000000e001');
@as user cdcd0000-0000-0000-0000-000000000003
select public.vendor_decline_job(tests.var('mreq2')::uuid, 'Not electrical work');
select tests.check((select count(*) from public.maintenance_board where id = tests.var('mreq2')::uuid) = 0, 'declined job leaves the vendor''s list');
@as user cdcd0000-0000-0000-0000-000000000001
select tests.check(status = 'new' and vendor_id is null and unit_label is null, 'back to new, unassigned, common area')
  from public.maintenance_board where id = tests.var('mreq2')::uuid;
select tests.check(exists (select 1 from public.notifications where title = 'A vendor declined a job'), 'staff told');

@as user ffffffff-0000-0000-0000-000000000001
select tests.check((select count(*) from public.maintenance_board where organization_id = 'cdcd0000-0000-0000-0000-0000000000cd') = 0, 'other orgs see nothing');

@as admin
select 'live data: maintenance' as passed;
