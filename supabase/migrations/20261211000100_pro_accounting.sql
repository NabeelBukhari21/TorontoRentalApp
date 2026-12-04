-- ============================================================================
--  Purrperty — Round 2 · Step 12 · Pro accounting (Premium)
-- ============================================================================
--  • Capital assets for capital cost allowance (CCA): buildings and the
--    things in them, each with its CRA class. The app works out the maximum
--    CCA per year from CRA's rules (T4036 chapter 4, the classes page and
--    the accelerated investment incentive page); land is never depreciable.
--  • Mortgages and loans: interest is deductible (T776 line 8710), principal
--    isn't. The app builds each loan's schedule; Canadian fixed-rate
--    mortgages compound semi-annually.
--  • Bank feeds through Flinks: accounts and transactions come in through
--    the bank-feed Edge Function (secrets server-side), and rules sort them
--    into expenses. Staff never see the Flinks login id.
--
--  Premium is the server's rule as well as the app's:
--  current_org_has_premium() guards every write here.
-- ============================================================================

create or replace function public.current_org_has_premium()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.org_has_premium(public.current_org_id());
$$;

revoke all on function public.current_org_has_premium from public, anon;
grant execute on function public.current_org_has_premium to authenticated;

-- ── Capital assets ──────────────────────────────────────────────────────────

create type cca_class as enum ('1', '3', '6', '8', '10', '10.1', '12', '50', 'other');

create table public.capital_assets (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  property_id      uuid references public.properties (id) on delete set null,
  name             text not null check (length(trim(name)) between 1 and 120),
  cca_class        cca_class not null,
  -- Only for 'other': the class's rate from CRA, e.g. 0.08.
  custom_rate      numeric(5,4) check (custom_rate is null or custom_rate between 0.01 and 1),
  -- The building's (or item's) cost, fees included. Never the land.
  capital_cost     numeric(14,2) not null check (capital_cost > 0),
  -- For the record: what the land cost. Land isn't depreciable.
  land_cost        numeric(14,2) check (land_cost is null or land_cost >= 0),
  acquired_on      date not null,
  -- When it became available for use; decides the first-year rule.
  available_on     date not null,
  -- From last year's return, when the asset predates Purrperty: undepreciated
  -- capital cost at the start of opening_year.
  opening_ucc      numeric(14,2) check (opening_ucc is null or opening_ucc >= 0),
  opening_year     smallint check (opening_year is null or opening_year between 1972 and 2100),
  disposed_on      date,
  proceeds         numeric(14,2) check (proceeds is null or proceeds >= 0),
  -- Made from a capital expense (step 11), if it was.
  expense_id       uuid unique references public.expenses (id) on delete set null,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted_at       timestamptz,
  check (available_on >= acquired_on),
  check ((cca_class = 'other') = (custom_rate is not null)),
  check ((opening_ucc is null) = (opening_year is null)),
  check (disposed_on is null or disposed_on >= acquired_on)
);

create index capital_assets_org_idx on public.capital_assets (organization_id) where deleted_at is null;

-- ── Loans ───────────────────────────────────────────────────────────────────

create type loan_compounding as enum ('semi_annual', 'monthly');
create type loan_frequency as enum ('monthly', 'semi_monthly', 'biweekly', 'weekly');

create table public.loans (
  id                  uuid primary key default gen_random_uuid(),
  organization_id     uuid not null references public.organizations (id) on delete cascade,
  property_id         uuid references public.properties (id) on delete set null,
  lender              text not null check (length(trim(lender)) between 1 and 120),
  principal           numeric(14,2) not null check (principal > 0),
  -- Yearly rate as a fraction, e.g. 0.0479.
  annual_rate         numeric(6,5) not null check (annual_rate >= 0 and annual_rate < 0.5),
  compounding         loan_compounding not null default 'semi_annual',
  frequency           loan_frequency not null default 'monthly',
  amortization_months smallint not null check (amortization_months between 1 and 600),
  starts_on           date not null,
  -- Blank: worked out from the rate and amortization.
  payment             numeric(12,2) check (payment is null or payment > 0),
  -- Interest only on the part used for the rental (e.g. 1.0 for all of it).
  rental_share        numeric(4,3) not null default 1 check (rental_share > 0 and rental_share <= 1),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  deleted_at          timestamptz
);

create index loans_org_idx on public.loans (organization_id) where deleted_at is null;

-- ── Bank feeds ──────────────────────────────────────────────────────────────

create type bank_connection_status as enum ('connected', 'syncing', 'error', 'disconnected', 'unknown');
create type bank_transaction_status as enum ('new', 'expense', 'ignored', 'unknown');

create table public.bank_connections (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  provider         text not null default 'flinks' check (provider ~ '^[a-z0-9_]{2,40}$'),
  -- Flinks' loginId. Read only by the server (column grants below).
  login_id         text,
  institution      text check (institution is null or length(institution) <= 120),
  status           bank_connection_status not null default 'connected',
  last_synced_at   timestamptz,
  last_error       text check (last_error is null or length(last_error) <= 300),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (provider, login_id)
);

create table public.bank_accounts (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  connection_id    uuid not null references public.bank_connections (id) on delete cascade,
  external_id      text not null,
  title            text,
  last_four        text check (last_four is null or last_four ~ '^[0-9]{1,4}$'),
  category         text,
  currency         text check (currency is null or currency ~ '^[A-Z]{3}$'),
  balance          numeric(14,2),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (connection_id, external_id)
);

create table public.bank_rules (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  -- Matches when the description contains this, any case.
  match_text       text not null check (length(trim(match_text)) between 2 and 80),
  action           bank_transaction_status not null check (action in ('expense', 'ignored')),
  category         expense_category check (category is null or category <> 'unknown'),
  property_id      uuid references public.properties (id) on delete set null,
  priority         smallint not null default 100,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  check (action <> 'expense' or category is not null)
);

create table public.bank_transactions (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  account_id       uuid not null references public.bank_accounts (id) on delete cascade,
  external_id      text not null,
  posted_on        date not null,
  description      text not null default '',
  -- Money out and money in, as the bank reports them.
  debit            numeric(14,2) check (debit is null or debit >= 0),
  credit           numeric(14,2) check (credit is null or credit >= 0),
  status           bank_transaction_status not null default 'new',
  expense_id       uuid unique references public.expenses (id) on delete set null,
  rule_id          uuid references public.bank_rules (id) on delete set null,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (account_id, external_id)
);

create index bank_transactions_inbox_idx on public.bank_transactions (organization_id, status, posted_on desc);

alter type expense_source add value if not exists 'bank';

-- ── Stamping, RLS ───────────────────────────────────────────────────────────

do $$
declare t text;
begin
  foreach t in array array['capital_assets', 'loans', 'bank_connections', 'bank_accounts', 'bank_rules', 'bank_transactions']
  loop
    execute format('create trigger %I before insert on public.%I for each row execute function public.force_org_id_or_trusted()',
                   t || '_force_org_id', t);
    execute format('create trigger %I before update on public.%I for each row execute function public.touch_updated_at()',
                   t || '_touch_updated_at', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format($p$create policy %I on public.%I for select to authenticated
                      using (organization_id = public.current_org_id() and public.is_staff())$p$, t || '_select', t);
  end loop;
  -- Staff on Premium write their own assets, loans and rules.
  foreach t in array array['capital_assets', 'loans', 'bank_rules']
  loop
    execute format($p$create policy %I on public.%I for all to authenticated
                      using (organization_id = public.current_org_id() and public.can_manage_portfolio())
                      with check (organization_id = public.current_org_id() and public.can_manage_portfolio()
                                  and public.current_org_has_premium())$p$, t || '_write', t);
  end loop;
end;
$$;

-- Connections and accounts are written by bank-feed only. The login id
-- never leaves the server.
revoke select on public.bank_connections from authenticated;
grant select (id, organization_id, provider, institution, status, last_synced_at, last_error, created_at, updated_at)
  on public.bank_connections to authenticated;

-- Properties on these rows must be the organization's own.
create or replace function public.pro_accounting_property_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.property_id is not null and not exists (
      select 1 from public.properties where id = new.property_id and organization_id = new.organization_id) then
    raise exception 'That property isn''t yours' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger capital_assets_property_guard before insert or update on public.capital_assets
  for each row execute function public.pro_accounting_property_guard();
create trigger loans_property_guard before insert or update on public.loans
  for each row execute function public.pro_accounting_property_guard();
create trigger bank_rules_property_guard before insert or update on public.bank_rules
  for each row execute function public.pro_accounting_property_guard();

-- ── Sorting a bank transaction (staff) ──────────────────────────────────────
--  An expense: makes (or updates) its expense row, dated and priced as the
--  bank says. Ignored: e.g. rent coming in, which the rent roll already
--  counts, or a transfer between your own accounts.

create or replace function public.sort_bank_transaction(
  p_transaction_id uuid, p_action bank_transaction_status,
  p_category expense_category default null, p_property_id uuid default null
)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  t public.bank_transactions;
  v_expense uuid;
begin
  if not public.can_manage_portfolio() or not public.current_org_has_premium() then
    raise exception 'Bank feeds are part of Premium' using errcode = '42501';
  end if;
  select * into t from public.bank_transactions
   where id = p_transaction_id and organization_id = public.current_org_id() for update;
  if not found then
    raise exception 'That transaction isn''t yours' using errcode = '42501';
  end if;
  if p_property_id is not null and not exists (
      select 1 from public.properties where id = p_property_id and organization_id = t.organization_id) then
    raise exception 'That property isn''t yours' using errcode = '42501';
  end if;

  if p_action = 'expense' then
    if coalesce(t.debit, 0) <= 0 then
      raise exception 'Only money going out can be an expense' using errcode = 'P0001';
    end if;
    if p_category is null or p_category = 'unknown' then
      raise exception 'Choose a category' using errcode = 'P0001';
    end if;
    if t.expense_id is null then
      insert into public.expenses (organization_id, property_id, category, vendor, description, amount, spent_on, source, created_by)
      values (t.organization_id, p_property_id, p_category, left(t.description, 120), 'From your bank feed',
              t.debit, t.posted_on, 'bank', auth.uid())
      returning id into v_expense;
    else
      update public.expenses set category = p_category, property_id = p_property_id, deleted_at = null
       where id = t.expense_id;
      v_expense := t.expense_id;
    end if;
    update public.bank_transactions set status = 'expense', expense_id = v_expense where id = t.id;
  elsif p_action = 'ignored' then
    update public.expenses set deleted_at = coalesce(deleted_at, now()) where id = t.expense_id;
    update public.bank_transactions set status = 'ignored' where id = t.id;
  else
    update public.expenses set deleted_at = coalesce(deleted_at, now()) where id = t.expense_id;
    update public.bank_transactions set status = 'new' where id = t.id;
  end if;
end;
$$;

revoke all on function public.sort_bank_transaction from public, anon;
grant execute on function public.sort_bank_transaction to authenticated;

-- ── Server: rules on new transactions ───────────────────────────────────────
--  Called by bank-feed after a sync. The first matching rule (lowest
--  priority number, then oldest) sorts each new transaction.

create or replace function public.apply_bank_rules(p_org uuid)
returns integer
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  t public.bank_transactions;
  r public.bank_rules;
  v_expense uuid;
  sorted integer := 0;
begin
  for t in select * from public.bank_transactions where organization_id = p_org and status = 'new' for update
  loop
    select * into r from public.bank_rules
     where organization_id = p_org and t.description ilike '%' || replace(replace(match_text, '%', '\%'), '_', '\_') || '%'
       and (action = 'ignored' or coalesce(t.debit, 0) > 0)
     order by priority, created_at limit 1;
    continue when not found;
    if r.action = 'expense' then
      insert into public.expenses (organization_id, property_id, category, vendor, description, amount, spent_on, source)
      values (p_org, r.property_id, r.category, left(t.description, 120), 'From your bank feed', t.debit, t.posted_on, 'bank')
      returning id into v_expense;
      update public.bank_transactions set status = 'expense', expense_id = v_expense, rule_id = r.id where id = t.id;
    else
      update public.bank_transactions set status = 'ignored', rule_id = r.id where id = t.id;
    end if;
    sorted := sorted + 1;
  end loop;
  return sorted;
end;
$$;

revoke all on function public.apply_bank_rules from public, anon, authenticated;
grant execute on function public.apply_bank_rules to service_role;

alter publication supabase_realtime add table public.bank_transactions;
