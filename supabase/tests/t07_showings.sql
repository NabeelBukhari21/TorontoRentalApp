-- Step 8: showings.
-- Times are built in Toronto time, two days out, so the 8 a.m.–8 p.m. rule
-- is tested the way a landlord would see it.
@as admin
create or replace function tests.toronto(p_hour numeric) returns timestamptz language sql as $$
  select ((date_trunc('day', now() at time zone 'America/Toronto') + interval '2 days'
           + make_interval(secs => p_hour * 3600)) at time zone 'America/Toronto');
$$;
grant execute on function tests.toronto to public;

@as user aaaaaaaa-0000-0000-0000-000000000001
-- A vacant unit (102: its lease expired) and the occupied one from step 7 (Birch House).
insert into public.listings (id, organization_id, property_id, unit_id, title, rent, status) values
  ('88888888-0000-0000-0000-000000000003', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b002',
   'Unit 102', 1950, 'live');
insert into tests.vars select 'l3', public.issue_public_link('listing', '88888888-0000-0000-0000-000000000003');

insert into public.showing_slots (id, organization_id, listing_id, starts_at, ends_at, capacity) values
  ('99999999-0000-0000-0000-000000000001', gen_random_uuid(), '88888888-0000-0000-0000-000000000003', tests.toronto(21), tests.toronto(21.5), 1);
select tests.check((select organization_id from public.showing_slots where id = '99999999-0000-0000-0000-000000000001')
  = 'aaaaaaaa-0000-0000-0000-0000000000aa', 'org stamped from the session');
select tests.check(not (select occupied from public.showing_slots where id = '99999999-0000-0000-0000-000000000001'), 'vacant unit: any hour');

-- Occupied: the tenancy must be ending, and 8 a.m.–8 p.m.
do $$ begin
  insert into public.showing_slots (listing_id, starts_at, ends_at) values
    ('88888888-0000-0000-0000-000000000002', tests.toronto(10), tests.toronto(10.5));
  raise exception 'CHECK FAILED: occupied without tenancy ending';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
do $$ begin
  insert into public.showing_slots (listing_id, starts_at, ends_at, tenancy_ending) values
    ('88888888-0000-0000-0000-000000000002', tests.toronto(19.5), tests.toronto(20.5), true);
  raise exception 'CHECK FAILED: after 8 p.m. accepted';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
insert into public.showing_slots (id, listing_id, starts_at, ends_at, tenancy_ending, occupied, capacity) values
  ('99999999-0000-0000-0000-000000000002', '88888888-0000-0000-0000-000000000002', tests.toronto(18), tests.toronto(19), true, false, 3);
select tests.check((select occupied from public.showing_slots where id = '99999999-0000-0000-0000-000000000002'), 'occupied stamped by the server');

@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.showing_slots) = 0, 'Org B sees no showings');
do $$ begin
  insert into public.showing_slots (listing_id, starts_at, ends_at) values
    ('88888888-0000-0000-0000-000000000003', tests.toronto(12), tests.toronto(13));
  raise exception 'CHECK FAILED: Org B added a time to Org A''s listing';
exception when insufficient_privilege then null; end $$;

-- The tenant at Birch House sees the times, not who's coming.
@as user 11111111-0000-0000-0000-000000000004
select tests.check((select count(*) from public.showing_slots) = 1, 'tenant sees showings in their home');
select tests.check((select count(*) from public.showing_bookings) = 0, 'tenant sees no bookings');
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.showing_slots) = 0, 'other tenants see nothing');

-- Booking from the listing page.
@as admin
set role service_role;
select tests.check(jsonb_array_length(public.public_page_listing(tests.var('l3')) -> 'showings') = 1, 'page lists the open time');
do $$ begin
  perform public.public_action_listing_book(tests.var('l3'), '{"slot_id":"99999999-0000-0000-0000-000000000001","name":"Kai","email":"kai@example.com"}');
  raise exception 'CHECK FAILED: no consent accepted';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
do $$ begin
  perform public.public_action_listing_book(tests.var('l3'), '{"slot_id":"99999999-0000-0000-0000-000000000002","name":"Kai","email":"kai@example.com","consent":true}');
  raise exception 'CHECK FAILED: booked a time from another listing';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
insert into tests.vars select 'b1', public.public_action_listing_book(tests.var('l3'),
  '{"slot_id":"99999999-0000-0000-0000-000000000001","name":"Kai Reyes","email":"Kai@Example.com","consent":true,"organization_id":"bbbbbbbb-0000-0000-0000-0000000000bb"}') ->> 'manage_token';
select tests.check(tests.var('b1') ~ '^[0-9a-f]{64}$', 'booking returns a cancel link');
select tests.check((select status from public.leads where email = 'kai@example.com') = 'showing', 'new lead made, marked showing');
select tests.check((select organization_id from public.showing_bookings) = 'aaaaaaaa-0000-0000-0000-0000000000aa', 'org from the listing');
select tests.check(jsonb_array_length(public.public_page_listing(tests.var('l3')) -> 'showings') = 0, 'a full time leaves the page');
do $$ begin
  perform public.public_action_listing_book(tests.var('l3'), '{"slot_id":"99999999-0000-0000-0000-000000000001","name":"Lee","email":"lee@example.com","consent":true}');
  raise exception 'CHECK FAILED: overbooked';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
select tests.check((public.public_page_showing(tests.var('b1')) ->> 'can_cancel') = 'true', 'booking page');
select tests.check((public.public_page_showing(tests.var('b1')) -> 'listing') ? 'description' = false, 'booking page leaves out the ad');
select public.public_action_showing_cancel(tests.var('b1'), '{}');
select tests.check((select status from public.showing_bookings) = 'cancelled', 'cancelled from the link');
select tests.check(jsonb_array_length(public.public_page_listing(tests.var('l3')) -> 'showings') = 1, 'the seat is free again');
-- An existing inquiry is reused.
select public.public_action_listing_book(tests.var('l3'), '{"slot_id":"99999999-0000-0000-0000-000000000001","name":"Kai R","email":"kai@example.com","consent":true}');
select tests.check((select count(*) from public.leads where email = 'kai@example.com') = 1, 'one lead per person');
reset role;

-- Reminders: none yet (two days out), one once it's within a day.
@as admin
select tests.check((select count(*) from public.due_showing_reminders()) = 0, 'not due two days out');
update public.showing_slots set starts_at = now() + interval '5 hours', ends_at = now() + interval '6 hours'
 where id = '99999999-0000-0000-0000-000000000001';
select tests.check((select count(*) from public.due_showing_reminders()) = 1, 'due within a day');

@as user aaaaaaaa-0000-0000-0000-000000000001
update public.showing_bookings set status = 'attended' where status = 'booked';
select tests.check((select checked_in_at is not null from public.showing_bookings where status = 'attended'), 'check-in time stamped');
update public.showing_bookings set status = 'no_show' where status = 'attended';
select tests.check((select checked_in_at is null from public.showing_bookings where status = 'no_show'), 'no-show clears check-in');
-- Cancelling a time cancels its bookings.
insert into public.showing_bookings (slot_id, name, email) values ('99999999-0000-0000-0000-000000000002', 'Walk-in', 'w@example.com');
update public.showing_slots set status = 'cancelled' where id = '99999999-0000-0000-0000-000000000002';
select tests.check((select status from public.showing_bookings where name = 'Walk-in') = 'cancelled', 'cancelled time cancels bookings');

@as anon
do $$ begin
  perform public.public_action_listing_book(tests.var('l3'), '{}');
  raise exception 'CHECK FAILED: anon called book directly';
exception when insufficient_privilege then null; end $$;
@as admin
select 'step 8 showings' as passed;
