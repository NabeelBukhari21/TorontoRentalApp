--  Purrperty — Live data, part 2: the rent roll and recorded payments.
--
--  One rule for what's owed, used everywhere (the rent roll, a tenant's
--  standing, the ledger, online checkout): a month's rent is the lease's
--  rent; what's paid is the paid rent payments dated in that month; a
--  payment on its way online (processing) isn't owed again.
--
--  Months are counted from when the lease was added to Purrperty (or its
--  start, if later), so a landlord bringing in a lease that began in 2024
--  doesn't see two years of rent nobody recorded as arrears.

-- What's still owed on a lease for one month. Runs as the caller.
create or replace function public.lease_month_owing(p_lease_id uuid, p_month date)
returns numeric
language sql
stable
security invoker
set search_path = public
as $$
  select greatest(0,
    l.rent
    - coalesce((select sum(p.amount) from public.payments p
                where p.lease_id = l.id and p.kind = 'rent' and p.status = 'paid'
                  and date_trunc('month', p.due_on) = date_trunc('month', p_month)), 0)
    - coalesce((select sum(o.amount) from public.online_payments o
                where o.lease_id = l.id and o.rent_month = date_trunc('month', p_month)::date
                  and o.status = 'processing'), 0))
  from public.leases l where l.id = p_lease_id;
$$;

-- The first month a lease is tracked from.
create or replace function public.lease_tracked_from(l public.leases)
returns date
language sql
immutable
as $$
  select date_trunc('month', greatest(l.term_start, l.created_at::date))::date;
$$;

-- Months before p_month still owed on a lease, oldest first (up to a year).
create or replace function public.lease_arrears(p_lease_id uuid, p_month date)
returns table (rent_month date, due_on date, amount numeric)
language sql
stable
security invoker
set search_path = public
as $$
  select m.month::date,
         make_date(extract(year from m.month)::int, extract(month from m.month)::int, l.rent_due_day),
         public.lease_month_owing(l.id, m.month::date)
    from public.leases l
    cross join lateral generate_series(
      greatest(public.lease_tracked_from(l), (date_trunc('month', p_month) - interval '12 months')::date),
      date_trunc('month', p_month) - interval '1 month', interval '1 month') as m(month)
   where l.id = p_lease_id
     and make_date(extract(year from m.month)::int, extract(month from m.month)::int, l.rent_due_day) <= current_date
     and m.month::date <= coalesce(l.term_end, m.month::date)
     and public.lease_month_owing(l.id, m.month::date) > 0
   order by 1;
$$;

-- Reminders a manager sent by hand, so the roll can say "reminded".
create table public.rent_reminders_noted (
  lease_id    uuid not null references public.leases (id) on delete cascade,
  organization_id uuid not null references public.organizations (id) on delete cascade,
  rent_month  date not null,
  noted_at    timestamptz not null default now(),
  primary key (lease_id, rent_month)
);
alter table public.rent_reminders_noted enable row level security;
alter table public.rent_reminders_noted force row level security;
create policy rent_reminders_noted_staff on public.rent_reminders_noted
  for all to authenticated
  using (organization_id = public.current_org_id() and public.is_staff())
  with check (organization_id = public.current_org_id() and public.is_staff());
grant select, insert, update on public.rent_reminders_noted to authenticated;

-- The rent roll for one month: every lease live that month.
create or replace function public.rent_roll(p_month date)
returns table (
  lease_id uuid, tenant_id uuid, tenant_name text, property_name text, unit_label text,
  due_on date, amount_due numeric, amount_paid numeric, on_its_way numeric, last_paid_at timestamptz,
  usual_method payment_method, reminded_at timestamptz, arrears jsonb
)
language sql
stable
security invoker
set search_path = public
as $$
  with m as (select date_trunc('month', p_month)::date as month)
  select l.id, t.id, t.full_name, p.name, u.label,
         make_date(extract(year from m.month)::int, extract(month from m.month)::int, l.rent_due_day),
         l.rent,
         coalesce(paid.total, 0),
         coalesce(online.total, 0),
         paid.last_at,
         coalesce((select pm.method from public.payments pm
                    where pm.lease_id = l.id and pm.status = 'paid' and pm.method <> 'unknown'
                    group by pm.method order by count(*) desc limit 1), 'e_transfer'),
         r.noted_at,
         coalesce((select jsonb_agg(jsonb_build_object('month', a.rent_month, 'due_on', a.due_on, 'amount', a.amount))
                     from public.lease_arrears(l.id, m.month) a), '[]'::jsonb)
    from m
    join public.leases l on l.deleted_at is null
     and l.status in ('active', 'expiring', 'renewed', 'terminated', 'expired')
     and public.lease_tracked_from(l) <= m.month
     and l.term_start < (m.month + interval '1 month')
     and (l.kind = 'month_to_month' or l.term_end >= m.month)
     -- A lease that was replaced counts only up to the month it ended in.
     and (l.status in ('active', 'expiring') or l.term_end >= m.month)
    join public.tenants t on t.id = l.primary_tenant_id and t.deleted_at is null
    join public.units u on u.id = l.unit_id
    join public.properties p on p.id = l.property_id
    left join lateral (select sum(pm.amount) as total, max(pm.paid_at) as last_at
                         from public.payments pm
                        where pm.lease_id = l.id and pm.kind = 'rent' and pm.status = 'paid'
                          and date_trunc('month', pm.due_on) = m.month) paid on true
    left join lateral (select sum(o.amount) as total from public.online_payments o
                        where o.lease_id = l.id and o.rent_month = m.month and o.status = 'processing') online on true
    left join public.rent_reminders_noted r on r.lease_id = l.id and r.rent_month = m.month
   -- A renewal's old and new leases can both touch a month: keep the newest per tenant.
   where not exists (
     select 1 from public.leases newer
      where newer.primary_tenant_id = l.primary_tenant_id and newer.deleted_at is null and newer.id <> l.id
        and newer.term_start > l.term_start and newer.term_start <= m.month
        and newer.status in ('active', 'expiring', 'renewed', 'terminated', 'expired'));
$$;

-- Records rent received by e-Transfer, cheque, cash and so on. The app
-- never inserts payment rows itself (payments has no insert policy); this
-- function is the one door, and it checks who's asking explicitly because
-- it runs with the owner's rights.
create or replace function public.record_rent_payment(
  p_tenant_id uuid, p_month date, p_amount numeric, p_method payment_method,
  p_received_on date, p_reference text default null, p_note text default null
)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  l public.leases;
  v_month date := date_trunc('month', p_month)::date;
  v_owing numeric;
  v_id uuid;
begin
  if not public.can_manage_portfolio() then
    raise exception 'Only owners and managers can record payments' using errcode = '42501';
  end if;
  select le.* into l
    from public.rent_roll(v_month) rr join public.leases le on le.id = rr.lease_id
   where rr.tenant_id = p_tenant_id
     and le.organization_id = public.current_org_id()
     and public.property_in_scope(le.property_id)
   limit 1;
  if not found then raise exception 'No rent for that month' using errcode = 'P0002'; end if;
  perform 1 from public.leases where id = l.id for update;   -- one payment at a time per lease

  if p_amount is null or p_amount <= 0 then raise exception 'Enter the amount received' using errcode = '22023'; end if;
  if p_received_on > current_date then raise exception 'The date received can''t be in the future' using errcode = '22023'; end if;
  v_owing := public.lease_month_owing(l.id, v_month);
  if p_amount > v_owing then
    raise exception '%', case when v_owing = 0 then to_char(v_month, 'FMMonth') || ' rent is already paid.'
                         else 'That''s more than the ' || to_char(v_owing, 'FM$999,999,990') || ' still owing for ' || to_char(v_month, 'FMMonth') || '.' end
      using errcode = '22023';
  end if;

  insert into public.payments (organization_id, lease_id, tenant_id, property_id, amount, kind, method, status,
                               due_on, paid_at, external_reference, memo)
  values (l.organization_id, l.id, p_tenant_id, l.property_id, p_amount, 'rent', p_method, 'paid',
          make_date(extract(year from v_month)::int, extract(month from v_month)::int, l.rent_due_day),
          p_received_on::timestamptz, nullif(trim(p_reference), ''), nullif(trim(p_note), ''))
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.note_rent_reminder(p_tenant_id uuid, p_month date)
returns void
language sql
volatile
security invoker
set search_path = public
as $$
  insert into public.rent_reminders_noted (lease_id, organization_id, rent_month)
  select rr.lease_id, l.organization_id, date_trunc('month', p_month)::date
    from public.rent_roll(p_month) rr join public.leases l on l.id = rr.lease_id
   where rr.tenant_id = p_tenant_id
  on conflict (lease_id, rent_month) do update set noted_at = now();
$$;

-- A tenant's account: a charge per tracked month, and every payment.
create or replace function public.tenant_ledger(p_tenant_id uuid)
returns table (entry_id text, entry_kind text, happened_on date, applies_to date, title text, amount numeric,
               method payment_method, reference text, note text)
language sql
stable
security invoker
set search_path = public
as $$
  select 'charge-' || l.id || '-' || m.month::date, 'rent_charge',
         make_date(extract(year from m.month)::int, extract(month from m.month)::int, l.rent_due_day),
         m.month::date, to_char(m.month, 'FMMonth YYYY') || ' rent', l.rent, null::payment_method, null, null
    from public.leases l
    cross join lateral generate_series(public.lease_tracked_from(l), date_trunc('month', current_date), interval '1 month') m(month)
   where l.primary_tenant_id = p_tenant_id and l.deleted_at is null
     and l.status in ('active', 'expiring', 'renewed', 'terminated', 'expired')
     and (l.kind = 'month_to_month' or l.term_end >= m.month)
     and (l.status in ('active', 'expiring') or l.term_end >= m.month)
     and not exists (select 1 from public.leases newer
                      where newer.primary_tenant_id = l.primary_tenant_id and newer.deleted_at is null and newer.id <> l.id
                        and newer.term_start > l.term_start and newer.term_start <= m.month)
  union all
  select pm.id::text, case when pm.status = 'refunded' or pm.kind = 'reversal' then 'returned' else 'payment' end,
         coalesce(pm.paid_at::date, pm.due_on), date_trunc('month', pm.due_on)::date,
         case when pm.status = 'refunded' then 'Payment returned' else 'Payment received' end,
         -pm.amount, pm.method, pm.external_reference, pm.memo
    from public.payments pm
   where pm.tenant_id = p_tenant_id and pm.kind = 'rent' and pm.status in ('paid', 'refunded');
$$;

-- A tenant's standing now uses the same rule as the rent roll.
create or replace view public.tenant_directory
with (security_invoker = on) as
select
  t.id,
  t.organization_id,
  t.full_name,
  coalesce(t.email, '')                              as email,
  coalesce(t.phone, '')                              as phone,
  t.is_priority,
  coalesce(round(t.on_time_payment_rate * 100), 100)::int as on_time_rate,
  case
    when t.status = 'notice' then 'notice'
    when exists (select 1 from public.rent_roll(current_date) rr
                  where rr.tenant_id = t.id
                    and ((rr.due_on < current_date and rr.amount_paid + rr.on_its_way < rr.amount_due)
                         or jsonb_array_length(rr.arrears) > 0)) then 'overdue'
    else 'active'
  end                                                as standing,
  cl.id                                              as lease_id,
  cl.kind                                            as lease_kind,
  cl.term_start,
  cl.term_end,
  cl.rent,
  coalesce(cl.deposit_held, 0)                       as deposit,
  u.id                                               as unit_id,
  u.label                                            as unit_label,
  p.id                                               as property_id,
  p.name                                             as property_name,
  coalesce(p.year_built, 0) >= 2019                  as rent_control_exempt
from public.tenants t
join public.current_leases cl on cl.tenant_id = t.id
join public.units u on u.id = cl.unit_id
join public.properties p on p.id = cl.property_id
where t.deleted_at is null and t.status in ('current', 'notice');

grant execute on function public.lease_month_owing, public.lease_arrears, public.rent_roll, public.record_rent_payment,
  public.note_rent_reminder, public.tenant_ledger to authenticated;
