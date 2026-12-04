-- Step 15: tenant insurance.

-- The landlord requires it on lease 1 (staff edit the lease as before).
@as user aaaaaaaa-0000-0000-0000-000000000001
update public.leases set insurance_required = true, insurance_min_liability = 1000000
 where id = '33333333-0000-0000-0000-000000000001';
select tests.check((select state from public.insurance_compliance where lease_id = '33333333-0000-0000-0000-000000000001') = 'missing', 'required and missing');
select tests.check((select state from public.insurance_compliance where lease_id = '33333333-0000-0000-0000-000000000003') = 'optional', 'not required elsewhere');

-- The tenant sees it's required, uploads to their own folder only.
@as user 11111111-0000-0000-0000-000000000001
select tests.check((public.tenant_insurance_status() ->> 'required')::boolean, 'tenant sees it''s required');
select tests.check((public.tenant_insurance_status() ->> 'min_liability')::numeric = 1000000, 'and the minimum');
insert into tests.vars values ('folder', public.tenant_insurance_folder());
select tests.check(tests.var('folder') = 'aaaaaaaa-0000-0000-0000-0000000000aa/22222222-0000-0000-0000-000000000001', 'own folder');
insert into storage.objects (bucket_id, name) values ('tenant-insurance', tests.var('folder') || '/policy.pdf');
do $$ begin
  insert into storage.objects (bucket_id, name) values ('tenant-insurance', 'aaaaaaaa-0000-0000-0000-0000000000aa/22222222-0000-0000-0000-000000000004/x.pdf');
  raise exception 'CHECK FAILED: wrote into another tenant''s folder';
exception when insufficient_privilege then null; end $$;
do $$ begin
  perform public.submit_tenant_insurance('APOLLO', 'P-1', 1000000, current_date, current_date + 365,
                                         'aaaaaaaa-0000-0000-0000-0000000000aa/22222222-0000-0000-0000-000000000004/x.pdf');
  raise exception 'CHECK FAILED: submitted someone else''s file';
exception when insufficient_privilege then null; end $$;
do $$ begin
  perform public.submit_tenant_insurance('APOLLO', 'P-1', 1000000, current_date - 400, current_date - 1, tests.var('folder') || '/policy.pdf');
  raise exception 'CHECK FAILED: accepted an expired policy';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
insert into tests.vars values ('p1', public.submit_tenant_insurance('APOLLO', 'P-1', 1000000, current_date, current_date + 20,
                                                                   tests.var('folder') || '/policy.pdf')::text);
select tests.check(public.tenant_insurance_status() -> 'policy' ->> 'status' = 'submitted', 'tenant sees it waiting');
select tests.check((public.tenant_insurance_status() -> 'policy') ? 'organization_id' = false, 'no internals');

-- Other tenants and organizations see nothing.
@as user 11111111-0000-0000-0000-000000000004
select tests.check((select count(*) from public.tenant_insurance_policies) = 0, 'T4 sees no one else''s');
select tests.check((select count(*) from storage.objects where bucket_id = 'tenant-insurance') = 0, 'nor their files');
do $$ begin
  perform public.review_tenant_insurance(tests.var('p1')::uuid, true);
  raise exception 'CHECK FAILED: a tenant reviewed insurance';
exception when insufficient_privilege then null; end $$;
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.tenant_insurance_policies) = 0, 'Org B sees nothing');
do $$ begin
  perform public.review_tenant_insurance(tests.var('p1')::uuid, true);
  raise exception 'CHECK FAILED: Org B reviewed it';
exception when insufficient_privilege then null; end $$;

-- The landlord sees it, can read the file, and must give a reason to reject.
@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select state from public.insurance_compliance where lease_id = '33333333-0000-0000-0000-000000000001') = 'submitted', 'waiting for review');
select tests.check((select count(*) from storage.objects where bucket_id = 'tenant-insurance') = 1, 'staff read the file');
select tests.check(exists (select 1 from public.notifications where title = 'Tenant insurance to check'), 'staff told');
do $$ begin
  perform public.review_tenant_insurance(tests.var('p1')::uuid, false, '  ');
  raise exception 'CHECK FAILED: rejected without a reason';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
select public.review_tenant_insurance(tests.var('p1')::uuid, true);
select tests.check((select state from public.insurance_compliance where lease_id = '33333333-0000-0000-0000-000000000001') = 'expiring', 'accepted, lapses within 30 days');
do $$ begin
  update public.tenant_insurance_policies set status = 'accepted';
  if found then raise exception 'CHECK FAILED: staff wrote a policy row directly'; end if;
end $$;

@as user 11111111-0000-0000-0000-000000000001
select tests.check(exists (select 1 from public.notifications where title = 'Insurance accepted'), 'tenant told');

-- Reminders: 30 days out, 7 days out, and after it lapses; each once.
@as admin
set role service_role;
select tests.check((select kind from public.due_insurance_reminders(current_date - 10)) = 'expires_in_30', '30 days before');
select tests.check((select kind from public.due_insurance_reminders(current_date + 13)) = 'expires_in_7', '7 days before');
select tests.check((select kind from public.due_insurance_reminders(current_date + 21)) = 'expired', 'after it lapses');
select tests.check(not exists (select 1 from public.due_insurance_reminders(current_date + 5)), 'not on other days');
insert into public.insurance_reminder_log (policy_id, kind) values (tests.var('p1')::uuid, 'expires_in_7');
select tests.check(not exists (select 1 from public.due_insurance_reminders(current_date + 13)), 'only once');
reset role;

-- Renewing replaces it: the old policy gets no more reminders.
@as user 11111111-0000-0000-0000-000000000001
insert into storage.objects (bucket_id, name) values ('tenant-insurance', tests.var('folder') || '/renewal.pdf');
select public.submit_tenant_insurance('APOLLO', 'P-2', 2000000, current_date + 20, current_date + 385, tests.var('folder') || '/renewal.pdf');
@as admin
set role service_role;
select tests.check(not exists (select 1 from public.due_insurance_reminders(current_date + 21)), 'renewed: no lapse reminder');
reset role;

@as anon
do $$ begin
  perform public.tenant_insurance_status();
  raise exception 'CHECK FAILED: anon read insurance status';
exception when insufficient_privilege then null; end $$;

@as admin
select 'step 15 tenant insurance' as passed;
