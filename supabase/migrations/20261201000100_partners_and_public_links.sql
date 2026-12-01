-- ============================================================================
--  Purrperty — Round 2 · Step 1 · Partners and public links
-- ============================================================================
--  Two foundations every later step builds on.
--
--  1. partner_connections — which outside company an organization uses for
--     each capability (payments, screening, …) and whether it's connected.
--     Rows are written by Edge Functions only (service role). Staff can read
--     them; no client can write them, because "connected" must mean the
--     provider confirmed it, not that a phone said so. No secrets live here:
--     platform keys are Edge Function secrets, and per-organization values
--     are provider account ids, which aren't secret.
--
--  2. public_links — share links for people who don't have the app
--     (applicants, guest signers, inspectors). Only a SHA-256 of the token
--     is stored, so a database leak can't be replayed as links. Links are
--     issued and resolved through security-definer functions; the table
--     itself has no write policies.
--
--  Each later step teaches public_link_subject_in_org() about its own kind,
--  so a link can only ever point at a row of the caller's organization.
-- ============================================================================

-- ── Enums ───────────────────────────────────────────────────────────────────
--  Copied from the rawValues of the Swift Domain enums. Change both or
--  neither: a mismatch decodes silently to `.unknown`.

create type partner_kind as enum (
  'payments', 'screening', 'document_verification', 'listing_feeds',
  'telephony', 'email', 'bank_feeds', 'rent_reporting', 'insurance', 'unknown'
);

create type partner_status as enum (
  'not_connected', 'pending', 'connected', 'error', 'disconnected', 'unknown'
);

create type public_link_kind as enum (
  'listing', 'application', 'showing', 'signing', 'inspection', 'unknown'
);

-- ── Partner connections ─────────────────────────────────────────────────────

create table public.partner_connections (
  id                  uuid primary key default gen_random_uuid(),
  organization_id     uuid not null references public.organizations (id) on delete cascade,
  kind                partner_kind   not null,
  provider            text           not null check (provider ~ '^[a-z0-9_]{2,40}$'),
  status              partner_status not null default 'not_connected',
  -- The provider's id for this organization's account (e.g. a Stripe
  -- connected account). Not a secret.
  external_account_id text,
  last_error          text check (last_error is null or length(last_error) <= 500),
  connected_at        timestamptz,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  unique (organization_id, kind)
);

-- ── Public links ────────────────────────────────────────────────────────────

create table public.public_links (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  kind            public_link_kind not null,
  subject_id      uuid not null,
  token_hash      text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  created_by      uuid references public.users (id) on delete set null,
  expires_at      timestamptz,
  revoked_at      timestamptz,
  last_opened_at  timestamptz,
  open_count      integer not null default 0 check (open_count >= 0),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create index public_links_subject_idx on public.public_links (organization_id, kind, subject_id);

-- ── Stamping, timestamps, RLS ───────────────────────────────────────────────
--  force_org_id() refuses any insert without a signed-in staff member, which
--  is right for app writes. Rows written by Edge Functions (service role) or
--  by security-definer functions have no signed-in org, so they must name
--  the organization themselves. This variant trusts an explicit
--  organization_id from those server roles only, and stamps it from the
--  session for everyone else. Deliberately NOT security definer: inside it,
--  current_user is the real caller.

create or replace function public.force_org_id_or_trusted()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  caller_org uuid;
begin
  if current_user in ('service_role', 'postgres', 'supabase_admin')
     and new.organization_id is not null then
    return new;
  end if;
  caller_org := public.current_org_id();
  if caller_org is null then
    raise exception 'No organization for the current user' using errcode = '42501';
  end if;
  new.organization_id := caller_org;
  return new;
end;
$$;

do $$
declare t text;
begin
  foreach t in array array['partner_connections', 'public_links']
  loop
    execute format(
      'create trigger %I before insert on public.%I
         for each row execute function public.force_org_id_or_trusted()',
      t || '_force_org_id', t
    );
    execute format(
      'create trigger %I before update on public.%I
         for each row execute function public.touch_updated_at()',
      t || '_touch_updated_at', t
    );
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
  end loop;
end;
$$;

-- Staff read their organization's rows. No insert/update/delete policies:
-- partner rows come from Edge Functions (service role), links from the
-- functions below.
create policy partner_connections_select on public.partner_connections
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());

create policy public_links_select on public.public_links
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());

-- ── Which subjects a link may point at ──────────────────────────────────────
--  Replaced by later steps as each kind gets its table. Until then every
--  kind is refused, so no link can point at something that doesn't exist.

create or replace function public.public_link_subject_in_org(
  p_kind public_link_kind, p_subject_id uuid, p_org uuid
)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  return false;
end;
$$;

revoke all on function public.public_link_subject_in_org from public, anon, authenticated;

-- ── Issue a link (staff) ────────────────────────────────────────────────────
--  Returns the token once. Only its hash is kept, so it can't be shown again;
--  issuing a new link is how you "see" it again.

create or replace function public.issue_public_link(
  p_kind public_link_kind,
  p_subject_id uuid,
  p_ttl interval default interval '30 days'
)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  caller_org uuid := public.current_org_id();
  token text;
begin
  if caller_org is null or not public.is_staff() then
    raise exception 'Only staff can share links' using errcode = '42501';
  end if;
  if p_ttl is not null and (p_ttl <= interval '0' or p_ttl > interval '180 days') then
    raise exception 'A link lasts between a minute and 180 days' using errcode = '22023';
  end if;
  if not public.public_link_subject_in_org(p_kind, p_subject_id, caller_org) then
    raise exception 'Nothing to share there' using errcode = '42501';
  end if;

  -- 64 hex characters from two v4 UUIDs: 244 random bits from the server's
  -- strong random source, with no extension needed.
  token := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');

  insert into public.public_links (organization_id, kind, subject_id, token_hash, created_by, expires_at)
  values (
    caller_org, p_kind, p_subject_id,
    encode(sha256(convert_to(token, 'UTF8')), 'hex'),
    auth.uid(),
    case when p_ttl is null then null else now() + p_ttl end
  );
  return token;
end;
$$;

grant execute on function public.issue_public_link to authenticated;

-- ── Revoke a link (staff) ───────────────────────────────────────────────────

create or replace function public.revoke_public_link(p_link_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if not public.is_staff() then
    raise exception 'Only staff can revoke links' using errcode = '42501';
  end if;
  update public.public_links
     set revoked_at = coalesce(revoked_at, now())
   where id = p_link_id
     and organization_id = public.current_org_id();
end;
$$;

grant execute on function public.revoke_public_link to authenticated;

-- ── Resolve a link (anyone holding the token) ───────────────────────────────
--  Called by the public-pages Edge Function. Returns nothing for an unknown,
--  expired or revoked token, with no hint which, so tokens can't be probed.

create or replace function public.resolve_public_link(p_token text)
returns table (link_id uuid, kind public_link_kind, subject_id uuid, organization_id uuid)
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then
    return;
  end if;
  return query
    update public.public_links l
       set open_count = l.open_count + 1,
           last_opened_at = now()
     where l.token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex')
       and l.revoked_at is null
       and (l.expires_at is null or l.expires_at > now())
    returning l.id, l.kind, l.subject_id, l.organization_id;
end;
$$;

grant execute on function public.resolve_public_link to anon, authenticated;
