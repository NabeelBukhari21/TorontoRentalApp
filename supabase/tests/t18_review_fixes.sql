-- Review fix 1: a property edit with the payload the app sends (enum, integers,
-- nulls) saves, and a stale version is refused without writing.
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into tests.vars select 'v', version::text from public.properties where id = 'aaaaaaaa-0000-0000-0000-00000000a001';
insert into tests.vars select 'r', public.update_if_current('properties', 'aaaaaaaa-0000-0000-0000-00000000a001', tests.var('v')::int,
  '{"name":"Maple Court East","kind":"multi_unit","address_line1":"1 Maple St","address_city":"Toronto","address_postal_code":"M5V 1A1","neighborhood":null,"year_built":1962,"square_feet":5400}'::jsonb, 'tok-1')::text;
select tests.check((tests.var('r')::jsonb->>'conflict')::boolean = false, 'edit saved');
select tests.check(name = 'Maple Court East' and kind = 'multi_unit' and year_built = 1962 and square_feet = 5400 and neighborhood is null and origin_token = 'tok-1',
  'typed values written') from public.properties where id = 'aaaaaaaa-0000-0000-0000-00000000a001';
select tests.check(version = tests.var('v')::int + 1, 'version bumped') from public.properties where id = 'aaaaaaaa-0000-0000-0000-00000000a001';
-- The same (now stale) version again: a conflict, and nothing written.
select tests.check((public.update_if_current('properties', 'aaaaaaaa-0000-0000-0000-00000000a001', tests.var('v')::int,
  '{"name":"Lost write"}'::jsonb)->>'conflict')::boolean, 'stale version is a conflict');
select tests.check(name = 'Maple Court East', 'stale write not applied') from public.properties where id = 'aaaaaaaa-0000-0000-0000-00000000a001';
-- Columns the server owns can't be patched.
do $$ begin
  perform public.update_if_current('properties', 'aaaaaaaa-0000-0000-0000-00000000a001',
    (select version from public.properties where id = 'aaaaaaaa-0000-0000-0000-00000000a001'),
    '{"organization_id":"bbbbbbbb-0000-0000-0000-0000000000bb"}'::jsonb);
  raise exception 'CHECK FAILED: organization_id patched';
exception when others then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
end $$;

-- Review fix 3: a manager limited to Maple Court can't find Birch House
-- through search, nor its documents and conversations.
@as admin
set session_replication_role = replica;
insert into auth.users (id, email) values ('dddddddd-0000-0000-0000-000000000001', 'scoped@example.com');
insert into public.users (id, organization_id, email, full_name, role) values
  ('dddddddd-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'scoped@example.com', 'Sam Scoped', 'property_manager')
  on conflict (id) do update set organization_id = excluded.organization_id, role = excluded.role;
insert into public.member_property_scopes (user_id, organization_id, property_id) values
  ('dddddddd-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000a001');
insert into public.documents (id, organization_id, name, file_storage_path, file_name, owner_type, owner_id) values
  ('99999999-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Maple insurance', 'x/1.pdf', '1.pdf', 'property', 'aaaaaaaa-0000-0000-0000-00000000a001'),
  ('99999999-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Birch insurance', 'x/2.pdf', '2.pdf', 'property', 'aaaaaaaa-0000-0000-0000-00000000a002'),
  ('99999999-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Birch 1 lease',   'x/3.pdf', '3.pdf', 'lease',    '33333333-0000-0000-0000-000000000003');
insert into public.conversations (id, organization_id, display_name, subject_type, subject_id) values
  ('99999999-0000-0000-0000-0000000000c1', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Birch roof', 'property', 'aaaaaaaa-0000-0000-0000-00000000a002');
set session_replication_role = origin;
select public.search_upsert('aaaaaaaa-0000-0000-0000-0000000000aa', 'property', 'aaaaaaaa-0000-0000-0000-00000000a001', 'Maple Court East', null, '', null, now());
select public.search_upsert('aaaaaaaa-0000-0000-0000-0000000000aa', 'property', 'aaaaaaaa-0000-0000-0000-00000000a002', 'Birch House', null, '', null, now());
select public.search_upsert('aaaaaaaa-0000-0000-0000-0000000000aa', 'tenant', '22222222-0000-0000-0000-000000000004', 'Bea Birch', null, '', null, now());
select public.search_upsert('aaaaaaaa-0000-0000-0000-0000000000aa', 'unit', 'aaaaaaaa-0000-0000-0000-00000000b003', 'Birch House 1', null, '', null, now());
select public.search_upsert('aaaaaaaa-0000-0000-0000-0000000000aa', 'document', '99999999-0000-0000-0000-000000000003', 'Birch 1 lease', null, 'Birch lease text', null, now());

@as user dddddddd-0000-0000-0000-000000000001
select tests.check((select count(*) from public.search_index where title like '%Birch%') = 0, 'no Birch rows in search');
select tests.check((select count(*) from public.search_index where title like 'Maple%') >= 1, 'own property still found');
select tests.check((select count(*) from public.global_search('Birch')) = 0, 'global search hides Birch');
select tests.check((select count(*) from public.global_search('Maple')) >= 1, 'global search finds Maple');
select tests.check((select count(*) from public.search_suggestions('Bir')) = 0, 'no Birch suggestions');
select tests.check((select count(*) from public.documents where id in ('99999999-0000-0000-0000-000000000002', '99999999-0000-0000-0000-000000000003')) = 0, 'Birch documents hidden');
select tests.check((select count(*) from public.conversations where id = '99999999-0000-0000-0000-0000000000c1') = 0, 'Birch conversation hidden');

@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select count(*) from public.search_index where title like '%Birch%') >= 4, 'owner finds everything');
select tests.check((select count(*) from public.documents where id::text like '99999999%') = 3, 'owner sees every document');


-- Review fix 5: one open rent attempt per lease and month.
@as admin
set role service_role;
insert into tests.vars select 'a1', public.open_rent_attempt('33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001',
  '2026-12-01', 2100, 0, 'acct_1')::text;
select tests.check(tests.var('a1') is not null, 'first attempt opens');
select tests.check(public.open_rent_attempt('33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001',
  '2026-12-01', 2100, 0, 'acct_1') is null, 'a second one while the first is open is refused');
do $$ begin
  insert into public.online_payments (organization_id, lease_id, tenant_id, property_id, rent_month, amount, stripe_account_id)
  values ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001',
          'aaaaaaaa-0000-0000-0000-00000000a001', '2026-12-01', 2100, 'acct_1');
  raise exception 'CHECK FAILED: a direct second insert got past the index';
exception when unique_violation then null; end $$;
-- Closing the first (its session confirmed expired) lets a new one open.
insert into tests.vars select 'a2', public.open_rent_attempt('33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001',
  '2026-12-01', 2100, 0, 'acct_1', false, null, array[tests.var('a1')::uuid])::text;
select tests.check(tests.var('a2') is not null and tests.var('a2') <> tests.var('a1'), 'replaced after closing');
select tests.check(status = 'cancelled', 'old attempt cancelled') from public.online_payments where id = tests.var('a1')::uuid;
-- A payment on its way blocks AutoPay and checkout, even with a close list.
update public.online_payments set status = 'processing', stripe_checkout_session_id = 'cs_two' where id = tests.var('a2')::uuid;
select tests.check(public.open_rent_attempt('33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001',
  '2026-12-01', 2100, 0, 'acct_1', true, 'card', array[tests.var('a2')::uuid]) is null, 'processing blocks a new attempt');
-- Settlement: the processing one succeeds; money on the cancelled one is kept and flagged.
update public.online_payments set stripe_checkout_session_id = 'cs_one' where id = tests.var('a1')::uuid;
select tests.check(public.record_online_payment('cs_two', 'pi_two', 'succeeded', 'card'), 'second settles');
select tests.check(not public.record_online_payment('cs_one', null, 'processing', 'card'), 'processing on a cancelled one waits');
select tests.check(public.record_online_payment('cs_one', 'pi_one', 'succeeded', 'card'), 'money on a cancelled attempt is recorded');
select tests.check((select count(*) from public.payments where external_reference in ('pi_one', 'pi_two') and status = 'paid') = 2, 'both payments on the ledger');
select tests.check(exists (select 1 from public.notifications where title = 'Rent may have been paid twice'), 'staff told about the double payment');
reset role;
select tests.check(not has_function_privilege('authenticated', 'public.open_rent_attempt(uuid,uuid,date,numeric,numeric,text,boolean,online_payment_method,uuid[])', 'execute'), 'server only');


-- Review fix 6: legal acceptances live on the server, insert-only.
@as user 11111111-0000-0000-0000-000000000001
select tests.check(public.accept_legal_document('terms_of_service', 1, '1.0 (1)') is not null, 'accepted');
select tests.check(public.accept_legal_document('terms_of_service', 1, '1.0 (1)') is not null, 'again is a no-op');
select tests.check((select count(*) from public.legal_acceptances) = 1, 'one record');
do $$ begin
  update public.legal_acceptances set version = 9;
  if found then raise exception 'CHECK FAILED: acceptance rewritten'; end if;
  delete from public.legal_acceptances;
  if found then raise exception 'CHECK FAILED: acceptance deleted'; end if;
end $$;
@as user 11111111-0000-0000-0000-000000000002
select tests.check((select count(*) from public.legal_acceptances) = 0, 'not someone else''s');

-- Account deletion: a tenant leaves; their landlord's records stay.
@as user 11111111-0000-0000-0000-000000000003
select tests.check(not (public.account_deletion_preview()->>'deletes_organization')::boolean, 'a tenant deletes no workspace');
select tests.check(public.delete_my_account_data() is null, 'tenant deleted');
@as admin
delete from auth.users where id = '11111111-0000-0000-0000-000000000003';
select tests.check(portal_user_id is null, 'tenant record kept, unlinked') from public.tenants where id = '22222222-0000-0000-0000-000000000003';
-- A teammate who isn't the last admin leaves alone.
@as user cccccccc-0000-0000-0000-000000000001
select tests.check(not (public.account_deletion_preview()->>'deletes_organization')::boolean, 'a manager deletes no workspace');
-- The last owner takes the workspace and everything in it.
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((public.account_deletion_preview()->>'deletes_organization')::boolean, 'last owner: workspace goes too');
select tests.check(public.delete_my_account_data() = 'bbbbbbbb-0000-0000-0000-0000000000bb', 'returns the workspace for its files');
@as admin
delete from auth.users where id = 'bbbbbbbb-0000-0000-0000-000000000001';
select tests.check(not exists (select 1 from public.organizations where id = 'bbbbbbbb-0000-0000-0000-0000000000bb'), 'workspace deleted');
-- Org A's owner, the one everything references, can go too.
@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check(public.delete_my_account_data() = 'aaaaaaaa-0000-0000-0000-0000000000aa', 'owner with a full workspace deleted');
@as admin
delete from auth.users where id = 'aaaaaaaa-0000-0000-0000-000000000001';
select tests.check(not exists (select 1 from public.leases where organization_id = 'aaaaaaaa-0000-0000-0000-0000000000aa'), 'its records went with it');

@as admin
select 'review fixes: guarded update, search scope, rent attempts, legal, account deletion' as passed;
