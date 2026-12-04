-- Step 12: pro accounting.
@as user aaaaaaaa-0000-0000-0000-000000000001
-- Org A is on the starter plan: Premium writes are refused.
do $$ begin
  insert into public.loans (organization_id, lender, principal, annual_rate, amortization_months, starts_on)
  values (gen_random_uuid(), 'RBC', 400000, 0.0479, 300, '2024-01-01');
  raise exception 'CHECK FAILED: loan saved without Premium';
exception when insufficient_privilege then null; end $$;

@as admin
update public.organizations set plan = 'premium' where id = 'aaaaaaaa-0000-0000-0000-0000000000aa';

@as user aaaaaaaa-0000-0000-0000-000000000001
insert into public.loans (organization_id, property_id, lender, principal, annual_rate, amortization_months, starts_on)
values (gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'RBC', 400000, 0.0479, 300, '2024-01-01');
select tests.check((select compounding from public.loans) = 'semi_annual', 'Canadian mortgages compound semi-annually by default');
insert into public.capital_assets (organization_id, property_id, name, cca_class, capital_cost, land_cost, acquired_on, available_on)
values (gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'Maple Court building', '1', 820000, 400000, '2021-06-01', '2021-06-01');
do $$ begin
  insert into public.capital_assets (organization_id, name, cca_class, capital_cost, acquired_on, available_on)
  values (gen_random_uuid(), 'Mystery', 'other', 1000, '2025-01-01', '2025-01-01');
  raise exception 'CHECK FAILED: other class without a rate';
exception when check_violation then null; end $$;

-- Bank feed: the server writes connections, accounts and transactions.
@as admin
insert into public.bank_connections (id, organization_id, login_id, institution)
values ('55555555-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'secret-login-id', 'Flinks Capital');
insert into public.bank_accounts (id, organization_id, connection_id, external_id, title)
values ('55555555-0000-0000-0000-0000000000a1', 'aaaaaaaa-0000-0000-0000-0000000000aa', '55555555-0000-0000-0000-000000000001', 'acc1', 'Chequing');
insert into public.bank_transactions (organization_id, account_id, external_id, posted_on, description, debit, credit) values
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '55555555-0000-0000-0000-0000000000a1', 't1', '2026-11-03', 'TORONTO HYDRO ELECTRIC', 142.10, null),
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '55555555-0000-0000-0000-0000000000a1', 't2', '2026-11-01', 'E-TRANSFER RENT T ONE', null, 2100),
  ('aaaaaaaa-0000-0000-0000-0000000000aa', '55555555-0000-0000-0000-0000000000a1', 't3', '2026-11-05', 'HOME DEPOT #7051', 66.04, null);

@as user aaaaaaaa-0000-0000-0000-000000000001
do $$ begin
  perform login_id from public.bank_connections;
  raise exception 'CHECK FAILED: staff read the login id';
exception when insufficient_privilege then null; end $$;
select tests.check((select institution from public.bank_connections) = 'Flinks Capital', 'staff see the connection');
insert into public.bank_rules (organization_id, match_text, action, category, property_id)
values (gen_random_uuid(), 'toronto hydro', 'expense', 'utilities', 'aaaaaaaa-0000-0000-0000-00000000a001');
insert into public.bank_rules (organization_id, match_text, action) values (gen_random_uuid(), 'e-transfer rent', 'ignored');
do $$ begin
  insert into public.bank_rules (organization_id, match_text, action) values (gen_random_uuid(), 'x%', 'expense');
  raise exception 'CHECK FAILED: expense rule without a category';
exception when check_violation then null; end $$;
do $$ begin
  update public.bank_transactions set status = 'ignored';
  if found then raise exception 'CHECK FAILED: staff wrote transactions directly'; end if;
end $$;

@as admin
set role service_role;
select tests.check(public.apply_bank_rules('aaaaaaaa-0000-0000-0000-0000000000aa') = 2, 'two sorted by rules');
reset role;

@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select status from public.bank_transactions where external_id = 't1') = 'expense', 'hydro became an expense');
select tests.check((select category from public.expenses e join public.bank_transactions t on t.expense_id = e.id where t.external_id = 't1') = 'utilities', 'in its category');
select tests.check((select status from public.bank_transactions where external_id = 't2') = 'ignored', 'rent deposit ignored (the rent roll counts it)');
select tests.check((select status from public.bank_transactions where external_id = 't3') = 'new', 'unmatched waits in the inbox');
select public.sort_bank_transaction((select id from public.bank_transactions where external_id = 't3'), 'expense', 'repairs', null);
select tests.check((select amount from public.expenses e join public.bank_transactions t on t.expense_id = e.id where t.external_id = 't3') = 66.04, 'sorted by hand');
do $$ begin
  perform public.sort_bank_transaction((select id from public.bank_transactions where external_id = 't2'), 'expense', 'other', null);
  raise exception 'CHECK FAILED: money in made an expense';
exception when raise_exception then null; end $$;
select public.sort_bank_transaction((select id from public.bank_transactions where external_id = 't3'), 'ignored');
select tests.check((select deleted_at is not null from public.expenses e join public.bank_transactions t on t.expense_id = e.id where t.external_id = 't3'), 'ignoring removes its expense');

@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.loans) = 0, 'Org B sees no loans');
select tests.check((select count(*) from public.bank_transactions) = 0, 'Org B sees no bank transactions');
do $$ begin
  perform public.sort_bank_transaction((select id from public.bank_transactions limit 1), 'ignored');
  raise exception 'CHECK FAILED: Org B sorted Org A''s transaction';
exception when insufficient_privilege then null; end $$;
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.capital_assets) = 0, 'tenants see no assets');
@as admin
update public.organizations set plan = 'starter' where id = 'aaaaaaaa-0000-0000-0000-0000000000aa';
select 'step 12 pro accounting' as passed;
