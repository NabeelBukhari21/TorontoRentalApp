-- Step 6: listings.
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into public.listings (id, organization_id, property_id, unit_id, title, description, rent, status) values
  ('88888888-0000-0000-0000-000000000001', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b002',
   'Bright 1-bed at Maple Court', 'Sunny, quiet, close to the subway.', 1950, 'draft');
select tests.check((select organization_id from public.listings) = 'aaaaaaaa-0000-0000-0000-0000000000aa', 'org stamped');
do $$ begin
  insert into public.listings (property_id, unit_id, title, rent) values
    ('aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b002', 'Second open listing', 2000);
  raise exception 'CHECK FAILED: two open listings on one unit';
exception when unique_violation then null; end $$;
do $$ begin
  insert into public.listings (property_id, unit_id, title, rent) values
    ('aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b003', 'Wrong building', 2000);
  raise exception 'CHECK FAILED: unit from another property';
exception when check_violation then null; end $$;
insert into tests.vars select 'ltok', public.issue_public_link('listing', '88888888-0000-0000-0000-000000000001');
insert into tests.vars select 'feed', public.issue_listing_feed();

@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.listings) = 0, 'Org B sees no listings');
do $$ begin
  perform public.issue_public_link('listing', '88888888-0000-0000-0000-000000000001');
  raise exception 'CHECK FAILED: Org B linked A''s listing';
exception when insufficient_privilege then null; end $$;

@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.listings) = 0, 'tenants see no listings table rows');

@as anon
do $$ begin
  perform public.public_page_listing(tests.var('ltok'));
  raise exception 'CHECK FAILED: anon called page function';
exception when insufficient_privilege then null; end $$;

@as admin
set role service_role;
select tests.check(public.public_page_listing(tests.var('ltok')) is null, 'draft shows nothing');
select tests.check((public.listing_feed(tests.var('feed')) -> 'listings') = '[]'::jsonb, 'draft not in feed');
reset role;

@as user aaaaaaaa-0000-0000-0000-000000000001
update public.listings set status = 'live' where id = '88888888-0000-0000-0000-000000000001';
select tests.check((select published_at from public.listings) is not null, 'published_at stamped');

@as admin
set role service_role;
select tests.check((public.public_page_listing(tests.var('ltok')) ->> 'title') = 'Bright 1-bed at Maple Court', 'live page shows');
select tests.check((public.public_page_listing(tests.var('ltok')) -> 'address' ->> 'unit') is null, 'unit number hidden by default');
select tests.check((public.public_page_listing(tests.var('ltok')) -> 'address' ->> 'city') = 'Toronto', 'city shown');
select tests.check(jsonb_array_length(public.listing_feed(tests.var('feed')) -> 'listings') = 1, 'live in feed');
select tests.check(public.listing_feed(repeat('0', 64)) is null, 'bad feed token');
reset role;

@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select view_count from public.listings) = 3, 'views counted');
update public.listings set in_feed = false;
-- A new feed token retires the old one.
insert into tests.vars select 'feed2', public.issue_listing_feed();
@as admin
set role service_role;
select tests.check(public.listing_feed(tests.var('feed')) is null, 'old feed revoked');
select tests.check(jsonb_array_length(public.listing_feed(tests.var('feed2')) -> 'listings') = 0, 'not in feed when turned off');
reset role;
@as user aaaaaaaa-0000-0000-0000-000000000001
update public.listings set status = 'leased';
@as admin
set role service_role;
select tests.check((public.public_page_listing(tests.var('ltok')) ->> 'status') = 'leased'
  and public.public_page_listing(tests.var('ltok')) ->> 'description' is null, 'leased shows only that');
reset role;
select 'step 6 listings' as passed;
