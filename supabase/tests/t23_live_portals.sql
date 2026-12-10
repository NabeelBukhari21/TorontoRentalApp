-- Live data, part 5: the portals load everything for a signed-in tenant and
-- vendor. Uses Org H from t21 and t22.
@as admin
update public.organizations set support_email = 'hello@orgh.example', phone = '416-555-0100'
 where id = 'cdcd0000-0000-0000-0000-0000000000cd';

@as user cdcd0000-0000-0000-0000-000000000002
select tests.check(public.my_participant_role() = 'tenant', 'role: tenant');
select tests.check(a->>'tenant_name' = 'Tess Tenant' and a->>'conversation_id' = tests.var('conv')
  and a->'landlord'->>'name' = 'Org H' and a->'landlord'->>'email' = 'hello@orgh.example', 'tenant account with their thread and landlord')
  from (select public.my_tenant_account() as a) x;
select tests.check(public.my_vendor_account() is null, 'a tenant has no vendor account');
-- What the portal loads next: their lease, their ledger, their repairs.
select tests.check((select count(*) from public.tenant_directory) = 1 and (select unit_label from public.tenant_directory) = '3B', 'their own lease only');
select tests.check((select count(*) from public.rent_roll(current_date)) = 1, 'their own rent only');
select tests.check((select count(*) from public.tenant_ledger('cdcd0000-0000-0000-0000-00000000c001') where entry_kind = 'rent_charge') >= 1, 'their ledger');
select tests.check((select count(*) from public.tenant_ledger('cdcd0000-0000-0000-0000-00000000c002')) = 0, 'not the neighbour''s ledger');
select tests.check((select count(*) from public.maintenance_board where tenant_id = 'cdcd0000-0000-0000-0000-00000000c001') >= 1, 'their repairs');

@as user cdcd0000-0000-0000-0000-000000000003
select tests.check(public.my_participant_role() = 'vendor', 'role: vendor');
insert into tests.vars select 'vconv', (public.my_vendor_account()->>'conversation_id');
select tests.check(a->>'company' = 'Pipe Pros' and a->>'contact_name' = 'Pat Plumber' and a->'client'->>'name' = 'Org H', 'vendor account')
  from (select public.my_vendor_account() as a) x;
select tests.check((public.my_vendor_account()->>'conversation_id') = tests.var('vconv'), 'the same thread every time');
select public.send_message(tests.var('vconv')::uuid, 'Parts arrive Friday.');
select tests.check((select count(*) from public.tenant_directory) = 0 and (select count(*) from public.rent_roll(current_date)) = 0, 'a vendor sees no tenants or rent');

@as user cdcd0000-0000-0000-0000-000000000001
select tests.check(public.my_participant_role() = 'staff', 'role: staff');
select tests.check(name = 'Pipe Pros' and role = 'vendor' and unread = 1, 'staff see the vendor''s message')
  from public.inbox() where id = tests.var('vconv')::uuid;
select tests.check(public.my_tenant_account() is null and public.my_vendor_account() is null, 'staff have no portal account');

@as admin
select 'live data: portals' as passed;
