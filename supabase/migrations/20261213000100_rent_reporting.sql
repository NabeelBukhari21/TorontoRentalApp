-- ============================================================================
--  Purrperty — Round 2, step 14: rent reporting (positive only, tenant's choice)
-- ============================================================================
--  On-time rent can help a tenant build credit. Purrperty's rule is simple:
--    • Only the tenant can turn it on, in their portal, after reading what
--      is shared. The landlord can't turn it on for them.
--    • Only months paid in full by the due date are ever sent. Purrperty
--      never sends late or missed rent: that's checked here, in the
--      function that queues reports, and again in the Edge Function.
--    • The tenant can stop at any time. Anything not yet sent is withdrawn.
--      (Months already sent stay with the provider and bureaus.)
--  The landlord connects the provider (default FrontLobby, which reports to
--  Equifax, TransUnion and Landlord Credit Bureau) through the
--  `rent-reporting` Edge Function; that's a `partner_connections` row of
--  kind `rent_reporting`. FrontLobby also asks the tenant to verify their
--  identity and confirm on its own page once.
-- ============================================================================

create type rent_report_status as enum ('queued', 'sent', 'failed', 'withdrawn');

-- The wording the tenant agrees to. A new wording means a new version and
-- asking again; `start_rent_reporting` refuses an old one.
create or replace function public.rent_reporting_consent_version()
returns text language sql immutable as $$ select '2026-12-v1' $$;
grant execute on function public.rent_reporting_consent_version to authenticated, service_role;

create table public.rent_reporting_enrollments (
  id                  uuid primary key default gen_random_uuid(),
  organization_id     uuid not null references public.organizations (id) on delete cascade,
  lease_id            uuid not null references public.leases (id) on delete cascade,
  tenant_id           uuid not null references public.tenants (id) on delete cascade,
  provider            text not null check (provider ~ '^[a-z0-9_]{2,40}$'),
  consent_version     text not null,
  consented_at        timestamptz not null default now(),
  stopped_at          timestamptz,
  -- The provider's id for this tenant's record, once it has one. Not a secret.
  provider_reference  text check (provider_reference is null or length(provider_reference) <= 120),
  created_at          timestamptz not null default now()
);

create unique index rent_reporting_one_active on public.rent_reporting_enrollments (lease_id, tenant_id) where stopped_at is null;
alter table public.rent_reporting_enrollments enable row level security;
alter table public.rent_reporting_enrollments force row level security;
-- Staff see who opted in (so they know reports go out); tenants see their
-- own. Nobody writes directly: the functions below do.
create policy rent_reporting_enrollments_select on public.rent_reporting_enrollments
  for select to authenticated
  using ((organization_id = public.current_org_id() and public.is_staff()) or tenant_id = public.current_tenant_id());

-- One row per tenant per month: the month's rent, paid in full on time.
create table public.rent_report_items (
  id                  uuid primary key default gen_random_uuid(),
  organization_id     uuid not null references public.organizations (id) on delete cascade,
  enrollment_id       uuid not null references public.rent_reporting_enrollments (id) on delete cascade,
  lease_id            uuid not null references public.leases (id) on delete cascade,
  tenant_id           uuid not null references public.tenants (id) on delete cascade,
  rent_month          date not null check (extract(day from rent_month) = 1),
  amount              numeric(12,2) not null check (amount > 0),
  due_on              date not null,
  paid_on             date not null,
  status              rent_report_status not null default 'queued',
  attempts            smallint not null default 0,
  sent_at             timestamptz,
  provider_reference  text check (provider_reference is null or length(provider_reference) <= 120),
  last_error          text check (last_error is null or length(last_error) <= 300),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  unique (enrollment_id, rent_month),
  -- Positive only, by construction: a late month can't be stored at all.
  check (paid_on <= due_on)
);

create index rent_report_items_queue on public.rent_report_items (status) where status in ('queued', 'failed');
create trigger rent_report_items_touch_updated_at before update on public.rent_report_items
  for each row execute function public.touch_updated_at();
alter table public.rent_report_items enable row level security;
alter table public.rent_report_items force row level security;
create policy rent_report_items_select on public.rent_report_items
  for select to authenticated
  using ((organization_id = public.current_org_id() and public.is_staff()) or tenant_id = public.current_tenant_id());

-- ── Tenant ──────────────────────────────────────────────────────────────────

create or replace function public._tenant_current_lease(p_tenant uuid)
returns public.leases
language sql
stable
security definer
set search_path = public
as $$
  select * from public.leases
   where p_tenant = any(tenant_ids || primary_tenant_id) and status in ('active', 'expiring') and deleted_at is null
   order by term_start desc limit 1;
$$;
revoke all on function public._tenant_current_lease from public, anon, authenticated;

create or replace function public._rent_reporting_provider(p_org uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select provider from public.partner_connections
   where organization_id = p_org and kind = 'rent_reporting' and status = 'connected';
$$;
revoke all on function public._rent_reporting_provider from public, anon, authenticated;

-- What the tenant's portal shows: whether their landlord offers it, whether
-- it's on, and what's been sent. Nothing about anyone else.
create or replace function public.tenant_rent_reporting()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  l public.leases;
  e public.rent_reporting_enrollments;
begin
  if v_tenant is null then return null; end if;
  l := public._tenant_current_lease(v_tenant);
  if l.id is null then return null; end if;
  select * into e from public.rent_reporting_enrollments
   where lease_id = l.id and tenant_id = v_tenant and stopped_at is null;
  return jsonb_build_object(
    'provider', public._rent_reporting_provider(l.organization_id),
    'consent_version', public.rent_reporting_consent_version(),
    'enrollment', case when e.id is null then null else jsonb_build_object(
      'id', e.id, 'consented_at', e.consented_at, 'provider', e.provider) end,
    'months_sent', (select count(*) from public.rent_report_items i
                     where i.tenant_id = v_tenant and i.status = 'sent'),
    'last_month_sent', (select max(rent_month) from public.rent_report_items i
                         where i.tenant_id = v_tenant and i.status = 'sent'));
end;
$$;
revoke all on function public.tenant_rent_reporting from public, anon;
grant execute on function public.tenant_rent_reporting to authenticated;

-- The tenant opts in, agreeing to the current wording. Only the tenant.
create or replace function public.start_rent_reporting(p_consent_version text)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  l public.leases;
  v_provider text;
  v_id uuid;
begin
  if v_tenant is null then
    raise exception 'Only the tenant can turn on rent reporting' using errcode = '42501';
  end if;
  if p_consent_version is distinct from public.rent_reporting_consent_version() then
    raise exception 'Please read the latest wording and try again' using errcode = 'P0001';
  end if;
  l := public._tenant_current_lease(v_tenant);
  if l.id is null then
    raise exception 'There''s no current lease to report' using errcode = 'P0001';
  end if;
  v_provider := public._rent_reporting_provider(l.organization_id);
  if v_provider is null then
    raise exception 'Your landlord doesn''t offer rent reporting yet' using errcode = 'P0001';
  end if;
  select id into v_id from public.rent_reporting_enrollments
   where lease_id = l.id and tenant_id = v_tenant and stopped_at is null;
  if v_id is not null then return v_id; end if;
  insert into public.rent_reporting_enrollments (organization_id, lease_id, tenant_id, provider, consent_version)
  values (l.organization_id, l.id, v_tenant, v_provider, p_consent_version)
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.start_rent_reporting from public, anon;
grant execute on function public.start_rent_reporting to authenticated;

-- The tenant stops, any time. Nothing more is sent.
create or replace function public.stop_rent_reporting()
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.current_tenant_id();
begin
  if v_tenant is null then
    raise exception 'Only the tenant can stop rent reporting' using errcode = '42501';
  end if;
  update public.rent_report_items set status = 'withdrawn'
   where tenant_id = v_tenant and status in ('queued', 'failed');
  update public.rent_reporting_enrollments set stopped_at = now()
   where tenant_id = v_tenant and stopped_at is null;
  if not found then
    raise exception 'Rent reporting is already off' using errcode = 'P0001';
  end if;
end;
$$;
revoke all on function public.stop_rent_reporting from public, anon;
grant execute on function public.stop_rent_reporting to authenticated;

-- ── Server ──────────────────────────────────────────────────────────────────

-- Queues each finished month that was paid in full by its due date, from
-- the month the tenant opted in. Late, partial or unpaid months are simply
-- never queued. Dates are Toronto dates.
create or replace function public.queue_rent_reports(p_today date default (now() at time zone 'America/Toronto')::date)
returns integer
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  with months as (
    select e.id as enrollment_id, e.organization_id, e.lease_id, e.tenant_id, l.rent,
           date_trunc('month', p.due_on)::date as rent_month,
           max(p.due_on) as due_on,
           sum(p.amount) filter (where (p.paid_at at time zone 'America/Toronto')::date <= p.due_on) as paid_on_time,
           max((p.paid_at at time zone 'America/Toronto')::date) as paid_on
      from public.rent_reporting_enrollments e
      join public.leases l on l.id = e.lease_id
      join public.payments p on p.lease_id = e.lease_id and p.kind = 'rent' and p.status = 'paid' and p.paid_at is not null
     where e.stopped_at is null
       and public._rent_reporting_provider(e.organization_id) = e.provider
       and p.due_on >= date_trunc('month', e.consented_at)::date
       and p.due_on <= p_today
     group by e.id, e.organization_id, e.lease_id, e.tenant_id, l.rent, date_trunc('month', p.due_on)
  )
  insert into public.rent_report_items (organization_id, enrollment_id, lease_id, tenant_id, rent_month, amount, due_on, paid_on)
  select organization_id, enrollment_id, lease_id, tenant_id, rent_month, rent, due_on, paid_on
    from months
   where rent > 0 and paid_on_time >= rent and paid_on <= due_on
  on conflict (enrollment_id, rent_month) do nothing;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke all on function public.queue_rent_reports from public, anon, authenticated;
grant execute on function public.queue_rent_reports to service_role;

-- What the Edge Function sends: queued (or failed, up to 5 tries) months of
-- tenants who are still opted in, with only what a report needs.
create or replace function public.rent_reports_to_send(p_limit integer default 200)
returns table (
  id uuid, provider text, landlord_account text, provider_reference text,
  tenant_name text, tenant_email text, unit_label text, address_line1 text, address_city text,
  address_province text, address_postal_code text, rent_month date, amount numeric, due_on date, paid_on date
)
language sql
stable
security definer
set search_path = public
as $$
  select i.id, e.provider, c.external_account_id, e.provider_reference,
         t.full_name, t.email, u.label, p.address_line1, p.address_city, p.address_province, p.address_postal_code,
         i.rent_month, i.amount, i.due_on, i.paid_on
    from public.rent_report_items i
    join public.rent_reporting_enrollments e on e.id = i.enrollment_id and e.stopped_at is null
    join public.partner_connections c on c.organization_id = i.organization_id and c.kind = 'rent_reporting'
                                      and c.status = 'connected' and c.provider = e.provider
    join public.tenants t on t.id = i.tenant_id
    join public.leases l on l.id = i.lease_id
    join public.units u on u.id = l.unit_id
    join public.properties p on p.id = l.property_id
   where i.status = 'queued' or (i.status = 'failed' and i.attempts < 5)
   order by i.rent_month
   limit least(greatest(p_limit, 1), 500);
$$;
revoke all on function public.rent_reports_to_send from public, anon, authenticated;
grant execute on function public.rent_reports_to_send to service_role;

create or replace function public.mark_rent_report(
  p_id uuid, p_sent boolean, p_reference text default null, p_error text default null
)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  update public.rent_report_items
     set status = case when p_sent then 'sent'::rent_report_status else 'failed'::rent_report_status end,
         attempts = attempts + 1,
         sent_at = case when p_sent then now() else sent_at end,
         provider_reference = coalesce(left(p_reference, 120), provider_reference),
         last_error = case when p_sent then null else left(p_error, 300) end
   where id = p_id and status in ('queued', 'failed');
end;
$$;
revoke all on function public.mark_rent_report from public, anon, authenticated;
grant execute on function public.mark_rent_report to service_role;
