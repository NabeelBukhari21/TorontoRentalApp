-- Step 11: accounting.
@as admin
set session_replication_role = replica;
insert into public.vendors (id, organization_id, company_name) values
  ('77777777-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'Leak Busters');
insert into public.payments (organization_id, lease_id, tenant_id, property_id, amount, kind, status, due_on) values
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000a001', 2100, 'rent', 'paid', '2026-11-01'),
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000a001', 2100, 'rent', 'scheduled', '2026-12-01'),
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000a001', 75, 'parking', 'paid', '2026-11-01'),
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-00000000a001', 2100, 'deposit', 'paid', '2026-01-01');
set session_replication_role = origin;

@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select count(*) from public.accounting_income) = 3, 'deposits aren''t income');
select tests.check((select sum(amount) from public.accounting_income where t776_line = '8141') = 4200, 'rent earned, paid or not');
select tests.check((select sum(amount) from public.accounting_income where t776_line = '8141' and collected) = 2100, 'collected tracked');
select tests.check((select t776_line from public.accounting_income where kind = 'parking') = '8230', 'parking is other income');

insert into public.expenses (organization_id, property_id, category, vendor, amount, sales_tax, spent_on)
values (gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'insurance', 'Maple Mutual', 1800, 0, '2026-03-01');
select tests.check((select organization_id from public.expenses) = 'aaaaaaaa-0000-0000-0000-0000000000aa', 'org stamped');
select tests.check((select created_by from public.expenses) = 'aaaaaaaa-0000-0000-0000-000000000001', 'who added it');
do $$ begin
  insert into public.expenses (organization_id, category, amount, spent_on, source) values (gen_random_uuid(), 'repairs', 10, '2026-01-01', 'repair');
  raise exception 'CHECK FAILED: hand-made repair expense';
exception when insufficient_privilege then null; end $$;
do $$ begin
  insert into public.expenses (organization_id, amount, sales_tax, spent_on) values (gen_random_uuid(), 10, 20, '2026-01-01');
  raise exception 'CHECK FAILED: tax bigger than the total';
exception when check_violation then null; end $$;

-- A finished repair becomes an expense, and follows the repair.
insert into public.maintenance_requests (id, organization_id, property_id, title, status, assigned_vendor_id)
values ('66666666-0000-0000-0000-000000000001', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001',
        'Kitchen sink leak', 'in_progress', '77777777-0000-0000-0000-000000000001');
select tests.check(not exists (select 1 from public.expenses where source = 'repair'), 'no cost yet, no expense');
update public.maintenance_requests set status = 'completed', actual_cost = 340, resolved_at = '2026-11-20' where id = '66666666-0000-0000-0000-000000000001';
select tests.check((select amount from public.expenses where source = 'repair') = 340, 'repair flows in');
select tests.check((select vendor from public.expenses where source = 'repair') = 'Leak Busters', 'with its vendor');
select tests.check((select spent_on from public.expenses where source = 'repair') = '2026-11-20', 'dated when resolved');
update public.maintenance_requests set actual_cost = 385 where id = '66666666-0000-0000-0000-000000000001';
select tests.check((select amount from public.expenses where source = 'repair') = 385, 'expense follows the cost');
update public.expenses set category = 'capital' where source = 'repair';
select tests.check((select category from public.expenses where source = 'repair') = 'capital', 'staff can call it capital');
do $$ begin
  update public.expenses set amount = 1 where source = 'repair';
  raise exception 'CHECK FAILED: staff changed a repair''s amount';
exception when raise_exception then null; end $$;
update public.maintenance_requests set status = 'cancelled' where id = '66666666-0000-0000-0000-000000000001';
select tests.check((select deleted_at is not null from public.expenses where source = 'repair'), 'cancelled repair drops out');

@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.expenses) = 0, 'Org B sees no expenses');
select tests.check((select count(*) from public.accounting_income) = 0, 'Org B sees no income');
do $$ begin
  insert into public.expenses (organization_id, property_id, amount, spent_on)
  values (gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 50, '2026-01-01');
  raise exception 'CHECK FAILED: Org B booked an expense on Org A''s property';
exception when insufficient_privilege then null; end $$;
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.expenses) = 0, 'tenants see no expenses');
@as admin
select 'step 11 accounting' as passed;
