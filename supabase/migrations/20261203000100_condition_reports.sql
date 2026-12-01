-- ============================================================================
--  Purrperty — Round 2 · Step 3 · Condition reports
-- ============================================================================
--  Move-in and move-out reports: room by room, each item's condition, notes
--  and photos, signed by the landlord and the tenant. The app already models
--  `Domain.Inspection`; this is its table, plus sign-off.
--
--  What's protected:
--  • A tenant sees reports for leases they're on (any lease status: a
--    move-out report is signed as the lease ends), never the property's
--    other units or routine inspections.
--  • Tenants never edit findings. They sign, and may add comments, through
--    sign_inspection_as_tenant().
--  • Once the tenant has signed, the findings are frozen and their SHA-256
--    is kept. Staff can't quietly change what was signed; a disagreement
--    is a new report.
--  • Photos and signatures live in a private bucket, under
--    <org>/<inspection>/…, readable by staff of the org and by tenants of
--    that inspection's lease.
-- ============================================================================

-- ── Lease helper ────────────────────────────────────────────────────────────

create or replace function public.current_tenant_lease_ids()
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select l.id
  from public.leases l
  where l.deleted_at is null
    and public.current_tenant_id() is not null
    and (l.primary_tenant_id = public.current_tenant_id()
         or public.current_tenant_id() = any (l.tenant_ids));
$$;

comment on function public.current_tenant_lease_ids is
  'Every lease the caller is on, current or past (roommates included).';

grant execute on function public.current_tenant_lease_ids to authenticated;

-- ── Table ───────────────────────────────────────────────────────────────────
--  Columns match Domain.Inspection's CodingKeys. Findings are JSON: they have
--  no life outside their report, and a report is read and signed whole.

create table public.inspections (
  id                   uuid primary key default gen_random_uuid(),
  organization_id      uuid not null references public.organizations (id) on delete cascade,
  property_id          uuid not null references public.properties (id) on delete cascade,
  unit_id              uuid references public.units (id) on delete cascade,
  lease_id             uuid references public.leases (id) on delete set null,
  kind                 inspection_kind   not null default 'routine',
  status               inspection_status not null default 'scheduled',
  inspector_user_id    uuid references public.users (id) on delete set null,
  scheduled_for        timestamptz not null default now(),
  completed_at         timestamptz,
  findings             jsonb not null default '[]'::jsonb check (jsonb_typeof(findings) = 'array'),
  photos               jsonb not null default '[]'::jsonb check (jsonb_typeof(photos) = 'array'),
  summary              text check (summary is null or length(summary) <= 4000),
  report_document_id   uuid references public.documents (id) on delete set null,
  -- The move-in report a move-out report is compared with.
  compared_to_id       uuid references public.inspections (id) on delete set null,
  -- Sign-off.
  staff_signed_at      timestamptz,
  staff_signer_name    text check (staff_signer_name is null or length(trim(staff_signer_name)) between 1 and 120),
  staff_signature_path text,
  tenant_signed_at     timestamptz,
  tenant_signer_name   text check (tenant_signer_name is null or length(trim(tenant_signer_name)) between 1 and 120),
  tenant_signature_path text,
  tenant_comments      text check (tenant_comments is null or length(tenant_comments) <= 2000),
  -- SHA-256 of the findings the tenant signed.
  signed_findings_hash text,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  deleted_at           timestamptz
);

create index inspections_unit_idx  on public.inspections (unit_id, created_at desc) where deleted_at is null;
create index inspections_lease_idx on public.inspections (lease_id) where deleted_at is null;

create trigger inspections_force_org_id before insert on public.inspections
  for each row execute function public.force_org_id_or_trusted();
create trigger inspections_touch_updated_at before update on public.inspections
  for each row execute function public.touch_updated_at();

alter table public.inspections enable row level security;
alter table public.inspections force row level security;

-- ── Integrity ───────────────────────────────────────────────────────────────

create or replace function public.inspection_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- The unit and lease must belong to the property.
  if new.unit_id is not null and not exists (
    select 1 from public.units u where u.id = new.unit_id and u.property_id = new.property_id
  ) then
    raise exception 'That unit isn''t in this property' using errcode = '23514';
  end if;
  if new.lease_id is not null and not exists (
    select 1 from public.leases l where l.id = new.lease_id and l.property_id = new.property_id
      and (new.unit_id is null or l.unit_id = new.unit_id)
  ) then
    raise exception 'That lease isn''t for this unit' using errcode = '23514';
  end if;

  if tg_op = 'UPDATE' and old.tenant_signed_at is not null then
    -- Signed by the tenant: what they signed can't change.
    if new.findings is distinct from old.findings
       or new.photos is distinct from old.photos
       or new.kind is distinct from old.kind
       or new.unit_id is distinct from old.unit_id
       or new.lease_id is distinct from old.lease_id
       or new.tenant_signed_at is distinct from old.tenant_signed_at
       or new.tenant_signer_name is distinct from old.tenant_signer_name
       or new.tenant_signature_path is distinct from old.tenant_signature_path
       or new.tenant_comments is distinct from old.tenant_comments
       or new.signed_findings_hash is distinct from old.signed_findings_hash then
      raise exception 'This report is signed and can''t be changed. Start a new one instead.' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

create trigger inspections_guard before insert or update on public.inspections
  for each row execute function public.inspection_guard();

-- ── Policies ────────────────────────────────────────────────────────────────

create policy inspections_select on public.inspections
  for select to authenticated
  using (
    (organization_id = public.current_org_id() and public.is_staff())
    or (
      deleted_at is null
      and kind in ('move_in', 'move_out')
      and status in ('in_progress', 'completed')
      and lease_id in (select public.current_tenant_lease_ids())
    )
  );

create policy inspections_write on public.inspections
  for all to authenticated
  using (organization_id = public.current_org_id() and public.is_staff() and public.can_manage_portfolio())
  with check (organization_id = public.current_org_id() and public.is_staff() and public.can_manage_portfolio());

-- ── Tenant sign-off ─────────────────────────────────────────────────────────

create or replace function public.sign_inspection_as_tenant(
  p_inspection_id uuid,
  p_name text,
  p_comments text default null,
  p_signature_path text default null
)
returns timestamptz
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v public.inspections;
  v_now timestamptz := now();
begin
  select * into v from public.inspections
   where id = p_inspection_id and deleted_at is null;
  if not found
     or v.kind not in ('move_in', 'move_out')
     or v.lease_id is null
     or v.lease_id not in (select public.current_tenant_lease_ids()) then
    raise exception 'There''s no report here for you to sign' using errcode = '42501';
  end if;
  if v.status <> 'in_progress' and v.status <> 'completed' then
    raise exception 'This report isn''t ready to sign yet' using errcode = 'P0001';
  end if;
  if v.tenant_signed_at is not null then
    raise exception 'You''ve already signed this report' using errcode = 'P0001';
  end if;
  if p_name is null or length(trim(p_name)) not between 1 and 120 then
    raise exception 'Type your full name to sign' using errcode = 'P0001';
  end if;
  if p_comments is not null and length(p_comments) > 2000 then
    raise exception 'Keep comments under 2,000 characters' using errcode = 'P0001';
  end if;
  -- A signature image must sit in this report's own folder.
  if p_signature_path is not null
     and p_signature_path not like v.organization_id::text || '/' || v.id::text || '/%' then
    raise exception 'That signature isn''t for this report' using errcode = '42501';
  end if;

  update public.inspections
     set tenant_signed_at = v_now,
         tenant_signer_name = trim(p_name),
         tenant_comments = nullif(trim(coalesce(p_comments, '')), ''),
         tenant_signature_path = p_signature_path,
         signed_findings_hash = encode(sha256(convert_to(v.findings::text, 'UTF8')), 'hex'),
         status = case when v.staff_signed_at is not null then 'completed'::inspection_status else v.status end,
         completed_at = case when v.staff_signed_at is not null then v_now else v.completed_at end
   where id = v.id;
  return v_now;
end;
$$;

grant execute on function public.sign_inspection_as_tenant to authenticated;

-- ── Storage ─────────────────────────────────────────────────────────────────
--  inspections/<org_id>/<inspection_id>/<file>

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('inspections', 'inspections', false, 15728640,
        array['image/jpeg', 'image/png', 'image/heic', 'application/pdf'])
on conflict (id) do nothing;

-- The inspection a stored file belongs to, from its path.
create or replace function public.storage_inspection_id(object_name text)
returns uuid
language sql
immutable
as $$
  select case
    when (storage.foldername(object_name))[2] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then ((storage.foldername(object_name))[2])::uuid
  end;
$$;

create policy inspections_files_staff_read on storage.objects
  for select to authenticated
  using (bucket_id = 'inspections' and public.storage_path_in_org(name) and public.is_staff());

create policy inspections_files_staff_write on storage.objects
  for insert to authenticated
  with check (bucket_id = 'inspections' and public.storage_path_in_org(name) and public.is_staff());

-- Tenants read their own reports' files, and may upload a signature into a
-- report on their lease.
create policy inspections_files_tenant_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'inspections'
    and public.storage_inspection_id(name) in (
      select i.id from public.inspections i
      where i.deleted_at is null and i.lease_id in (select public.current_tenant_lease_ids())
    )
  );

create policy inspections_files_tenant_signature on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'inspections'
    and name like '%/tenant-signature-%.png'
    and public.storage_inspection_id(name) in (
      select i.id from public.inspections i
      where i.deleted_at is null and i.tenant_signed_at is null
        and i.lease_id in (select public.current_tenant_lease_ids())
        and (storage.foldername(name))[1] = i.organization_id::text
    )
  );

-- ── Realtime ────────────────────────────────────────────────────────────────

alter publication supabase_realtime add table public.inspections;
