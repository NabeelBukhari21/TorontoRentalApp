-- Step 7: leads.
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into public.listings (id, organization_id, property_id, unit_id, title, rent, status) values
  ('88888888-0000-0000-0000-000000000002', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a002', 'aaaaaaaa-0000-0000-0000-00000000b003',
   'Birch House main floor', 2400, 'live');
insert into tests.vars select 'l2', public.issue_public_link('listing', '88888888-0000-0000-0000-000000000002');

@as admin
set role service_role;
do $$ begin
  perform public.public_action_listing_inquire(tests.var('l2'), '{"name":"Ana","consent":true}');
  raise exception 'CHECK FAILED: no contact accepted';
exception when raise_exception then null; end $$;
do $$ begin
  perform public.public_action_listing_inquire(tests.var('l2'), '{"name":"Ana","email":"ana@example.com"}');
  raise exception 'CHECK FAILED: no consent accepted';
exception when raise_exception then null; end $$;
select public.public_action_listing_inquire(tests.var('l2'), '{"name":"Ana Diaz","email":"ana@example.com","consent":true,
  "move_in_on":"2027-01-01","occupants":2,"has_pets":true,"pets_detail":"One cat","smokes":false,"income_range":"5k_8k",
  "age":"33","children":"2","organization_id":"bbbbbbbb-0000-0000-0000-0000000000bb"}');
select tests.check((select count(*) from public.leads) = 1, 'lead created');
select tests.check((select organization_id from public.leads) = 'aaaaaaaa-0000-0000-0000-0000000000aa', 'org from the listing, not the visitor');
select tests.check(not exists (select 1 from public.leads where message like '%33%'), 'unasked fields dropped');
select tests.check((public.public_action_listing_inquire(tests.var('l2'), '{"name":"Ana Diaz","email":"ANA@example.com","consent":true}') ->> 'duplicate') = 'true', 'same day duplicate');
select public.public_action_listing_inquire(tests.var('l2'), '{"name":"Bot","email":"bot@example.com","consent":true,"website":"spam.example"}');
select tests.check((select count(*) from public.leads) = 1, 'honeypot drops bots');

-- Phone numbers.
insert into public.listing_phone_numbers (organization_id, listing_id, e164, forward_to)
  values ('aaaaaaaa-0000-0000-0000-0000000000aa', '88888888-0000-0000-0000-000000000002', '+14165550100', '+14165550199');
select tests.check((public.record_phone_lead('+14165550100', '+16475551234', 'sms', 'Is it still available?') ->> 'forward_to') = '+14165550199', 'sms lead');
select public.record_phone_lead('+14165550100', '+16475551234', 'sms', 'Can I see it Saturday?');
select tests.check((select count(*) from public.leads where phone = '+16475551234') = 1, 'texts merge into one lead');
select tests.check(public.record_phone_lead('+14165559999', '+16475551234', 'sms', 'hi') is null, 'unknown number ignored');
reset role;

@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.leads) = 0, 'Org B sees no leads');
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.leads) = 0, 'tenants see no leads');
@as anon
do $$ begin
  perform public.public_action_listing_inquire(tests.var('l2'), '{}');
  raise exception 'CHECK FAILED: anon called inquire directly';
exception when insufficient_privilege then null; end $$;
@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select count(*) from public.leads) = 2, 'staff see both');
update public.leads set status = 'contacted' where name = 'Ana Diaz';
select tests.check(exists (select 1 from public.leads where status = 'contacted'), 'staff update status');
@as admin
select 'step 7 leads' as passed;
