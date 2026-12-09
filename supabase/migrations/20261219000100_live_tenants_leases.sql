--  Purrperty — Live data, part 1: tenants and leases.
--
--  The app's tenant list, lease actions and vacant-unit picker read and
--  write here instead of the phone's demo data. Reads are views that run
--  under the caller's RLS (property scopes included). Each write is one
--  function, one transaction: a tenant and their lease arrive together, a
--  renewal replaces the lease it follows, a move ends one lease and starts
--  the next, and the one-live-lease-per-unit index stops a double booking.

-- ── Reads ───────────────────────────────────────────────────────────────────

-- The lease a tenant lives under now: live, newest first.
create or replace view public.current_leases
with (security_invoker = on) as
select distinct on (t.id)
  t.id as tenant_id, l.*
from public.tenants t
join public.leases l
  on (l.primary_tenant_id = t.id or t.id = any (l.tenant_ids))
 and l.deleted_at is null and l.status in ('active', 'expiring')
where t.deleted_at is null
order by t.id, l.term_start desc;

-- One row per current tenant, in the shape the Tenants screen shows.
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
    when exists (select 1 from public.payments pm
                  where pm.tenant_id = t.id and pm.kind = 'rent'
                    and pm.status in ('scheduled', 'processing') and pm.due_on < current_date) then 'overdue'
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

-- Units with no live lease, for adding or moving a tenant.
create or replace view public.vacant_units
with (security_invoker = on) as
select u.id, u.property_id, p.name as property_name, u.label as unit_label,
       u.bedrooms, u.market_rent
from public.units u
join public.properties p on p.id = u.property_id and p.deleted_at is null
where u.deleted_at is null and u.status <> 'offline'
  and not exists (select 1 from public.leases l
                   where l.unit_id = u.id and l.deleted_at is null and l.status in ('active', 'expiring'));

-- ── Writes ──────────────────────────────────────────────────────────────────

create or replace function public._require_portfolio_manager()
returns void
language plpgsql
stable
set search_path = public
as $$
begin
  if not public.can_manage_portfolio() then
    raise exception 'Only owners and managers can change tenants and leases' using errcode = '42501';
  end if;
end;
$$;

-- Adds a tenant and their first lease. The last month's rent deposit is one
-- month's rent, the most Ontario allows (RTA s.106).
create or replace function public.create_tenant_with_lease(
  p_full_name text, p_email text, p_phone text,
  p_unit_id uuid, p_rent numeric, p_start date, p_end date
)
returns uuid
language plpgsql
volatile
security invoker
set search_path = public
as $$
declare
  u public.units;
  v_tenant uuid;
begin
  perform public._require_portfolio_manager();
  if p_rent is null or p_rent <= 0 then raise exception 'Enter the monthly rent' using errcode = '22023'; end if;
  if p_end <= p_start then raise exception 'The end date has to be after the start date' using errcode = '22023'; end if;

  select * into u from public.units where id = p_unit_id and deleted_at is null for update;
  if not found then raise exception 'Unit not found' using errcode = 'P0002'; end if;
  if exists (select 1 from public.leases where unit_id = u.id and deleted_at is null and status in ('active', 'expiring')) then
    raise exception 'That unit isn''t vacant any more. Choose another unit.' using errcode = '23505';
  end if;

  insert into public.tenants (organization_id, full_name, email, phone, status)
  values (u.organization_id, trim(p_full_name), nullif(lower(trim(p_email)), ''), nullif(trim(p_phone), ''), 'current')
  returning id into v_tenant;

  insert into public.leases (organization_id, unit_id, property_id, primary_tenant_id, tenant_ids, kind, status,
                             rent, term_start, term_end, deposit_held)
  values (u.organization_id, u.id, u.property_id, v_tenant, array[v_tenant], 'fixed_term', 'active',
          p_rent, p_start, p_end, p_rent);

  update public.units set status = 'occupied' where id = u.id;
  return v_tenant;
end;
$$;

-- A renewal follows the current lease on the same unit. Month-to-month has
-- no end; the row keeps term_end = term_start, and the app reads the kind.
create or replace function public.renew_lease(
  p_tenant_id uuid, p_kind lease_kind, p_start date, p_end date, p_rent numeric
)
returns uuid
language plpgsql
volatile
security invoker
set search_path = public
as $$
declare
  cur public.leases;
  v_lease uuid;
begin
  perform public._require_portfolio_manager();
  select l.* into cur from public.leases l
   where (l.primary_tenant_id = p_tenant_id or p_tenant_id = any (l.tenant_ids))
     and l.deleted_at is null and l.status in ('active', 'expiring')
   order by l.term_start desc limit 1
   for update;
  if not found then raise exception 'Lease not found' using errcode = 'P0002'; end if;
  if p_rent is null or p_rent <= 0 then raise exception 'Enter the monthly rent' using errcode = '22023'; end if;
  if p_start <= cur.term_start then raise exception 'The renewal has to start after the current lease did' using errcode = '22023'; end if;
  if p_kind = 'fixed_term' and p_end <= p_start then raise exception 'The end date has to be after the start date' using errcode = '22023'; end if;

  update public.leases set status = 'renewed' where id = cur.id;
  insert into public.leases (organization_id, unit_id, property_id, primary_tenant_id, tenant_ids, kind, status,
                             rent, term_start, term_end, deposit_held, rent_due_day)
  values (cur.organization_id, cur.unit_id, cur.property_id, cur.primary_tenant_id, cur.tenant_ids, p_kind, 'active',
          p_rent, p_start, case when p_kind = 'fixed_term' then p_end else p_start end, cur.deposit_held, cur.rent_due_day)
  returning id into v_lease;
  update public.leases set renewed_into_lease_id = v_lease where id = cur.id;
  return v_lease;
end;
$$;

-- Ends the current lease and starts one on another unit. The deposit
-- carried over can't exceed the new rent (the rest is refunded).
create or replace function public.move_tenant(
  p_tenant_id uuid, p_target_unit_id uuid, p_move_date date, p_rent numeric, p_carry_deposit boolean default true
)
returns uuid
language plpgsql
volatile
security invoker
set search_path = public
as $$
declare
  cur public.leases;
  target public.units;
  v_lease uuid;
begin
  perform public._require_portfolio_manager();
  select l.* into cur from public.leases l
   where (l.primary_tenant_id = p_tenant_id or p_tenant_id = any (l.tenant_ids))
     and l.deleted_at is null and l.status in ('active', 'expiring')
   order by l.term_start desc limit 1
   for update;
  if not found then raise exception 'Lease not found' using errcode = 'P0002'; end if;
  if p_rent is null or p_rent <= 0 then raise exception 'Enter the monthly rent for the new unit' using errcode = '22023'; end if;
  if p_move_date <= cur.term_start then raise exception 'The move has to come after the current lease started' using errcode = '22023'; end if;

  select * into target from public.units
   where id = p_target_unit_id and deleted_at is null and organization_id = cur.organization_id for update;
  if not found or target.id = cur.unit_id or exists (
    select 1 from public.leases where unit_id = target.id and deleted_at is null and status in ('active', 'expiring')) then
    raise exception 'Choose a vacant unit to move to' using errcode = '22023';
  end if;

  -- The new lease first, so the old one's ending reads as a move.
  insert into public.leases (organization_id, unit_id, property_id, primary_tenant_id, tenant_ids, kind, status,
                             rent, term_start, term_end, deposit_held, rent_due_day, move_in_at)
  values (cur.organization_id, target.id, target.property_id, cur.primary_tenant_id, cur.tenant_ids, 'fixed_term', 'active',
          p_rent, p_move_date, (p_move_date + interval '1 year' - interval '1 day')::date,
          case when p_carry_deposit then least(coalesce(cur.deposit_held, 0), p_rent) else p_rent end,
          cur.rent_due_day, p_move_date::timestamptz)
  returning id into v_lease;
  update public.leases set status = 'terminated', term_end = greatest(cur.term_start, p_move_date - 1),
         move_out_at = p_move_date::timestamptz
   where id = cur.id;
  update public.units set status = 'vacant' where id = cur.unit_id;
  update public.units set status = 'occupied' where id = target.id;
  return v_lease;
end;
$$;

-- A tenant's file: rent received, repairs reported, leases. Plain facts;
-- the app picks icons and words.
create or replace function public.tenant_timeline(p_tenant_id uuid)
returns table (kind text, title text, detail text, happened_at timestamptz)
language sql
stable
security invoker
set search_path = public
as $$
  (select 'payment', to_char(pm.due_on, 'FMMonth YYYY') || ' rent received',
          to_char(pm.amount, 'FM$999,999,990.00') || ' · ' || replace(pm.method::text, '_', ' '),
          coalesce(pm.paid_at, pm.due_on::timestamptz)
     from public.payments pm
    where pm.tenant_id = p_tenant_id and pm.status = 'paid' and pm.kind = 'rent'
    order by pm.due_on desc limit 4)
  union all
  (select 'request', r.title, replace(r.status::text, '_', ' '), r.created_at
     from public.maintenance_requests r
    where r.tenant_id = p_tenant_id and r.deleted_at is null
    order by r.created_at desc limit 3)
  union all
  (select case when l.renewed_into_lease_id is not null then 'renewed' when l.status = 'terminated' then 'moved' else 'lease' end,
          case when l.renewed_into_lease_id is not null then 'Lease renewed'
               when l.status = 'terminated' then 'Moved out of a unit'
               else 'Lease started' end,
          to_char(l.term_start, 'Mon YYYY') || ' · ' || to_char(l.rent, 'FM$999,999,990') || '/mo',
          l.created_at
     from public.leases l
    where (l.primary_tenant_id = p_tenant_id or p_tenant_id = any (l.tenant_ids)) and l.deleted_at is null
    order by l.created_at desc limit 4)
  order by 4 desc;
$$;

grant select on public.current_leases, public.tenant_directory, public.vacant_units to authenticated;
grant execute on function public.create_tenant_with_lease, public.renew_lease, public.move_tenant, public.tenant_timeline
  to authenticated;

-- ── Fix: lease alerts ───────────────────────────────────────────────────────
--  notify_lease_change passed a text priority to emit_to_staff, whose
--  parameter is notification_priority, so every lease status change failed
--  on a real database. And a move ends a lease that shouldn't read as
--  "terminated, start renewal": the tenant already has their next one.

create or replace function public.notify_lease_change()
returns trigger language plpgsql security definer set search_path = public as $$
declare tenant_name text;
begin
  if TG_OP = 'UPDATE' and old.status is not distinct from new.status then
    return new;
  end if;
  if new.status not in ('expiring', 'expired', 'terminated') then
    return new;
  end if;
  if new.status = 'terminated' and exists (
    select 1 from public.leases n
     where n.id <> new.id and n.primary_tenant_id = new.primary_tenant_id
       and n.deleted_at is null and n.status in ('active', 'expiring')) then
    return new;   -- a move: the tenant lives on under their next lease
  end if;

  select full_name into tenant_name from public.tenants where id = new.primary_tenant_id;

  perform public.emit_to_staff(
    new.organization_id, 'lease',
    (case when new.status = 'expiring' then 'high' else 'normal' end)::notification_priority,
    case new.status
      when 'expiring'   then 'Lease expiring soon'
      when 'expired'    then 'Lease expired'
      else 'Lease terminated' end,
    concat_ws(' · ', tenant_name, to_char(new.term_end, 'Mon DD, YYYY')),
    'lease', new.id, null, 'lease:' || new.id::text,
    '[{"id":"renew","title":"Start renewal"}]'::jsonb
  );

  return new;
end; $$;
