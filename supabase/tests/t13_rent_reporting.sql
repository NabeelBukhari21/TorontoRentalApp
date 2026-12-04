-- Step 14: rent reporting (positive only, the tenant's choice).

-- Before the landlord connects a provider, the tenant can't opt in.
@as user 11111111-0000-0000-0000-000000000001
select tests.check(public.tenant_rent_reporting() ->> 'provider' is null, 'not offered yet');
do $$ begin
  perform public.start_rent_reporting(public.rent_reporting_consent_version());
  raise exception 'CHECK FAILED: opted in with no provider';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;

@as admin
set role service_role;
insert into public.partner_connections (organization_id, kind, provider, status, external_account_id, connected_at)
values ('aaaaaaaa-0000-0000-0000-0000000000aa', 'rent_reporting', 'frontlobby', 'connected', 'fl_landlord_1', now());
reset role;

-- The landlord can't opt a tenant in.
@as user aaaaaaaa-0000-0000-0000-000000000001
do $$ begin
  perform public.start_rent_reporting(public.rent_reporting_consent_version());
  raise exception 'CHECK FAILED: staff opted a tenant in';
exception when insufficient_privilege then null; end $$;
do $$ begin
  insert into public.rent_reporting_enrollments (organization_id, lease_id, tenant_id, provider, consent_version)
  values ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001', 'frontlobby', '2026-12-v1');
  raise exception 'CHECK FAILED: staff wrote an enrollment';
exception when insufficient_privilege then null; end $$;

-- The tenant opts in with the current wording only.
@as user 11111111-0000-0000-0000-000000000001
select tests.check(public.tenant_rent_reporting() ->> 'provider' = 'frontlobby', 'offered once connected');
do $$ begin
  perform public.start_rent_reporting('2020-01-v0');
  raise exception 'CHECK FAILED: old wording accepted';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
insert into tests.vars values ('enrollment', public.start_rent_reporting(public.rent_reporting_consent_version())::text);
select tests.check(public.start_rent_reporting(public.rent_reporting_consent_version())::text = tests.var('enrollment'), 'opting in twice is one enrollment');
select tests.check(public.tenant_rent_reporting() -> 'enrollment' ->> 'id' = tests.var('enrollment'), 'portal shows it on');

-- History: opted in four months ago. Month -3 paid on time, month -2 paid
-- late, month -1 paid in two parts both on time.
@as admin
set role service_role;
update public.rent_reporting_enrollments set consented_at = date_trunc('month', current_date) - interval '4 months';
insert into tests.vars values ('m3', (date_trunc('month', current_date) - interval '3 months')::date::text),
                              ('m2', (date_trunc('month', current_date) - interval '2 months')::date::text),
                              ('m1', (date_trunc('month', current_date) - interval '1 month')::date::text);
insert into public.payments (organization_id, lease_id, tenant_id, property_id, amount, kind, method, status, due_on, paid_at)
values
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000a001',
   2100, 'rent', 'e_transfer', 'paid', tests.var('m3')::date, tests.var('m3')::date - interval '2 days' + interval '12 hours'),
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000a001',
   2100, 'rent', 'e_transfer', 'paid', tests.var('m2')::date, tests.var('m2')::date + interval '5 days' + interval '12 hours'),
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000a001',
   1000, 'rent', 'e_transfer', 'paid', tests.var('m1')::date, tests.var('m1')::date - interval '3 days' + interval '12 hours'),
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000a001',
   1100, 'rent', 'e_transfer', 'paid', tests.var('m1')::date, tests.var('m1')::date - interval '1 day' + interval '12 hours');
select public.queue_rent_reports();
select tests.check(exists (select 1 from public.rent_report_items where rent_month = tests.var('m3')::date and amount = 2100), 'on-time month queued');
select tests.check(exists (select 1 from public.rent_report_items where rent_month = tests.var('m1')::date and amount = 2100), 'paid in parts, all on time: queued');
select tests.check(not exists (select 1 from public.rent_report_items where rent_month = tests.var('m2')::date), 'late month never queued');
select tests.check(not exists (select 1 from public.rent_report_items where paid_on > due_on), 'nothing late anywhere');
select tests.check(public.queue_rent_reports() = 0, 'queueing again adds nothing');
do $$ begin
  insert into public.rent_report_items (organization_id, enrollment_id, lease_id, tenant_id, rent_month, amount, due_on, paid_on)
  values ('aaaaaaaa-0000-0000-0000-0000000000aa', tests.var('enrollment')::uuid, '33333333-0000-0000-0000-000000000001',
          '22222222-0000-0000-0000-000000000001', tests.var('m2')::date, 2100, tests.var('m2')::date, tests.var('m2')::date + 5);
  raise exception 'CHECK FAILED: a late month was stored';
exception when check_violation then null; end $$;

select tests.check((select count(*) from public.rent_reports_to_send()) >= 2, 'ready to send');
select tests.check((select landlord_account from public.rent_reports_to_send() limit 1) = 'fl_landlord_1', 'with the landlord''s account');
select public.mark_rent_report((select id from public.rent_report_items where rent_month = tests.var('m3')::date), true, 'fl_rec_1');
select tests.check((select status from public.rent_report_items where rent_month = tests.var('m3')::date) = 'sent', 'marked sent');
reset role;

-- Who sees what.
@as user 11111111-0000-0000-0000-000000000001
select tests.check((public.tenant_rent_reporting() ->> 'months_sent')::int = 1, 'tenant sees one month sent');
@as user 11111111-0000-0000-0000-000000000004
select tests.check((select count(*) from public.rent_report_items) = 0, 'other tenants see nothing');
select tests.check(public.tenant_rent_reporting() -> 'enrollment' = 'null'::jsonb, 'T4 isn''t opted in');
@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select count(*) from public.rent_reporting_enrollments) = 1, 'landlord sees who opted in');
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.rent_report_items) = 0, 'Org B sees nothing');
@as anon
do $$ begin
  perform public.tenant_rent_reporting();
  raise exception 'CHECK FAILED: anon called tenant_rent_reporting';
exception when insufficient_privilege then null; end $$;

-- The tenant stops: anything unsent is withdrawn and nothing new is queued.
@as user 11111111-0000-0000-0000-000000000001
select public.stop_rent_reporting();
select tests.check(public.tenant_rent_reporting() -> 'enrollment' = 'null'::jsonb, 'off');
select tests.check((select status from public.rent_report_items where rent_month = tests.var('m1')::date) = 'withdrawn', 'unsent month withdrawn');
select tests.check((select status from public.rent_report_items where rent_month = tests.var('m3')::date) = 'sent', 'sent month stays sent');
do $$ begin
  perform public.stop_rent_reporting();
  raise exception 'CHECK FAILED: stopped twice';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
@as admin
set role service_role;
select tests.check((select count(*) from public.rent_reports_to_send()) = 0, 'nothing left to send');
select tests.check(public.queue_rent_reports() = 0, 'nothing queued after stopping');
reset role;

@as admin
select 'step 14 rent reporting' as passed;
