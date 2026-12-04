-- ============================================================================
--  Purrperty — Round 2, step 15: tenant insurance
-- ============================================================================
--  • A lease can require tenant liability insurance (Ontario's standard
--    lease, section 11), optionally with a minimum liability amount.
--  • The tenant uploads proof (or buys a policy through the partner link in
--    the app, then uploads it). The landlord accepts it or asks again, with
--    a reason.
--  • Expiry is tracked: the tenant (and staff) get a reminder 30 and 7 days
--    before, and on the day it lapses. `insurance-reminders` sends them.
--  Files live in the private `tenant-insurance` bucket under
--  <organization>/<tenant>/<file>; tenants reach only their own folder.
-- ============================================================================

alter table public.leases
  add column insurance_required boolean not null default false,
  add column insurance_min_liability numeric(12,2) check (insurance_min_liability is null or insurance_min_liability >= 0);

create type insurance_proof_status as enum ('submitted', 'accepted', 'rejected');

create table public.tenant_insurance_policies (
  id                uuid primary key default gen_random_uuid(),
  organization_id   uuid not null references public.organizations (id) on delete cascade,
  lease_id          uuid not null references public.leases (id) on delete cascade,
  tenant_id         uuid not null references public.tenants (id) on delete cascade,
  insurer           text not null check (length(trim(insurer)) between 1 and 120),
  policy_number     text check (policy_number is null or length(policy_number) <= 60),
  liability_amount  numeric(12,2) check (liability_amount is null or liability_amount >= 0),
  starts_on         date,
  expires_on        date not null,
  file_path         text not null check (length(file_path) <= 300),
  status            insurance_proof_status not null default 'submitted',
  review_note       text check (review_note is null or length(review_note) <= 300),
  reviewed_by       uuid references public.users (id) on delete set null,
  reviewed_at       timestamptz,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  check (starts_on is null or expires_on > starts_on)
);

create index tenant_insurance_lease_idx on public.tenant_insurance_policies (lease_id, expires_on desc);
create trigger tenant_insurance_touch_updated_at before update on public.tenant_insurance_policies
  for each row execute function public.touch_updated_at();
alter table public.tenant_insurance_policies enable row level security;
alter table public.tenant_insurance_policies force row level security;
-- Staff see their organization's; a tenant sees their own. Writes go
-- through the functions below.
create policy tenant_insurance_select on public.tenant_insurance_policies
  for select to authenticated
  using ((organization_id = public.current_org_id() and public.is_staff()) or tenant_id = public.current_tenant_id());

-- ── Files ───────────────────────────────────────────────────────────────────

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('tenant-insurance', 'tenant-insurance', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png', 'image/heic'])
on conflict (id) do nothing;

-- The tenant's own folder: <their organization>/<their tenant id>/…
create or replace function public.tenant_insurance_folder()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select t.organization_id::text || '/' || t.id::text
    from public.tenants t where t.id = public.current_tenant_id();
$$;
revoke all on function public.tenant_insurance_folder from public, anon;
grant execute on function public.tenant_insurance_folder to authenticated;

create policy tenant_insurance_files_tenant_write on storage.objects
  for insert to authenticated
  with check (bucket_id = 'tenant-insurance' and public.tenant_insurance_folder() is not null
              and name like public.tenant_insurance_folder() || '/%');
create policy tenant_insurance_files_tenant_read on storage.objects
  for select to authenticated
  using (bucket_id = 'tenant-insurance' and public.tenant_insurance_folder() is not null
         and name like public.tenant_insurance_folder() || '/%');
create policy tenant_insurance_files_staff_read on storage.objects
  for select to authenticated
  using (bucket_id = 'tenant-insurance' and public.storage_path_in_org(name) and public.is_staff());

-- ── Tenant ──────────────────────────────────────────────────────────────────

-- What the tenant's portal shows: is it required, and their latest proof.
create or replace function public.tenant_insurance_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  l public.leases;
  p public.tenant_insurance_policies;
begin
  if v_tenant is null then return null; end if;
  l := public._tenant_current_lease(v_tenant);
  if l.id is null then return null; end if;
  select * into p from public.tenant_insurance_policies
   where lease_id = l.id and tenant_id = v_tenant
   order by created_at desc limit 1;
  return jsonb_build_object(
    'lease_id', l.id,
    'required', l.insurance_required,
    'min_liability', l.insurance_min_liability,
    'policy', case when p.id is null then null else to_jsonb(p) - 'organization_id' - 'reviewed_by' end);
end;
$$;
revoke all on function public.tenant_insurance_status from public, anon;
grant execute on function public.tenant_insurance_status to authenticated;

-- The tenant hands in proof for their current lease. The file must already
-- be in their own folder.
create or replace function public.submit_tenant_insurance(
  p_insurer text, p_policy_number text, p_liability numeric, p_starts_on date, p_expires_on date, p_file_path text
)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  l public.leases;
  v_id uuid;
  v_name text;
begin
  if v_tenant is null then
    raise exception 'Only the tenant can hand in their insurance' using errcode = '42501';
  end if;
  l := public._tenant_current_lease(v_tenant);
  if l.id is null then
    raise exception 'There''s no current lease' using errcode = 'P0001';
  end if;
  if p_file_path is null or p_file_path not like public.tenant_insurance_folder() || '/%' or p_file_path like '%..%' then
    raise exception 'Upload the proof first' using errcode = '42501';
  end if;
  if p_expires_on is null or p_expires_on <= (now() at time zone 'America/Toronto')::date then
    raise exception 'That policy has already expired' using errcode = 'P0001';
  end if;
  insert into public.tenant_insurance_policies
    (organization_id, lease_id, tenant_id, insurer, policy_number, liability_amount, starts_on, expires_on, file_path)
  values (l.organization_id, l.id, v_tenant, trim(p_insurer), nullif(trim(p_policy_number), ''), p_liability,
          p_starts_on, p_expires_on, p_file_path)
  returning id into v_id;
  select full_name into v_name from public.tenants where id = v_tenant;
  perform public.emit_to_staff(l.organization_id, 'lease', 'normal', 'Tenant insurance to check',
    v_name || ' sent proof of insurance.', 'lease', l.id, 'rentos://properties/insurance');
  return v_id;
end;
$$;
revoke all on function public.submit_tenant_insurance from public, anon;
grant execute on function public.submit_tenant_insurance to authenticated;

-- ── Staff ───────────────────────────────────────────────────────────────────

-- Accept the proof, or ask again with a reason the tenant will see.
create or replace function public.review_tenant_insurance(p_id uuid, p_accept boolean, p_note text default null)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  p public.tenant_insurance_policies;
  v_user uuid;
begin
  if not public.can_manage_portfolio() then
    raise exception 'Only owners and managers can review insurance' using errcode = '42501';
  end if;
  select * into p from public.tenant_insurance_policies where id = p_id and organization_id = public.current_org_id();
  if not found then
    raise exception 'That proof isn''t in your organization' using errcode = '42501';
  end if;
  if not p_accept and length(trim(coalesce(p_note, ''))) = 0 then
    raise exception 'Say what''s missing so the tenant can fix it' using errcode = 'P0001';
  end if;
  update public.tenant_insurance_policies
     set status = case when p_accept then 'accepted'::insurance_proof_status else 'rejected'::insurance_proof_status end,
         review_note = nullif(left(trim(coalesce(p_note, '')), 300), ''),
         reviewed_by = auth.uid(), reviewed_at = now()
   where id = p_id;
  select portal_user_id into v_user from public.tenants where id = p.tenant_id;
  if v_user is not null then
    perform public.emit_notification(p.organization_id, v_user, 'lease', 'normal',
      case when p_accept then 'Insurance accepted' else 'Insurance: please send it again' end,
      case when p_accept then 'Your landlord accepted your proof of insurance.' else left(trim(p_note), 300) end,
      'lease', p.lease_id);
  end if;
end;
$$;
revoke all on function public.review_tenant_insurance from public, anon;
grant execute on function public.review_tenant_insurance to authenticated;

-- One row per current lease: what's required and where it stands.
--   missing   required, nothing usable on file
--   submitted waiting for the landlord
--   rejected  the landlord asked again
--   expiring  accepted, lapses within 30 days
--   expired   the latest proof has lapsed
--   ok        accepted and current
--   optional  not required and nothing on file
create or replace view public.insurance_compliance
with (security_invoker = true)
as
select l.id as lease_id, l.organization_id, l.property_id, l.unit_id, l.primary_tenant_id as tenant_id,
       t.full_name as tenant_name, u.label as unit_label, pr.name as property_name,
       l.insurance_required, l.insurance_min_liability,
       p.id as policy_id, p.insurer, p.liability_amount, p.expires_on, p.status as proof_status, p.review_note,
       case
         when p.id is null then case when l.insurance_required then 'missing' else 'optional' end
         when p.expires_on < (now() at time zone 'America/Toronto')::date then 'expired'
         when p.status = 'submitted' then 'submitted'
         when p.status = 'rejected' then 'rejected'
         when p.expires_on <= (now() at time zone 'America/Toronto')::date + 30 then 'expiring'
         else 'ok'
       end as state
  from public.leases l
  join public.tenants t on t.id = l.primary_tenant_id
  join public.units u on u.id = l.unit_id
  join public.properties pr on pr.id = l.property_id
  left join lateral (
    select * from public.tenant_insurance_policies x
     where x.lease_id = l.id order by x.created_at desc limit 1
  ) p on true
 where l.status in ('active', 'expiring') and l.deleted_at is null;

grant select on public.insurance_compliance to authenticated;

-- ── Server: expiry reminders ────────────────────────────────────────────────

create table public.insurance_reminder_log (
  policy_id  uuid not null references public.tenant_insurance_policies (id) on delete cascade,
  kind       text not null check (kind in ('expires_in_30', 'expires_in_7', 'expired')),
  sent_at    timestamptz not null default now(),
  primary key (policy_id, kind)
);
alter table public.insurance_reminder_log enable row level security;
alter table public.insurance_reminder_log force row level security;

-- Reminders due today for each lease's latest proof (a newer one replaces
-- it, so no one is reminded about a policy they've already renewed).
create or replace function public.due_insurance_reminders(p_today date default (now() at time zone 'America/Toronto')::date)
returns table (
  policy_id uuid, kind text, organization_id uuid, lease_id uuid, tenant_id uuid, tenant_name text,
  tenant_email text, portal_user_id uuid, expires_on date, insurer text
)
language sql
stable
security definer
set search_path = public
as $$
  with latest as (
    select distinct on (p.lease_id) p.*
      from public.tenant_insurance_policies p
      join public.leases l on l.id = p.lease_id and l.status in ('active', 'expiring') and l.deleted_at is null
     where p.status <> 'rejected'
     order by p.lease_id, p.created_at desc
  ), due as (
    select x.*, case
             when x.expires_on = p_today + 30 then 'expires_in_30'
             when x.expires_on = p_today + 7 then 'expires_in_7'
             when x.expires_on <= p_today and x.expires_on > p_today - 7 then 'expired'
           end as kind
      from latest x
  )
  select d.id, d.kind, d.organization_id, d.lease_id, d.tenant_id, t.full_name, t.email, t.portal_user_id,
         d.expires_on, d.insurer
    from due d
    join public.tenants t on t.id = d.tenant_id
   where d.kind is not null
     and not exists (select 1 from public.insurance_reminder_log r where r.policy_id = d.id and r.kind = d.kind);
$$;
revoke all on function public.due_insurance_reminders from public, anon, authenticated;
grant execute on function public.due_insurance_reminders to service_role;
