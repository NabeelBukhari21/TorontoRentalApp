-- ============================================================================
--  Purrperty — Round 2, step 16: maintenance, better
-- ============================================================================
--  • Video in requests: one short video per request, in the private
--    `maintenance-media` bucket at <organization>/<request>/<file>. Staff,
--    the tenant whose home it is, and the assigned vendor can see it.
--  • Vendor invites: staff make a one-time code for a vendor in their
--    directory; the vendor signs in and enters it, which links their
--    account (vendors.portal_user_id). Only a hash of the code is stored.
--  • Quotes: the assigned vendor quotes; an owner or manager approves (the
--    request's estimated cost) or declines with a note.
--  • Invoice: the vendor's final cost is the request's actual cost; when
--    the job is completed, the existing repair trigger makes it an expense.
-- ============================================================================

alter table public.maintenance_requests
  add column video_path text check (video_path is null or length(video_path) <= 300);

-- ── Request media ───────────────────────────────────────────────────────────

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('maintenance-media', 'maintenance-media', false, 52428800,
        array['video/mp4', 'video/quicktime', 'image/jpeg', 'image/png', 'image/heic'])
on conflict (id) do nothing;

-- Who may see a request's files: staff of its organization, its tenant (by
-- report or by the unit's current lease), or its assigned vendor.
create or replace function public.can_see_request(p_request uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.maintenance_requests r
     where r.id = p_request and r.deleted_at is null
       and ((r.organization_id = public.current_org_id() and public.is_staff())
            or r.assigned_vendor_id = public.current_vendor_id()
            or (public.current_tenant_id() is not null and (
                  r.tenant_id = public.current_tenant_id()
                  or exists (select 1 from public.leases l
                              where l.unit_id = r.unit_id and l.status in ('active', 'expiring') and l.deleted_at is null
                                and public.current_tenant_id() = any(l.tenant_ids || l.primary_tenant_id))))));
$$;
revoke all on function public.can_see_request from public, anon;
grant execute on function public.can_see_request to authenticated;

-- <org>/<request>/<file>: the first folder must be the request's organization.
create or replace function public.request_media_path_ok(p_name text)
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  parts text[] := string_to_array(p_name, '/');
  v_request uuid;
begin
  if array_length(parts, 1) <> 3 or p_name like '%..%' then return null; end if;
  begin v_request := parts[2]::uuid; exception when others then return null; end;
  if not exists (select 1 from public.maintenance_requests where id = v_request and organization_id::text = parts[1]) then
    return null;
  end if;
  return v_request;
end;
$$;
revoke all on function public.request_media_path_ok from public, anon;
grant execute on function public.request_media_path_ok to authenticated;

create policy maintenance_media_read on storage.objects
  for select to authenticated
  using (bucket_id = 'maintenance-media' and public.can_see_request(public.request_media_path_ok(name)));
-- Staff, the tenant and the assigned vendor may add files to a request.
create policy maintenance_media_write on storage.objects
  for insert to authenticated
  with check (bucket_id = 'maintenance-media' and public.can_see_request(public.request_media_path_ok(name)));

-- ── Vendor invites ──────────────────────────────────────────────────────────

create table public.vendor_invites (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  vendor_id        uuid not null references public.vendors (id) on delete cascade,
  code_hash        text not null unique check (code_hash ~ '^[0-9a-f]{64}$'),
  created_by       uuid references public.users (id) on delete set null,
  expires_at       timestamptz not null default now() + interval '14 days',
  claimed_at       timestamptz,
  claimed_by       uuid references public.users (id) on delete set null,
  created_at       timestamptz not null default now()
);
alter table public.vendor_invites enable row level security;
alter table public.vendor_invites force row level security;
create policy vendor_invites_select on public.vendor_invites
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());

-- A new code for a vendor in the caller's directory. Earlier unclaimed codes
-- for that vendor stop working. The code is returned once, never stored.
create or replace function public.invite_vendor(p_vendor_id uuid)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_code text;
  v_alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  i int;
begin
  if not public.can_manage_portfolio() then
    raise exception 'Only owners and managers can invite vendors' using errcode = '42501';
  end if;
  if not exists (select 1 from public.vendors where id = p_vendor_id and organization_id = public.current_org_id() and deleted_at is null) then
    raise exception 'That vendor isn''t in your directory' using errcode = '42501';
  end if;
  if exists (select 1 from public.vendors where id = p_vendor_id and portal_user_id is not null) then
    raise exception 'This vendor already has the portal' using errcode = 'P0001';
  end if;
  v_code := '';
  for i in 1..8 loop
    v_code := v_code || substr(v_alphabet, 1 + (get_byte(decode(replace(gen_random_uuid()::text, '-', ''), 'hex'), 0) % length(v_alphabet)), 1);
  end loop;
  update public.vendor_invites set expires_at = least(expires_at, now())
   where vendor_id = p_vendor_id and claimed_at is null;
  insert into public.vendor_invites (organization_id, vendor_id, code_hash, created_by)
  values (public.current_org_id(), p_vendor_id, encode(sha256(convert_to(v_code, 'UTF8')), 'hex'), auth.uid());
  return v_code;
end;
$$;
revoke all on function public.invite_vendor from public, anon;
grant execute on function public.invite_vendor to authenticated;

-- The vendor enters the code after signing in. Links their account once.
create or replace function public.claim_vendor_invite(p_code text)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  inv public.vendor_invites;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if public.current_org_id() is not null or public.current_tenant_id() is not null or public.current_vendor_id() is not null then
    raise exception 'This account already belongs somewhere else' using errcode = '42501';
  end if;
  select * into inv from public.vendor_invites
   where code_hash = encode(sha256(convert_to(upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g')), 'UTF8')), 'hex')
     and claimed_at is null and expires_at > now()
   for update;
  if not found then
    raise exception 'That code didn''t work. Ask for a new one.' using errcode = 'P0001';
  end if;
  update public.vendors set portal_user_id = auth.uid()
   where id = inv.vendor_id and portal_user_id is null and deleted_at is null;
  if not found then
    raise exception 'That code didn''t work. Ask for a new one.' using errcode = 'P0001';
  end if;
  update public.vendor_invites set claimed_at = now(), claimed_by = auth.uid() where id = inv.id;
  perform public.emit_to_staff(inv.organization_id, 'maintenance', 'low', 'Vendor joined',
    (select company_name from public.vendors where id = inv.vendor_id) || ' can now get jobs in the vendor portal.');
  return inv.vendor_id;
end;
$$;
revoke all on function public.claim_vendor_invite from public, anon;
grant execute on function public.claim_vendor_invite to authenticated;

-- ── Quotes ──────────────────────────────────────────────────────────────────

create type repair_quote_status as enum ('pending', 'approved', 'declined', 'withdrawn');

create table public.repair_quotes (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  request_id       uuid not null references public.maintenance_requests (id) on delete cascade,
  vendor_id        uuid not null references public.vendors (id) on delete cascade,
  amount           numeric(12,2) not null check (amount > 0 and amount < 1000000),
  details          text check (details is null or length(details) <= 2000),
  status           repair_quote_status not null default 'pending',
  decision_note    text check (decision_note is null or length(decision_note) <= 300),
  decided_by       uuid references public.users (id) on delete set null,
  decided_at       timestamptz,
  created_at       timestamptz not null default now()
);
create unique index repair_quotes_one_pending on public.repair_quotes (request_id, vendor_id) where status = 'pending';
alter table public.repair_quotes enable row level security;
alter table public.repair_quotes force row level security;
create policy repair_quotes_select on public.repair_quotes
  for select to authenticated
  using ((organization_id = public.current_org_id() and public.is_staff()) or vendor_id = public.current_vendor_id());

-- The assigned vendor quotes. A new quote replaces their pending one.
create or replace function public.submit_repair_quote(p_request uuid, p_amount numeric, p_details text)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  r public.maintenance_requests;
  v_vendor uuid := public.current_vendor_id();
  v_id uuid;
begin
  select * into r from public.maintenance_requests where id = p_request and deleted_at is null;
  if v_vendor is null or not found or r.assigned_vendor_id is distinct from v_vendor then
    raise exception 'Only the vendor on this job can quote it' using errcode = '42501';
  end if;
  if r.status in ('completed', 'cancelled') then
    raise exception 'This job is closed' using errcode = 'P0001';
  end if;
  update public.repair_quotes set status = 'withdrawn' where request_id = p_request and vendor_id = v_vendor and status = 'pending';
  insert into public.repair_quotes (organization_id, request_id, vendor_id, amount, details)
  values (r.organization_id, p_request, v_vendor, round(p_amount, 2), nullif(trim(p_details), ''))
  returning id into v_id;
  perform public.emit_to_staff(r.organization_id, 'maintenance', 'normal', 'Quote to approve',
    (select company_name from public.vendors where id = v_vendor) || ' quoted ' || to_char(p_amount, 'FM$999,999,990.00') || ' for ' || r.title || '.',
    'maintenance_request', r.id, 'rentos://maintenance/' || r.id::text);
  return v_id;
end;
$$;
revoke all on function public.submit_repair_quote from public, anon;
grant execute on function public.submit_repair_quote to authenticated;

-- An owner or manager decides. Approving sets the job's estimated cost.
create or replace function public.decide_repair_quote(p_id uuid, p_approve boolean, p_note text default null)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  q public.repair_quotes;
  v_user uuid;
begin
  if not public.can_manage_portfolio() then
    raise exception 'Only owners and managers can approve quotes' using errcode = '42501';
  end if;
  select * into q from public.repair_quotes where id = p_id and organization_id = public.current_org_id() for update;
  if not found then
    raise exception 'That quote isn''t in your organization' using errcode = '42501';
  end if;
  if q.status <> 'pending' then
    raise exception 'That quote was already decided' using errcode = 'P0001';
  end if;
  update public.repair_quotes
     set status = case when p_approve then 'approved'::repair_quote_status else 'declined'::repair_quote_status end,
         decision_note = nullif(left(trim(coalesce(p_note, '')), 300), ''), decided_by = auth.uid(), decided_at = now()
   where id = p_id;
  if p_approve then
    update public.maintenance_requests set estimated_cost = q.amount where id = q.request_id;
  end if;
  select portal_user_id into v_user from public.vendors where id = q.vendor_id;
  if v_user is not null then
    perform public.emit_notification(q.organization_id, v_user, 'maintenance', 'normal',
      case when p_approve then 'Quote approved' else 'Quote declined' end,
      coalesce(nullif(trim(p_note), ''), case when p_approve then 'Go ahead with the work.' else 'The property manager declined this quote.' end),
      'maintenance_request', q.request_id);
  end if;
end;
$$;
revoke all on function public.decide_repair_quote from public, anon;
grant execute on function public.decide_repair_quote to authenticated;

-- The vendor's final cost. It becomes an expense when the job is completed
-- (sync_repair_expense). Staff are told if it's over the approved quote.
create or replace function public.submit_repair_invoice(p_request uuid, p_amount numeric)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  r public.maintenance_requests;
  v_vendor uuid := public.current_vendor_id();
  v_quote numeric;
begin
  select * into r from public.maintenance_requests where id = p_request and deleted_at is null;
  if v_vendor is null or not found or r.assigned_vendor_id is distinct from v_vendor then
    raise exception 'Only the vendor on this job can invoice it' using errcode = '42501';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount >= 1000000 then
    raise exception 'Enter the final cost' using errcode = 'P0001';
  end if;
  update public.maintenance_requests set actual_cost = round(p_amount, 2) where id = p_request;
  select amount into v_quote from public.repair_quotes
   where request_id = p_request and vendor_id = v_vendor and status = 'approved' order by decided_at desc limit 1;
  if v_quote is not null and p_amount > v_quote * 1.10 then
    perform public.emit_to_staff(r.organization_id, 'maintenance', 'high', 'Invoice over the quote',
      r.title || ': ' || to_char(p_amount, 'FM$999,999,990.00') || ' against an approved ' || to_char(v_quote, 'FM$999,999,990.00') || '.',
      'maintenance_request', r.id, 'rentos://maintenance/' || r.id::text);
  end if;
end;
$$;
revoke all on function public.submit_repair_invoice from public, anon;
grant execute on function public.submit_repair_invoice to authenticated;
