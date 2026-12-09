-- Step 19: staff hear about leads, viewings, signings and applications.
@as admin
set role service_role;
insert into public.leads (organization_id, name) values ('aaaaaaaa-0000-0000-0000-0000000000aa', 'Quinn Lead');
reset role;
@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check(exists (select 1 from public.notifications where title = 'New lead' and body like 'Quinn Lead%'), 'new lead notified');
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check(not exists (select 1 from public.notifications where title = 'New lead'), 'not to another organization');
@as admin
select 'step 19 wrap-up' as passed;
