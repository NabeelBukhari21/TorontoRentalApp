-- Live data, part 2: the rent roll, arrears, recording payments, the ledger.
-- Dates are relative to today, so the test reads the same any month.
@as admin
set session_replication_role = replica;
insert into auth.users (id, email) values
  ('abab0000-0000-0000-0000-000000000001', 'g@example.com'),
  ('abab0000-0000-0000-0000-000000000002', 'gview@example.com');
insert into public.organizations (id, name, slug) values ('abab0000-0000-0000-0000-0000000000ab', 'Org G', 'org-g');
insert into public.users (id, organization_id, email, role) values
  ('abab0000-0000-0000-0000-000000000001', 'abab0000-0000-0000-0000-0000000000ab', 'g@example.com', 'owner'),
  ('abab0000-0000-0000-0000-000000000002', 'abab0000-0000-0000-0000-0000000000ab', 'gview@example.com', 'viewer')
  on conflict (id) do update set organization_id = excluded.organization_id, role = excluded.role;
insert into public.properties (id, organization_id, name) values
  ('abab0000-0000-0000-0000-00000000a001', 'abab0000-0000-0000-0000-0000000000ab', 'Oak Row');
insert into public.units (id, organization_id, property_id, label) values
  ('abab0000-0000-0000-0000-00000000b001', 'abab0000-0000-0000-0000-0000000000ab', 'abab0000-0000-0000-0000-00000000a001', '1'),
  ('abab0000-0000-0000-0000-00000000b002', 'abab0000-0000-0000-0000-0000000000ab', 'abab0000-0000-0000-0000-00000000a001', '2');
insert into public.tenants (id, organization_id, full_name) values
  ('abab0000-0000-0000-0000-00000000c001', 'abab0000-0000-0000-0000-0000000000ab', 'Owen Oak'),
  ('abab0000-0000-0000-0000-00000000c002', 'abab0000-0000-0000-0000-0000000000ab', 'Lena Longtime');
-- Owen: added to Purrperty three months ago.
insert into public.leases (id, organization_id, unit_id, property_id, primary_tenant_id, tenant_ids, status, rent,
                           term_start, term_end, rent_due_day, created_at) values
  ('abab0000-0000-0000-0000-00000000d001', 'abab0000-0000-0000-0000-0000000000ab', 'abab0000-0000-0000-0000-00000000b001',
   'abab0000-0000-0000-0000-00000000a001', 'abab0000-0000-0000-0000-00000000c001', '{abab0000-0000-0000-0000-00000000c001}',
   'active', 2000, (date_trunc('month', current_date) - interval '3 months')::date,
   (date_trunc('month', current_date) + interval '9 months')::date, 1, now() - interval '3 months'),
-- Lena: lease began two years ago, but was only added to Purrperty today.
  ('abab0000-0000-0000-0000-00000000d002', 'abab0000-0000-0000-0000-0000000000ab', 'abab0000-0000-0000-0000-00000000b002',
   'abab0000-0000-0000-0000-00000000a001', 'abab0000-0000-0000-0000-00000000c002', '{abab0000-0000-0000-0000-00000000c002}',
   'active', 1500, (current_date - interval '2 years')::date, (current_date + interval '1 year')::date, 1, now());
-- Owen paid month -3 in full and $500 of month -2.
insert into public.payments (organization_id, lease_id, tenant_id, property_id, amount, kind, method, status, due_on, paid_at) values
  ('abab0000-0000-0000-0000-0000000000ab', 'abab0000-0000-0000-0000-00000000d001', 'abab0000-0000-0000-0000-00000000c001',
   'abab0000-0000-0000-0000-00000000a001', 2000, 'rent', 'e_transfer', 'paid', (date_trunc('month', current_date) - interval '3 months')::date, now() - interval '3 months'),
  ('abab0000-0000-0000-0000-0000000000ab', 'abab0000-0000-0000-0000-00000000d001', 'abab0000-0000-0000-0000-00000000c001',
   'abab0000-0000-0000-0000-00000000a001', 500, 'rent', 'e_transfer', 'paid', (date_trunc('month', current_date) - interval '2 months')::date, now() - interval '2 months');
set session_replication_role = origin;

@as user abab0000-0000-0000-0000-000000000001
select tests.check((select count(*) from public.rent_roll(current_date)) = 2, 'two leases on this month''s roll');
select tests.check(amount_due = 2000 and amount_paid = 0 and usual_method = 'e_transfer'
  and jsonb_array_length(arrears) = 2
  and (arrears->0->>'amount')::numeric = 1500 and (arrears->1->>'amount')::numeric = 2000, 'Owen: $1,500 and $2,000 behind')
  from public.rent_roll(current_date) where tenant_id = 'abab0000-0000-0000-0000-00000000c001';
select tests.check(jsonb_array_length(arrears) = 0, 'Lena: no invented arrears from before she was added')
  from public.rent_roll(current_date) where tenant_id = 'abab0000-0000-0000-0000-00000000c002';
select tests.check(standing = 'overdue', 'Owen is overdue in the directory') from public.tenant_directory
  where id = 'abab0000-0000-0000-0000-00000000c001';

-- Recording: never more than what's owed for the month.
do $$ begin
  perform public.record_rent_payment('abab0000-0000-0000-0000-00000000c001', (date_trunc('month', current_date) - interval '2 months')::date,
                                     1600, 'cheque', current_date);
  raise exception 'CHECK FAILED: took more than was owed';
exception when invalid_parameter_value then null; end $$;
do $$ begin
  perform public.record_rent_payment('abab0000-0000-0000-0000-00000000c001', current_date, 100, 'cash', current_date + 1);
  raise exception 'CHECK FAILED: a payment from the future';
exception when invalid_parameter_value then null; end $$;
select public.record_rent_payment('abab0000-0000-0000-0000-00000000c001', (date_trunc('month', current_date) - interval '2 months')::date,
                                  1500, 'cheque', current_date, ' 1042 ', 'Back rent');
select public.record_rent_payment('abab0000-0000-0000-0000-00000000c001', (date_trunc('month', current_date) - interval '1 month')::date,
                                  2000, 'e_transfer', current_date);
select public.record_rent_payment('abab0000-0000-0000-0000-00000000c001', current_date, 2000, 'e_transfer', current_date, 'CA9x');
select tests.check(amount_paid = 2000 and jsonb_array_length(arrears) = 0, 'caught up')
  from public.rent_roll(current_date) where tenant_id = 'abab0000-0000-0000-0000-00000000c001';
select tests.check(standing = 'active', 'standing follows') from public.tenant_directory where id = 'abab0000-0000-0000-0000-00000000c001';
select tests.check(external_reference = '1042' and memo = 'Back rent', 'reference trimmed, note kept')
  from public.payments where method = 'cheque' and tenant_id = 'abab0000-0000-0000-0000-00000000c001';

-- Ledger: four monthly charges, five payments, balance zero.
select tests.check((select count(*) from public.tenant_ledger('abab0000-0000-0000-0000-00000000c001') where entry_kind = 'rent_charge') = 4, 'four charges');
select tests.check((select sum(amount) from public.tenant_ledger('abab0000-0000-0000-0000-00000000c001')) = 0, 'balance zero');

-- Reminders noted; viewers can't record.
select public.note_rent_reminder('abab0000-0000-0000-0000-00000000c002', current_date);
select tests.check(reminded_at is not null, 'reminder shows on the roll')
  from public.rent_roll(current_date) where tenant_id = 'abab0000-0000-0000-0000-00000000c002';
@as user abab0000-0000-0000-0000-000000000002
do $$ begin
  perform public.record_rent_payment('abab0000-0000-0000-0000-00000000c002', current_date, 100, 'cash', current_date);
  raise exception 'CHECK FAILED: a viewer recorded a payment';
exception when insufficient_privilege then null; end $$;
@as user ffffffff-0000-0000-0000-000000000001
select tests.check((select count(*) from public.rent_roll(current_date) where tenant_id::text like 'abab%') = 0, 'other orgs see nothing');
do $$ begin
  perform public.record_rent_payment('abab0000-0000-0000-0000-00000000c002', current_date, 100, 'cash', current_date);
  raise exception 'CHECK FAILED: recorded rent in another organization';
exception when no_data_found then null; end $$;

@as admin
select 'live data: rent roll' as passed;
