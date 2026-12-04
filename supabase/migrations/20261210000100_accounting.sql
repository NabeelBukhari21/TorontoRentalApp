-- ============================================================================
--  Purrperty — Round 2 · Step 11 · Accounting
-- ============================================================================
--  Rental income and expenses, sorted onto the lines of CRA Form T776
--  (Statement of Real Estate Rentals), by property and month.
--
--  • Income comes from the rent roll (payments). CRA's guide T4036 says
--    rental income is usually reported on the accrual method: in the period
--    it's earned, whether or not it's been received. So income is dated by
--    when rent was due; what hasn't come in yet is shown as "not yet
--    collected" rather than left out. Rent goes on line 8141; parking,
--    utilities and other charges to tenants on line 8230. Deposits aren't
--    income when received (a last month's rent deposit is rent for the
--    month it's applied to).
--  • Expenses are typed in, scanned from receipts in the app (on-device text
--    recognition), or flow in from repairs: a finished repair with a cost
--    becomes a repairs expense, kept in step with the repair.
--  • Each category maps to one T776 line. Improvements that last (capital
--    expenses) are kept apart: they're claimed over years as capital cost
--    allowance (step 12), not deducted in the year.
-- ============================================================================

create type expense_category as enum (
  'advertising',        -- 8521
  'insurance',          -- 8690
  'interest_bank',      -- 8710
  'office',             -- 8810
  'professional_fees',  -- 8860
  'management',         -- 8871
  'repairs',            -- 8960
  'salaries',           -- 9060
  'property_taxes',     -- 9180
  'travel',             -- 9200
  'utilities',          -- 9220
  'motor_vehicle',      -- 9281
  'other',              -- 9270
  'capital',            -- not deducted: capital cost allowance (step 12)
  'unknown'
);
create type expense_source as enum ('manual', 'receipt', 'repair', 'unknown');

create table public.expenses (
  id                      uuid primary key default gen_random_uuid(),
  organization_id         uuid not null references public.organizations (id) on delete cascade,
  -- Null: shared by the whole portfolio (e.g. an accountant's fee).
  property_id             uuid references public.properties (id) on delete set null,
  category                expense_category not null default 'other',
  vendor                  text check (vendor is null or length(vendor) <= 120),
  description             text check (description is null or length(description) <= 500),
  -- What was paid, sales tax included.
  amount                  numeric(12,2) not null check (amount > 0 and amount < 10000000),
  -- The GST/HST in `amount`, for anyone registered to claim it back.
  sales_tax               numeric(12,2) check (sales_tax is null or (sales_tax >= 0 and sales_tax < amount)),
  spent_on                date not null,
  -- <org>/<expense>.<ext> in the 'receipts' bucket.
  receipt_path            text,
  source                  expense_source not null default 'manual',
  maintenance_request_id  uuid unique references public.maintenance_requests (id) on delete set null,
  created_by              uuid references auth.users (id) on delete set null,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now(),
  deleted_at              timestamptz
);

create index expenses_org_date_idx on public.expenses (organization_id, spent_on desc) where deleted_at is null;
create index expenses_property_idx on public.expenses (property_id);

create trigger expenses_force_org_id before insert on public.expenses
  for each row execute function public.force_org_id_or_trusted();
create trigger expenses_touch_updated_at before update on public.expenses
  for each row execute function public.touch_updated_at();
alter table public.expenses enable row level security;
alter table public.expenses force row level security;

create policy expenses_select on public.expenses
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());
create policy expenses_write on public.expenses
  for all to authenticated
  using (organization_id = public.current_org_id() and public.can_manage_portfolio())
  with check (organization_id = public.current_org_id() and public.can_manage_portfolio());

-- A property on an expense must be the organization's own; a repair's
-- expense keeps its link (only its category and words are the staff's).
-- Not security definer: current_user is the real caller, and the property
-- check reads properties under the caller's own RLS.
create or replace function public.expenses_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.property_id is not null and not exists (
      select 1 from public.properties where id = new.property_id and organization_id = new.organization_id) then
    raise exception 'That property isn''t yours' using errcode = '42501';
  end if;
  if current_user not in ('service_role', 'postgres', 'supabase_admin') then
    if tg_op = 'INSERT' then
      new.created_by := auth.uid();
      if new.source = 'repair' or new.maintenance_request_id is not null then
        raise exception 'Repair costs come in from the repair itself' using errcode = '42501';
      end if;
    elsif old.source = 'repair' and (new.amount is distinct from old.amount
          or new.maintenance_request_id is distinct from old.maintenance_request_id
          or new.source is distinct from old.source) then
      raise exception 'Change the cost on the repair; this follows it' using errcode = 'P0001';
    end if;
  end if;
  if new.category = 'unknown' then new.category := 'other'; end if;
  return new;
end;
$$;

create trigger expenses_guard before insert or update on public.expenses
  for each row execute function public.expenses_guard();

-- ── Repairs flow in ─────────────────────────────────────────────────────────
--  A completed repair with a cost is an expense on its property, dated the
--  day it was resolved. Change the cost and the expense follows; cancel the
--  repair or clear the cost and the expense goes away. The category starts
--  as repairs; staff may move it (e.g. to capital, for a new roof).

create or replace function public.sync_repair_expense()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_vendor text;
begin
  if new.status = 'completed' and new.actual_cost is not null and new.actual_cost > 0 and new.deleted_at is null then
    select company_name into v_vendor from public.vendors where id = new.assigned_vendor_id;
    insert into public.expenses (organization_id, property_id, category, vendor, description, amount, spent_on,
                                 source, maintenance_request_id)
    values (new.organization_id, new.property_id, 'repairs', v_vendor, left(new.title, 500), new.actual_cost,
            coalesce(new.resolved_at, new.updated_at, now())::date, 'repair', new.id)
    on conflict (maintenance_request_id) do update
      set amount = excluded.amount, spent_on = excluded.spent_on, vendor = coalesce(excluded.vendor, expenses.vendor),
          property_id = excluded.property_id, deleted_at = null;
  else
    update public.expenses set deleted_at = coalesce(deleted_at, now())
     where maintenance_request_id = new.id and deleted_at is null;
  end if;
  return new;
end;
$$;

create trigger maintenance_repair_expense
  after insert or update of status, actual_cost, resolved_at, deleted_at, assigned_vendor_id
  on public.maintenance_requests
  for each row execute function public.sync_repair_expense();

-- Repairs finished before this migration.
insert into public.expenses (organization_id, property_id, category, vendor, description, amount, spent_on, source, maintenance_request_id)
select m.organization_id, m.property_id, 'repairs', v.company_name, left(m.title, 500), m.actual_cost,
       coalesce(m.resolved_at, m.updated_at)::date, 'repair', m.id
from public.maintenance_requests m
left join public.vendors v on v.id = m.assigned_vendor_id
where m.status = 'completed' and m.actual_cost > 0 and m.deleted_at is null
on conflict (maintenance_request_id) do nothing;

-- ── Income, as earned ───────────────────────────────────────────────────────
--  Read with the caller's own rights (security_invoker), so payments' RLS
--  decides what each person sees.

create view public.accounting_income
with (security_invoker = true) as
select
  p.id,
  p.organization_id,
  p.property_id,
  p.due_on as earned_on,
  case when p.kind = 'rent' then '8141' else '8230' end as t776_line,
  p.kind::text as kind,
  p.amount,
  (p.status = 'paid') as collected
from public.payments p
where p.kind in ('rent', 'utilities', 'parking', 'repair_chargeback', 'nsf_fee', 'late_fee')
  and p.status in ('scheduled', 'processing', 'paid', 'failed')
  and p.amount > 0;

comment on view public.accounting_income is
  'Rental income by the date it was earned (T4036: accrual method). Deposits, refunds and reversals are not income.';

grant select on public.accounting_income to authenticated;

-- ── Receipts ────────────────────────────────────────────────────────────────

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('receipts', 'receipts', false, 10485760, array['image/jpeg', 'image/png', 'image/heic', 'application/pdf'])
on conflict (id) do nothing;

create policy receipts_staff_read on storage.objects
  for select to authenticated
  using (bucket_id = 'receipts' and public.storage_path_in_org(name) and public.is_staff());
create policy receipts_staff_write on storage.objects
  for insert to authenticated
  with check (bucket_id = 'receipts' and public.storage_path_in_org(name) and public.can_manage_portfolio());
create policy receipts_staff_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'receipts' and public.storage_path_in_org(name) and public.can_manage_portfolio());

alter publication supabase_realtime add table public.expenses;
