-- ============================================================================
--  Purrperty — Round 2 · Step 4 · E-signatures
-- ============================================================================
--  A general signing engine: an envelope holds one PDF and its signers, in
--  order. Signers sign in the app (tenants, staff) or on the public signing
--  page (anyone with a link). When the last one signs, the seal-envelope
--  Edge Function appends signature pages and an audit certificate, and
--  stores the sealed PDF with its SHA-256. Ontario's Electronic Commerce
--  Act, 2000 lets a lease and its notices be signed this way.
--
--  What makes it trustworthy:
--  • The document's SHA-256 is fixed when the envelope is sent. Sealing
--    recomputes it from storage and refuses if the file changed.
--  • Every view, signature, decline, reminder and void is an event in an
--    append-only table. Nobody, staff included, can edit or delete events.
--  • Signers can only sign in order, once, and only while the envelope is
--    out for signature. Signatures can't be changed after.
--  • Public pages run their SQL as the server (service role), so the IP and
--    device they record come from the Edge Function, not from the caller.
-- ============================================================================

create type envelope_status as enum ('draft', 'sent', 'signed', 'completed', 'declined', 'voided', 'unknown');
create type signer_role     as enum ('landlord', 'tenant', 'guarantor', 'witness', 'other', 'unknown');
create type signer_status   as enum ('pending', 'viewed', 'signed', 'declined', 'unknown');
create type signature_event_kind as enum (
  'created', 'sent', 'viewed', 'signed', 'declined', 'reminded', 'voided', 'sealed', 'seal_failed', 'unknown'
);

-- ── Request metadata ────────────────────────────────────────────────────────
--  The caller's IP and device, from the headers PostgREST forwards. Used for
--  in-app signing; public pages pass the Edge Function's view instead.

create or replace function public.request_ip()
returns text
language sql
stable
as $$
  select nullif(trim(split_part(coalesce(
    nullif(current_setting('request.headers', true), '')::json ->> 'x-forwarded-for', ''), ',', 1)), '');
$$;

create or replace function public.request_user_agent()
returns text
language sql
stable
as $$
  select left(nullif(current_setting('request.headers', true), '')::json ->> 'user-agent', 300);
$$;

-- ── Tables ──────────────────────────────────────────────────────────────────

create table public.signature_envelopes (
  id                   uuid primary key default gen_random_uuid(),
  organization_id      uuid not null references public.organizations (id) on delete cascade,
  title                text not null check (length(trim(title)) between 1 and 160),
  message              text check (message is null or length(message) <= 2000),
  status               envelope_status not null default 'draft',
  -- signatures/<org>/<envelope>/original.pdf
  document_path        text,
  document_sha256      text check (document_sha256 is null or document_sha256 ~ '^[0-9a-f]{64}$'),
  sealed_path          text,
  sealed_sha256        text check (sealed_sha256 is null or sealed_sha256 ~ '^[0-9a-f]{64}$'),
  -- What it's about, e.g. a lease (step 5). Free-form kind, nullable.
  subject_kind         text check (subject_kind is null or subject_kind ~ '^[a-z_]{2,40}$'),
  subject_id           uuid,
  reminder_every_days  smallint not null default 3 check (reminder_every_days between 0 and 30),
  created_by           uuid references public.users (id) on delete set null,
  sent_at              timestamptz,
  completed_at         timestamptz,
  voided_at            timestamptz,
  void_reason          text check (void_reason is null or length(void_reason) <= 500),
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);

create index signature_envelopes_org_idx on public.signature_envelopes (organization_id, status, created_at desc);
create index signature_envelopes_subject_idx on public.signature_envelopes (subject_kind, subject_id);

create table public.signature_signers (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  envelope_id      uuid not null references public.signature_envelopes (id) on delete cascade,
  position         smallint not null default 1 check (position between 1 and 20),
  name             text not null check (length(trim(name)) between 1 and 120),
  email            text check (email is null or email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  role             signer_role not null default 'other',
  -- Who may sign in the app: a tenant's portal login, or a staff member.
  tenant_id        uuid references public.tenants (id) on delete set null,
  user_id          uuid references public.users (id) on delete set null,
  status           signer_status not null default 'pending',
  viewed_at        timestamptz,
  signed_at        timestamptz,
  typed_name       text check (typed_name is null or length(trim(typed_name)) between 1 and 120),
  -- The drawn signature, a PNG, kept with the record it belongs to.
  signature_png    bytea check (signature_png is null or octet_length(signature_png) between 100 and 300000),
  consent_at       timestamptz,
  signed_ip        text,
  signed_user_agent text,
  decline_reason   text check (decline_reason is null or length(decline_reason) <= 1000),
  last_reminded_at timestamptz,
  reminder_count   smallint not null default 0,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create index signature_signers_envelope_idx on public.signature_signers (envelope_id, position);
create index signature_signers_tenant_idx on public.signature_signers (tenant_id) where tenant_id is not null;
create index signature_signers_user_idx on public.signature_signers (user_id) where user_id is not null;

create table public.signature_events (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  envelope_id      uuid not null references public.signature_envelopes (id) on delete cascade,
  signer_id        uuid references public.signature_signers (id) on delete set null,
  kind             signature_event_kind not null,
  at               timestamptz not null default now(),
  actor_name       text,
  ip               text,
  user_agent       text,
  document_sha256  text,
  detail           text check (detail is null or length(detail) <= 1000)
);

create index signature_events_envelope_idx on public.signature_events (envelope_id, at);

-- ── Stamping, timestamps, RLS ───────────────────────────────────────────────

do $$
declare t text;
begin
  foreach t in array array['signature_envelopes', 'signature_signers', 'signature_events']
  loop
    execute format(
      'create trigger %I before insert on public.%I
         for each row execute function public.force_org_id_or_trusted()',
      t || '_force_org_id', t
    );
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
  end loop;
  foreach t in array array['signature_envelopes', 'signature_signers']
  loop
    execute format(
      'create trigger %I before update on public.%I
         for each row execute function public.touch_updated_at()',
      t || '_touch_updated_at', t
    );
  end loop;
end;
$$;

-- Envelopes the caller is a signer on (portal tenants, staff signers).
create or replace function public.my_signer_envelope_ids()
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select s.envelope_id from public.signature_signers s
  where (s.tenant_id is not null and s.tenant_id = public.current_tenant_id())
     or (s.user_id is not null and s.user_id = auth.uid());
$$;

grant execute on function public.my_signer_envelope_ids to authenticated;

create policy signature_envelopes_select on public.signature_envelopes
  for select to authenticated
  using (
    (organization_id = public.current_org_id() and public.is_staff())
    or (status <> 'draft' and id in (select public.my_signer_envelope_ids()))
  );

-- Staff edit only drafts; everything after that goes through the functions.
create policy signature_envelopes_insert on public.signature_envelopes
  for insert to authenticated
  with check (organization_id = public.current_org_id() and public.is_staff() and status = 'draft');

create policy signature_envelopes_update on public.signature_envelopes
  for update to authenticated
  using (organization_id = public.current_org_id() and public.is_staff() and status = 'draft')
  with check (organization_id = public.current_org_id() and public.is_staff() and status = 'draft');

create policy signature_envelopes_delete on public.signature_envelopes
  for delete to authenticated
  using (organization_id = public.current_org_id() and public.is_staff() and status = 'draft');

create policy signature_signers_select on public.signature_signers
  for select to authenticated
  using (
    (organization_id = public.current_org_id() and public.is_staff())
    or envelope_id in (
      select e.id from public.signature_envelopes e
      where e.status <> 'draft' and e.id in (select public.my_signer_envelope_ids()))
  );

create or replace function public.envelope_is_draft(p_envelope_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.signature_envelopes where id = p_envelope_id and status = 'draft');
$$;

create policy signature_signers_write on public.signature_signers
  for all to authenticated
  using (organization_id = public.current_org_id() and public.is_staff() and public.envelope_is_draft(envelope_id))
  with check (organization_id = public.current_org_id() and public.is_staff() and public.envelope_is_draft(envelope_id));

-- Events: read by whoever can read the envelope. No write policy at all.
create policy signature_events_select on public.signature_events
  for select to authenticated
  using (
    (organization_id = public.current_org_id() and public.is_staff())
    or envelope_id in (
      select e.id from public.signature_envelopes e
      where e.status <> 'draft' and e.id in (select public.my_signer_envelope_ids()))
  );

-- A signer added to a draft must belong to the envelope's organization, and
-- a tenant must be one of the organization's tenants.
create or replace function public.signature_signer_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.signature_envelopes e
                 where e.id = new.envelope_id and e.organization_id = new.organization_id) then
    raise exception 'That envelope isn''t yours' using errcode = '42501';
  end if;
  if new.tenant_id is not null and not exists (
    select 1 from public.tenants t where t.id = new.tenant_id and t.organization_id = new.organization_id) then
    raise exception 'That tenant isn''t yours' using errcode = '42501';
  end if;
  if new.user_id is not null and not exists (
    select 1 from public.users u where u.id = new.user_id and u.organization_id = new.organization_id) then
    raise exception 'That person isn''t on your team' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger signature_signers_guard before insert or update on public.signature_signers
  for each row execute function public.signature_signer_guard();

-- ── Internal: write an event ────────────────────────────────────────────────

create or replace function public._signature_event(
  p_envelope_id uuid, p_signer_id uuid, p_kind signature_event_kind,
  p_actor text, p_ip text, p_ua text, p_detail text default null
)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  insert into public.signature_events
    (organization_id, envelope_id, signer_id, kind, actor_name, ip, user_agent, document_sha256, detail)
  select e.organization_id, e.id, p_signer_id, p_kind, left(p_actor, 120), left(p_ip, 64), left(p_ua, 300),
         e.document_sha256, left(p_detail, 1000)
  from public.signature_envelopes e where e.id = p_envelope_id;
end;
$$;

revoke all on function public._signature_event from public, anon, authenticated;

create or replace function public._signature_envelope_created()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._signature_event(new.id, null, 'created', null, public.request_ip(), public.request_user_agent());
  return new;
end;
$$;

create trigger signature_envelopes_created after insert on public.signature_envelopes
  for each row execute function public._signature_envelope_created();

-- ── Staff: send, void ───────────────────────────────────────────────────────

create or replace function public.send_envelope(p_envelope_id uuid, p_document_sha256 text)
returns timestamptz
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v public.signature_envelopes;
begin
  select * into v from public.signature_envelopes
   where id = p_envelope_id and organization_id = public.current_org_id();
  if not found or not public.is_staff() then
    raise exception 'That envelope isn''t yours' using errcode = '42501';
  end if;
  if v.status <> 'draft' then
    raise exception 'It''s already been sent' using errcode = 'P0001';
  end if;
  if v.document_path is null or v.document_path not like v.organization_id::text || '/' || v.id::text || '/%' then
    raise exception 'Add the document first' using errcode = 'P0001';
  end if;
  if not exists (select 1 from storage.objects o where o.bucket_id = 'signatures' and o.name = v.document_path) then
    raise exception 'The document hasn''t finished uploading' using errcode = 'P0001';
  end if;
  if p_document_sha256 is null or p_document_sha256 !~ '^[0-9a-f]{64}$' then
    raise exception 'Missing document fingerprint' using errcode = '22023';
  end if;
  if not exists (select 1 from public.signature_signers s where s.envelope_id = v.id) then
    raise exception 'Add at least one signer' using errcode = 'P0001';
  end if;

  update public.signature_envelopes
     set status = 'sent', sent_at = now(), document_sha256 = p_document_sha256
   where id = v.id;
  perform public._signature_event(v.id, null, 'sent', null, public.request_ip(), public.request_user_agent());
  return now();
end;
$$;

grant execute on function public.send_envelope to authenticated;

create or replace function public.void_envelope(p_envelope_id uuid, p_reason text)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v public.signature_envelopes;
begin
  select * into v from public.signature_envelopes
   where id = p_envelope_id and organization_id = public.current_org_id();
  if not found or not public.is_staff() then
    raise exception 'That envelope isn''t yours' using errcode = '42501';
  end if;
  if v.status not in ('sent', 'signed') then
    raise exception 'Only an envelope out for signature can be voided' using errcode = 'P0001';
  end if;
  update public.signature_envelopes
     set status = 'voided', voided_at = now(), void_reason = nullif(trim(coalesce(p_reason, '')), '')
   where id = v.id;
  perform public._signature_event(v.id, null, 'voided', null, public.request_ip(), public.request_user_agent(), p_reason);
end;
$$;

grant execute on function public.void_envelope to authenticated;

-- ── Signing (shared by the app and the public page) ─────────────────────────

-- Whose turn it is: the lowest position not yet signed.
create or replace function public.signer_turn_ok(p_signer_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select not exists (
    select 1 from public.signature_signers other
    join public.signature_signers me on me.id = p_signer_id
    where other.envelope_id = me.envelope_id
      and other.position < me.position
      and other.status <> 'signed'
  );
$$;

create or replace function public._record_signature(
  p_signer_id uuid, p_typed_name text, p_png bytea, p_consent boolean, p_ip text, p_ua text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  s public.signature_signers;
  e public.signature_envelopes;
  v_all boolean;
begin
  select * into s from public.signature_signers where id = p_signer_id for update;
  if not found then
    raise exception 'There''s nothing here for you to sign' using errcode = '42501';
  end if;
  select * into e from public.signature_envelopes where id = s.envelope_id for update;
  if e.status <> 'sent' then
    raise exception 'This document isn''t out for signature' using errcode = 'P0001';
  end if;
  if s.status in ('signed', 'declined') then
    raise exception 'You''ve already answered this one' using errcode = 'P0001';
  end if;
  if not public.signer_turn_ok(s.id) then
    raise exception 'It''s not your turn yet: someone before you still has to sign' using errcode = 'P0001';
  end if;
  if p_consent is not true then
    raise exception 'Agree to sign electronically first' using errcode = 'P0001';
  end if;
  if p_typed_name is null or length(trim(p_typed_name)) not between 1 and 120 then
    raise exception 'Type your full name to sign' using errcode = 'P0001';
  end if;
  if p_png is null or octet_length(p_png) not between 100 and 300000
     or substring(p_png from 1 for 8) <> '\x89504e470d0a1a0a'::bytea then
    raise exception 'Draw your signature to sign' using errcode = 'P0001';
  end if;

  update public.signature_signers
     set status = 'signed', signed_at = now(), typed_name = trim(p_typed_name), signature_png = p_png,
         consent_at = now(), signed_ip = left(p_ip, 64), signed_user_agent = left(p_ua, 300),
         viewed_at = coalesce(viewed_at, now())
   where id = s.id;
  perform public._signature_event(e.id, s.id, 'signed', trim(p_typed_name), p_ip, p_ua);

  select bool_and(status = 'signed') into v_all from public.signature_signers where envelope_id = e.id;
  if v_all then
    update public.signature_envelopes set status = 'signed' where id = e.id;
  end if;
  return jsonb_build_object('envelope_id', e.id, 'all_signed', coalesce(v_all, false));
end;
$$;

revoke all on function public._record_signature from public, anon, authenticated;

create or replace function public._record_decline(p_signer_id uuid, p_reason text, p_ip text, p_ua text)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  s public.signature_signers;
begin
  select * into s from public.signature_signers where id = p_signer_id for update;
  if not found or not exists (select 1 from public.signature_envelopes where id = s.envelope_id and status = 'sent') then
    raise exception 'There''s nothing here to decline' using errcode = 'P0001';
  end if;
  if s.status in ('signed', 'declined') then
    raise exception 'You''ve already answered this one' using errcode = 'P0001';
  end if;
  update public.signature_signers
     set status = 'declined', decline_reason = nullif(trim(coalesce(p_reason, '')), '')
   where id = s.id;
  update public.signature_envelopes set status = 'declined' where id = s.envelope_id;
  perform public._signature_event(s.envelope_id, s.id, 'declined', s.name, p_ip, p_ua, p_reason);
end;
$$;

revoke all on function public._record_decline from public, anon, authenticated;

create or replace function public._record_view(p_signer_id uuid, p_ip text, p_ua text)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  s public.signature_signers;
begin
  select * into s from public.signature_signers where id = p_signer_id;
  if found and s.status = 'pending' then
    update public.signature_signers set status = 'viewed', viewed_at = now() where id = s.id;
    perform public._signature_event(s.envelope_id, s.id, 'viewed', s.name, p_ip, p_ua);
  end if;
end;
$$;

revoke all on function public._record_view from public, anon, authenticated;

-- In the app: a signer who is the signed-in tenant or staff member.
create or replace function public.my_signer(p_signer_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.signature_signers s
    where s.id = p_signer_id
      and ((s.tenant_id is not null and s.tenant_id = public.current_tenant_id())
           or (s.user_id is not null and s.user_id = auth.uid())));
$$;

create or replace function public.sign_envelope(
  p_signer_id uuid, p_typed_name text, p_signature_png_base64 text, p_consent boolean
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if not public.my_signer(p_signer_id) then
    raise exception 'There''s nothing here for you to sign' using errcode = '42501';
  end if;
  return public._record_signature(
    p_signer_id, p_typed_name, decode(coalesce(p_signature_png_base64, ''), 'base64'), p_consent,
    public.request_ip(), public.request_user_agent());
end;
$$;

grant execute on function public.sign_envelope to authenticated;

create or replace function public.decline_envelope(p_signer_id uuid, p_reason text)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if not public.my_signer(p_signer_id) then
    raise exception 'There''s nothing here for you to decline' using errcode = '42501';
  end if;
  perform public._record_decline(p_signer_id, p_reason, public.request_ip(), public.request_user_agent());
end;
$$;

grant execute on function public.decline_envelope to authenticated;

create or replace function public.view_envelope(p_signer_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if public.my_signer(p_signer_id) then
    perform public._record_view(p_signer_id, public.request_ip(), public.request_user_agent());
  end if;
end;
$$;

grant execute on function public.view_envelope to authenticated;

-- ── Public links: per-kind subject checks ───────────────────────────────────
--  Replaces step 1's placeholder with a dispatcher: each kind adds its own
--  public_link_subject_<kind>(subject, org) function, and later steps never
--  have to rewrite this one.

create or replace function public.public_link_subject_in_org(
  p_kind public_link_kind, p_subject_id uuid, p_org uuid
)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  fn regprocedure := to_regprocedure(format('public.public_link_subject_%s(uuid,uuid)', p_kind));
  ok boolean;
begin
  if fn is null then
    return false;
  end if;
  execute format('select %s($1, $2)', fn::regproc) into ok using p_subject_id, p_org;
  return coalesce(ok, false);
end;
$$;

-- A signing link opens one signer's place in an envelope that's out.
create or replace function public.public_link_subject_signing(p_subject_id uuid, p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.signature_signers s
    join public.signature_envelopes e on e.id = s.envelope_id
    where s.id = p_subject_id and s.organization_id = p_org and e.status = 'sent');
$$;

revoke all on function public.public_link_subject_signing from public, anon, authenticated;

-- The live link for a token, without counting an open.
create or replace function public._public_link(p_token text, p_kind public_link_kind)
returns public.public_links
language sql
stable
security definer
set search_path = public
as $$
  select l.* from public.public_links l
  where p_token ~ '^[0-9a-f]{64}$'
    and l.token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex')
    and l.kind = p_kind
    and l.revoked_at is null
    and (l.expires_at is null or l.expires_at > now());
$$;

revoke all on function public._public_link from public, anon, authenticated;

-- ── Public signing page (server only) ───────────────────────────────────────
--  Called by the public-pages Edge Function with the service role. It passes
--  the visitor's IP and device in p_data._ip / _ua, overwriting anything the
--  visitor sent.

create or replace function public.public_page_signing(p_token text, p_data jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  l public.public_links := public._public_link(p_token, 'signing');
  s public.signature_signers;
  e public.signature_envelopes;
begin
  if l.id is null then return null; end if;
  select * into s from public.signature_signers where id = l.subject_id;
  select * into e from public.signature_envelopes where id = s.envelope_id;
  if s.id is null or e.status in ('draft', 'voided') then return null; end if;

  perform public._record_view(s.id, p_data ->> '_ip', p_data ->> '_ua');

  return jsonb_build_object(
    'title', e.title,
    'message', e.message,
    'organization', (select o.name from public.organizations o where o.id = e.organization_id),
    'status', e.status,
    'document_path', e.document_path,
    'document_sha256', e.document_sha256,
    'sealed_path', e.sealed_path,
    'signer', jsonb_build_object('name', s.name, 'role', s.role, 'status',
              (select status from public.signature_signers where id = s.id)),
    'your_turn', e.status = 'sent' and s.status not in ('signed', 'declined') and public.signer_turn_ok(s.id),
    'signers', (select jsonb_agg(jsonb_build_object('name', x.name, 'role', x.role, 'status', x.status,
                                                    'signed_at', x.signed_at) order by x.position)
                from public.signature_signers x where x.envelope_id = e.id)
  );
end;
$$;

create or replace function public.public_action_signing_sign(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  l public.public_links := public._public_link(p_token, 'signing');
begin
  if l.id is null then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  return public._record_signature(
    l.subject_id, p_data ->> 'typed_name',
    decode(coalesce(p_data ->> 'signature_png', ''), 'base64'),
    (p_data ->> 'consent')::boolean, p_data ->> '_ip', p_data ->> '_ua');
end;
$$;

create or replace function public.public_action_signing_decline(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  l public.public_links := public._public_link(p_token, 'signing');
begin
  if l.id is null then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  perform public._record_decline(l.subject_id, p_data ->> 'reason', p_data ->> '_ip', p_data ->> '_ua');
  return jsonb_build_object('declined', true);
end;
$$;

revoke all on function public.public_page_signing from public, anon, authenticated;
revoke all on function public.public_action_signing_sign from public, anon, authenticated;
revoke all on function public.public_action_signing_decline from public, anon, authenticated;
grant execute on function public.public_page_signing, public.public_action_signing_sign,
  public.public_action_signing_decline to service_role;

-- ── Reminders (server only) ─────────────────────────────────────────────────
--  Signers whose turn it is, who haven't answered, and haven't been nudged
--  within the envelope's reminder interval. At most 5 reminders each.

create or replace function public.due_signature_reminders()
returns table (signer_id uuid, envelope_id uuid, organization_id uuid, name text, email text, title text, organization text)
language sql
stable
security definer
set search_path = public
as $$
  select s.id, e.id, e.organization_id, s.name, s.email, e.title, o.name
  from public.signature_signers s
  join public.signature_envelopes e on e.id = s.envelope_id
  join public.organizations o on o.id = e.organization_id
  where e.status = 'sent'
    and e.reminder_every_days > 0
    and s.status in ('pending', 'viewed')
    and s.email is not null
    and s.reminder_count < 5
    and public.signer_turn_ok(s.id)
    and coalesce(s.last_reminded_at, e.sent_at) < now() - make_interval(days => e.reminder_every_days);
$$;

create or replace function public.record_signature_reminder(p_signer_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  s public.signature_signers;
begin
  update public.signature_signers
     set last_reminded_at = now(), reminder_count = reminder_count + 1
   where id = p_signer_id
  returning * into s;
  if found then
    perform public._signature_event(s.envelope_id, s.id, 'reminded', s.name, null, null);
  end if;
end;
$$;

revoke all on function public.due_signature_reminders from public, anon, authenticated;
revoke all on function public.record_signature_reminder from public, anon, authenticated;
grant execute on function public.due_signature_reminders, public.record_signature_reminder to service_role;

-- ── Sealing (server only) ───────────────────────────────────────────────────

create or replace function public.record_envelope_sealed(
  p_envelope_id uuid, p_sealed_path text, p_sealed_sha256 text
)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  update public.signature_envelopes
     set status = 'completed', completed_at = now(), sealed_path = p_sealed_path, sealed_sha256 = p_sealed_sha256
   where id = p_envelope_id and status = 'signed';
  if found then
    perform public._signature_event(p_envelope_id, null, 'sealed', null, null, null, p_sealed_sha256);
  end if;
end;
$$;

create or replace function public.record_envelope_seal_failed(p_envelope_id uuid, p_detail text)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  perform public._signature_event(p_envelope_id, null, 'seal_failed', null, null, null, p_detail);
end;
$$;

revoke all on function public.record_envelope_sealed from public, anon, authenticated;
revoke all on function public.record_envelope_seal_failed from public, anon, authenticated;
grant execute on function public.record_envelope_sealed, public.record_envelope_seal_failed to service_role;

-- ── Storage ─────────────────────────────────────────────────────────────────
--  signatures/<org>/<envelope>/original.pdf and sealed.pdf

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('signatures', 'signatures', false, 26214400, array['application/pdf'])
on conflict (id) do nothing;

create or replace function public.storage_envelope_id(object_name text)
returns uuid
language sql
immutable
as $$
  select case
    when (storage.foldername(object_name))[2] ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then ((storage.foldername(object_name))[2])::uuid
  end;
$$;

create policy signatures_files_staff_read on storage.objects
  for select to authenticated
  using (bucket_id = 'signatures' and public.storage_path_in_org(name) and public.is_staff());

-- Staff upload the original only while the envelope is a draft; the sealed
-- copy is written by the server.
create policy signatures_files_staff_write on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'signatures' and public.storage_path_in_org(name) and public.is_staff()
    and name like '%/original.pdf'
    and public.envelope_is_draft(public.storage_envelope_id(name))
  );

create policy signatures_files_signer_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'signatures'
    and public.storage_envelope_id(name) in (
      select e.id from public.signature_envelopes e
      where e.status <> 'draft' and e.id in (select public.my_signer_envelope_ids()))
  );

-- ── Realtime ────────────────────────────────────────────────────────────────

alter publication supabase_realtime add table public.signature_envelopes, public.signature_signers;

-- ── Links issued by the server (reminder emails) ────────────────────────────

create or replace function public.issue_public_link_server(
  p_kind public_link_kind, p_subject_id uuid, p_org uuid, p_ttl interval default interval '30 days'
)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  token text;
begin
  if not public.public_link_subject_in_org(p_kind, p_subject_id, p_org) then
    raise exception 'Nothing to share there' using errcode = '42501';
  end if;
  token := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  insert into public.public_links (organization_id, kind, subject_id, token_hash, expires_at)
  values (p_org, p_kind, p_subject_id, encode(sha256(convert_to(token, 'UTF8')), 'hex'), now() + p_ttl);
  return token;
end;
$$;

revoke all on function public.issue_public_link_server from public, anon, authenticated;
grant execute on function public.issue_public_link_server to service_role;
