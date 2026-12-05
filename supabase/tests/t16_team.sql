-- Step 17: property scopes, seats, guest inspector.

@as admin
set session_replication_role = replica;
insert into auth.users (id, email) values ('cccccccc-0000-0000-0000-000000000001', 'pm@example.com');
insert into public.users (id, organization_id, email, full_name, role) values
  ('cccccccc-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'pm@example.com', 'Pat Manager', 'property_manager')
  on conflict (id) do update set organization_id = excluded.organization_id, role = excluded.role;
insert into public.inspections (id, organization_id, property_id, unit_id, kind, status) values
  ('88888888-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000a002',
   'aaaaaaaa-0000-0000-0000-00000000b003', 'move_in', 'scheduled');
update public.organizations set plan = 'premium' where id = 'aaaaaaaa-0000-0000-0000-0000000000aa';
set session_replication_role = origin;

-- No limit yet: the manager sees both properties.
@as user cccccccc-0000-0000-0000-000000000001
select tests.check((select count(*) from public.properties) = 2, 'manager sees every property by default');
do $$ begin
  perform public.set_member_scope('cccccccc-0000-0000-0000-000000000001', '{aaaaaaaa-0000-0000-0000-00000000a001}');
  raise exception 'CHECK FAILED: a manager changed their own access';
exception when insufficient_privilege then null; end $$;

-- The owner limits them to the first property.
@as user aaaaaaaa-0000-0000-0000-000000000001
select public.set_member_scope('cccccccc-0000-0000-0000-000000000001', '{aaaaaaaa-0000-0000-0000-00000000a001}');
do $$ begin
  perform public.set_member_scope('aaaaaaaa-0000-0000-0000-000000000001', '{aaaaaaaa-0000-0000-0000-00000000a001}');
  raise exception 'CHECK FAILED: limited the owner';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
do $$ begin
  perform public.set_member_scope('cccccccc-0000-0000-0000-000000000001', '{bbbbbbbb-0000-0000-0000-00000000a001}');
  raise exception 'CHECK FAILED: scoped to another org''s property';
exception when insufficient_privilege then null; end $$;
select tests.check((select count(*) from public.properties) = 2, 'owner still sees everything');
select tests.check(exists (select 1 from public.activities where summary = 'Limited access to 1 properties'), 'logged');

@as user cccccccc-0000-0000-0000-000000000001
select tests.check((select count(*) from public.properties) = 1, 'manager sees one property');
select tests.check((select count(*) from public.units where property_id = 'aaaaaaaa-0000-0000-0000-00000000a002') = 0, 'not its units');
select tests.check((select count(*) from public.leases where property_id = 'aaaaaaaa-0000-0000-0000-00000000a002') = 0, 'nor its leases');
select tests.check((select count(*) from public.leases where property_id = 'aaaaaaaa-0000-0000-0000-00000000a001') > 0, 'but their own property''s');
select tests.check((select count(*) from public.inspections where property_id = 'aaaaaaaa-0000-0000-0000-00000000a002') = 0, 'nor its inspections');
do $$ begin
  update public.properties set name = 'Renamed' where id = 'aaaaaaaa-0000-0000-0000-00000000a002';
  if found then raise exception 'CHECK FAILED: edited a property out of scope'; end if;
end $$;

-- Tenants aren't affected.
@as user 11111111-0000-0000-0000-000000000004
select tests.check((select count(*) from public.leases) = 1, 'tenant still sees their lease');

-- Back to every property.
@as user aaaaaaaa-0000-0000-0000-000000000001
select public.set_member_scope('cccccccc-0000-0000-0000-000000000001', '{}');
@as user cccccccc-0000-0000-0000-000000000001
select tests.check((select count(*) from public.properties) = 2, 'limit removed');

-- Seats: Org B is on Free (2 seats).
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((public.current_seats() ->> 'limit')::int = 2, 'free: 2 seats');
select public.invite_member('helper@example.com', 'property_manager');
select tests.check((public.current_seats() ->> 'used')::int = 2, 'owner plus one invite');
select public.invite_member('helper@example.com', 'viewer');
do $$ begin
  perform public.invite_member('third@example.com', 'viewer');
  raise exception 'CHECK FAILED: invited past the seat limit';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((public.current_seats() ->> 'limit')::int = 10, 'premium: 10 seats');

-- Guest inspector: Premium only, one use.
@as user bbbbbbbb-0000-0000-0000-000000000001
do $$ begin
  perform public.issue_public_link('inspection', '88888888-0000-0000-0000-000000000001');
  raise exception 'CHECK FAILED: Org B shared Org A''s inspection';
exception when insufficient_privilege then null; end $$;
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into tests.vars values ('guest', public.issue_public_link('inspection', '88888888-0000-0000-0000-000000000001', interval '7 days'));

@as admin
set role service_role;
select tests.check(public.public_page_inspection(tests.var('guest')) ->> 'property' = 'Birch House', 'inspector sees the place');
do $$ begin
  perform public.public_action_inspection_submit(tests.var('guest'), '{"inspector_name":"Ivy Inspector","findings":[]}'::jsonb);
  raise exception 'CHECK FAILED: submitted an empty report';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
do $$ begin
  perform public.public_action_inspection_submit(tests.var('guest'),
    '{"inspector_name":"Ivy","findings":[{"room":"Kitchen","severity":"catastrophic"}]}'::jsonb);
  raise exception 'CHECK FAILED: accepted a made-up condition';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
select public.public_action_inspection_submit(tests.var('guest'), '{"inspector_name":"Ivy Inspector","summary":"Good shape",
  "findings":[{"room":"Kitchen","item":"Counter","severity":"minor","notes":"Small chip"},{"room":"Bathroom","severity":"ok"}]}'::jsonb);
select tests.check((select jsonb_array_length(findings) from public.inspections where id = '88888888-0000-0000-0000-000000000001') = 2, 'findings saved');
select tests.check((select guest_inspector_name from public.inspections where id = '88888888-0000-0000-0000-000000000001') = 'Ivy Inspector', 'who did it');
select tests.check(public.public_page_inspection(tests.var('guest')) is null, 'the link works once');
reset role;
@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check(exists (select 1 from public.notifications where title = 'Inspection report in'), 'team told');

@as admin
select 'step 17 team' as passed;
