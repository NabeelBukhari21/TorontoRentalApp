-- Step 16: vendor invites, quotes, invoices, request media.

@as admin
set session_replication_role = replica;
insert into auth.users (id, email) values ('55555555-0000-0000-0000-000000000001', 'v1@example.com'),
                                         ('55555555-0000-0000-0000-000000000002', 'v2@example.com');
insert into public.users (id, email) values ('55555555-0000-0000-0000-000000000001', 'v1@example.com'),
                                            ('55555555-0000-0000-0000-000000000002', 'v2@example.com') on conflict (id) do nothing;
insert into public.vendors (id, organization_id, company_name, trades) values
  ('66666666-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Rapid Plumbing', '{plumbing}');
insert into public.maintenance_requests (id, organization_id, property_id, unit_id, tenant_id, title, category, assigned_vendor_id, status) values
  ('77777777-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000a001',
   'aaaaaaaa-0000-0000-0000-00000000b001', '22222222-0000-0000-0000-000000000001', 'Kitchen sink leaking', 'plumbing',
   '66666666-0000-0000-0000-000000000001', 'scheduled');
set session_replication_role = origin;

-- Invites: staff make a code; tenants and other orgs can't.
@as user 11111111-0000-0000-0000-000000000001
do $$ begin
  perform public.invite_vendor('66666666-0000-0000-0000-000000000001');
  raise exception 'CHECK FAILED: a tenant invited a vendor';
exception when insufficient_privilege then null; end $$;
@as user bbbbbbbb-0000-0000-0000-000000000001
do $$ begin
  perform public.invite_vendor('66666666-0000-0000-0000-000000000001');
  raise exception 'CHECK FAILED: Org B invited Org A''s vendor';
exception when insufficient_privilege then null; end $$;
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into tests.vars values ('old_code', public.invite_vendor('66666666-0000-0000-0000-000000000001'));
insert into tests.vars values ('code', public.invite_vendor('66666666-0000-0000-0000-000000000001'));
select tests.check(tests.var('code') ~ '^[A-Z2-9]{8}$', 'an 8-character code');
select tests.check((select count(*) from public.vendor_invites where code_hash = encode(sha256(convert_to(tests.var('code'), 'UTF8')), 'hex')) = 1, 'only its hash is stored');

-- The vendor claims: the old code no longer works; the new one links once.
@as user 55555555-0000-0000-0000-000000000001
do $$ begin
  perform public.claim_vendor_invite(tests.var('old_code'));
  raise exception 'CHECK FAILED: an older code still worked';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
select tests.check(public.claim_vendor_invite(lower(tests.var('code'))) = '66666666-0000-0000-0000-000000000001', 'linked (case doesn''t matter)');
select tests.check(public.current_vendor_id() = '66666666-0000-0000-0000-000000000001', 'now the vendor');
@as user 55555555-0000-0000-0000-000000000002
do $$ begin
  perform public.claim_vendor_invite(tests.var('code'));
  raise exception 'CHECK FAILED: a code worked twice';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;
@as user 11111111-0000-0000-0000-000000000001
do $$ begin
  perform public.claim_vendor_invite('ANYTHING');
  raise exception 'CHECK FAILED: a tenant claimed a vendor invite';
exception when insufficient_privilege then null; end $$;

-- Quotes: only the assigned vendor quotes; a new quote replaces the pending one.
@as user 55555555-0000-0000-0000-000000000002
do $$ begin
  perform public.submit_repair_quote('77777777-0000-0000-0000-000000000001', 100, 'x');
  raise exception 'CHECK FAILED: a stranger quoted';
exception when insufficient_privilege then null; end $$;
@as user 55555555-0000-0000-0000-000000000001
select public.submit_repair_quote('77777777-0000-0000-0000-000000000001', 450, 'New cartridge and labour');
insert into tests.vars values ('quote', public.submit_repair_quote('77777777-0000-0000-0000-000000000001', 420, 'New cartridge and labour')::text);
select tests.check((select count(*) from public.repair_quotes where status = 'pending') = 1, 'one pending quote');
select tests.check((select count(*) from public.repair_quotes where status = 'withdrawn') = 1, 'the first was replaced');

@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.repair_quotes) = 0, 'tenants don''t see quotes');
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.repair_quotes) = 0, 'Org B sees none');

@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check(exists (select 1 from public.notifications where title = 'Quote to approve'), 'staff told');
select public.decide_repair_quote(tests.var('quote')::uuid, true, 'Go ahead');
select tests.check((select estimated_cost from public.maintenance_requests where id = '77777777-0000-0000-0000-000000000001') = 420, 'estimate set');
do $$ begin
  perform public.decide_repair_quote(tests.var('quote')::uuid, false);
  raise exception 'CHECK FAILED: decided twice';
exception when raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;

-- Invoice: the final cost; over the quote by more than 10% tells staff.
@as user 55555555-0000-0000-0000-000000000001
select tests.check(exists (select 1 from public.notifications where title = 'Quote approved'), 'vendor told');
select public.submit_repair_invoice('77777777-0000-0000-0000-000000000001', 520);
update public.maintenance_requests set status = 'completed', resolved_at = now() where id = '77777777-0000-0000-0000-000000000001';
@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select actual_cost from public.maintenance_requests where id = '77777777-0000-0000-0000-000000000001') = 520, 'final cost recorded');
select tests.check(exists (select 1 from public.notifications where title = 'Invoice over the quote'), 'over the quote flagged');
select tests.check((select amount from public.expenses where maintenance_request_id = '77777777-0000-0000-0000-000000000001' and deleted_at is null) = 520, 'it''s an expense now');

-- Media: the request's tenant, staff and vendor; nobody else.
@as user 11111111-0000-0000-0000-000000000001
insert into storage.objects (bucket_id, name) values ('maintenance-media',
  'aaaaaaaa-0000-0000-0000-0000000000aa/77777777-0000-0000-0000-000000000001/leak.mp4');
@as user 55555555-0000-0000-0000-000000000001
select tests.check((select count(*) from storage.objects where bucket_id = 'maintenance-media') = 1, 'vendor sees the video');
@as user 11111111-0000-0000-0000-000000000004
select tests.check((select count(*) from storage.objects where bucket_id = 'maintenance-media') = 0, 'another tenant doesn''t');
do $$ begin
  insert into storage.objects (bucket_id, name) values ('maintenance-media',
    'aaaaaaaa-0000-0000-0000-0000000000aa/77777777-0000-0000-0000-000000000001/x.mp4');
  raise exception 'CHECK FAILED: another tenant added a file';
exception when insufficient_privilege then null; end $$;
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from storage.objects where bucket_id = 'maintenance-media') = 0, 'Org B doesn''t');

@as admin
select 'step 16 vendor work' as passed;
