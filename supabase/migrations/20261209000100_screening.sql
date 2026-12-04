-- ============================================================================
--  Purrperty — Round 2 · Step 10 · Screening
-- ============================================================================
--  Credit, criminal-record and tenant-record checks through a screening
--  provider (default Certn; swappable). How it goes:
--
--   1. Staff ask for screening of one person on a complete application
--      (request_screening). Only lawful checks exist here.
--   2. The screening-request Edge Function opens a case with the provider,
--      which emails the applicant. They consent, and pay when the applicant
--      pays, on the provider's own page; the Ontario Consumer Reporting Act
--      needs that consent before a credit report is pulled.
--   3. The provider's signed webhook (screening-webhook) moves the status
--      along and, once complete, stores the results and the report PDF.
--      Events are de-duplicated by the provider's event id, and a status
--      never moves backwards (webhooks can arrive out of order).
--   4. Staff see the results next to the listing's needs. Purrperty never
--      says "approved". Declining because of a report tells the applicant
--      which agency it came from (Consumer Reporting Act s. 10).
--
--  Also here: the Premium document check on uploaded pay stubs and bank
--  statements (a provider interface; the result is a flag for a person to
--  look at, never a decision), and org_has_premium(), the server's own
--  copy of the plan rule.
-- ============================================================================

create type screening_check as enum ('credit', 'criminal', 'tenant_records', 'unknown');
create type screening_status as enum ('requested', 'invited', 'in_progress', 'action_needed', 'complete', 'cancelled', 'failed', 'unknown');
create type screening_payer as enum ('applicant', 'landlord', 'unknown');
create type document_check_status as enum ('not_checked', 'checking', 'looks_ok', 'possible_edit', 'unreadable', 'unknown');

-- ── Plan ────────────────────────────────────────────────────────────────────
--  The app checks the plan to show the paywall; the server decides.

create or replace function public.org_has_premium(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.organizations
                 where id = p_org and plan in ('professional', 'premium', 'enterprise'));
$$;

revoke all on function public.org_has_premium from public, anon, authenticated;
grant execute on function public.org_has_premium to service_role;

-- ── Screening requests ──────────────────────────────────────────────────────

create table public.screening_requests (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  application_id   uuid not null references public.applications (id) on delete cascade,
  person_id        uuid not null references public.application_people (id) on delete cascade,
  provider         text not null default 'certn' check (provider ~ '^[a-z0-9_]{2,40}$'),
  checks           screening_check[] not null check (cardinality(checks) between 1 and 3),
  payer            screening_payer not null default 'applicant',
  status           screening_status not null default 'requested',
  -- The provider's case id, and the page where the applicant consents.
  external_id      text,
  invite_url       text check (invite_url is null or invite_url ~ '^https://'),
  -- [{ "check": "credit", "outcome": "clear" | "records_found" | "review"
  --    | "not_available", "score": 712, "summary": "…" }]
  results          jsonb not null default '[]'::jsonb check (jsonb_typeof(results) = 'array'),
  -- <org>/<request>.pdf in the 'screening' bucket.
  report_path      text,
  failure          text check (failure is null or length(failure) <= 300),
  requested_by     uuid references auth.users (id) on delete set null,
  completed_at     timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create index screening_requests_app_idx on public.screening_requests (application_id);
create unique index screening_requests_external_idx on public.screening_requests (provider, external_id) where external_id is not null;
-- One open request per person at a time.
create unique index screening_requests_one_open on public.screening_requests (person_id)
  where status in ('requested', 'invited', 'in_progress', 'action_needed');

create trigger screening_requests_force_org_id before insert on public.screening_requests
  for each row execute function public.force_org_id_or_trusted();
create trigger screening_requests_touch_updated_at before update on public.screening_requests
  for each row execute function public.touch_updated_at();
alter table public.screening_requests enable row level security;
alter table public.screening_requests force row level security;

-- Staff read. Every write goes through the functions below.
create policy screening_requests_select on public.screening_requests
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());

-- Provider webhook events already handled, so a retry does nothing twice.
create table public.provider_events (
  provider     text not null,
  event_id     text not null,
  received_at  timestamptz not null default now(),
  primary key (provider, event_id)
);
alter table public.provider_events enable row level security;
alter table public.provider_events force row level security;
-- No policies: the service role only.

-- ── Staff: ask for screening ────────────────────────────────────────────────

create or replace function public.request_screening(
  p_person_id uuid, p_checks screening_check[], p_payer screening_payer default 'applicant'
)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  p public.application_people;
  a public.applications;
  v_provider text;
  v_id uuid;
begin
  if not public.is_staff() then
    raise exception 'Only staff can ask for screening' using errcode = '42501';
  end if;
  select * into p from public.application_people
   where id = p_person_id and organization_id = public.current_org_id();
  if not found then
    raise exception 'That person isn''t on one of your applications' using errcode = '42501';
  end if;
  select * into a from public.applications where id = p.application_id and deleted_at is null;
  if a.status not in ('submitted', 'approved') then
    raise exception 'Ask for screening once the application is complete' using errcode = 'P0001';
  end if;
  if p.submitted_at is null then
    raise exception 'They haven''t sent their part yet' using errcode = 'P0001';
  end if;
  if p.email is null then
    raise exception 'They need an email address: the screening company writes to them there' using errcode = 'P0001';
  end if;
  if p_checks is null or cardinality(p_checks) = 0 or 'unknown' = any(p_checks) then
    raise exception 'Choose at least one check' using errcode = 'P0001';
  end if;
  if p_payer is null or p_payer = 'unknown' then
    raise exception 'Choose who pays' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.screening_requests where person_id = p.id
             and status in ('requested', 'invited', 'in_progress', 'action_needed')) then
    raise exception 'Screening is already under way for them' using errcode = 'P0001';
  end if;

  select provider into v_provider from public.partner_connections
   where organization_id = p.organization_id and kind = 'screening';
  insert into public.screening_requests (organization_id, application_id, person_id, provider, checks, payer, requested_by)
  values (p.organization_id, a.id, p.id, coalesce(v_provider, 'certn'),
          (select array_agg(distinct c) from unnest(p_checks) c), p_payer, auth.uid())
  returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.request_screening from public, anon;
grant execute on function public.request_screening to authenticated;

create or replace function public.cancel_screening(p_request_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if not public.is_staff() then
    raise exception 'Only staff can cancel screening' using errcode = '42501';
  end if;
  update public.screening_requests set status = 'cancelled'
   where id = p_request_id and organization_id = public.current_org_id()
     and status in ('requested', 'invited', 'action_needed');
  if not found then
    raise exception 'It can''t be cancelled now' using errcode = 'P0001';
  end if;
end;
$$;

revoke all on function public.cancel_screening from public, anon;
grant execute on function public.cancel_screening to authenticated;

-- ── Server: provider results ────────────────────────────────────────────────

-- After the provider opened its case (screening-request).
create or replace function public.record_screening_invite(
  p_request_id uuid, p_external_id text, p_invite_url text, p_failure text default null
)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if p_failure is not null then
    update public.screening_requests set status = 'failed', failure = left(p_failure, 300)
     where id = p_request_id and status = 'requested';
    return;
  end if;
  update public.screening_requests
     set status = 'invited', external_id = p_external_id,
         invite_url = case when p_invite_url ~ '^https://' then p_invite_url end
   where id = p_request_id and status = 'requested';
end;
$$;

revoke all on function public.record_screening_invite from public, anon, authenticated;
grant execute on function public.record_screening_invite to service_role;

-- From a verified webhook. Returns false for an event already handled or a
-- case that isn't ours. A status only moves forward.
create or replace function public.record_screening_event(
  p_provider text, p_event_id text, p_external_id text, p_status screening_status,
  p_results jsonb default null, p_report_path text default null
)
returns boolean
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  r public.screening_requests;
  rank_of constant jsonb := '{"requested":0,"invited":1,"action_needed":2,"in_progress":2,"complete":3,"failed":3,"cancelled":3}';
begin
  insert into public.provider_events (provider, event_id) values (p_provider, p_event_id)
  on conflict do nothing;
  if not found then return false; end if;

  select * into r from public.screening_requests
   where provider = p_provider and external_id = p_external_id for update;
  if not found then return false; end if;
  if r.status in ('complete', 'failed', 'cancelled') then return false; end if;
  if coalesce((rank_of ->> p_status::text)::int, -1) < coalesce((rank_of ->> r.status::text)::int, 0)
     and not (p_status = 'in_progress' and r.status = 'action_needed') then
    return false;
  end if;

  update public.screening_requests set
    status = p_status,
    results = case when p_results is not null and jsonb_typeof(p_results) = 'array' then p_results else results end,
    report_path = coalesce(p_report_path, report_path),
    completed_at = case when p_status = 'complete' then now() else completed_at end
  where id = r.id;
  return true;
end;
$$;

revoke all on function public.record_screening_event from public, anon, authenticated;
grant execute on function public.record_screening_event to service_role;

-- ── Report files ────────────────────────────────────────────────────────────

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('screening', 'screening', false, 20971520, array['application/pdf'])
on conflict (id) do nothing;

create policy screening_files_staff_read on storage.objects
  for select to authenticated
  using (bucket_id = 'screening' and public.storage_path_in_org(name) and public.is_staff());
-- Written only by screening-webhook (service role).

-- ── Document check (Premium) ────────────────────────────────────────────────

alter table public.application_documents
  add column check_status document_check_status not null default 'not_checked',
  add column check_note text check (check_note is null or length(check_note) <= 500),
  add column checked_at timestamptz;

-- Written by document-check after it confirmed the caller and the plan.
create or replace function public.record_document_check(
  p_document_id uuid, p_status document_check_status, p_note text default null
)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  update public.application_documents
     set check_status = p_status, check_note = left(p_note, 500),
         checked_at = case when p_status = 'checking' then checked_at else now() end
   where id = p_document_id;
end;
$$;

revoke all on function public.record_document_check from public, anon, authenticated;
grant execute on function public.record_document_check to service_role;

-- ── The applicant's page shows what was asked of them ───────────────────────

create or replace function public.public_page_application(p_token text, p_data jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  lk public.public_links := public._public_link(p_token, 'application');
  p public.application_people;
  a public.applications;
  l public.listings;
  home jsonb;
begin
  if lk.id is null then return null; end if;
  select * into p from public.application_people where id = lk.subject_id;
  if not found then return null; end if;
  select * into a from public.applications where id = p.application_id and deleted_at is null;
  if not found then return null; end if;
  select * into l from public.listings where id = a.listing_id;
  home := public._listing_public(l);

  return jsonb_build_object(
    'listing', jsonb_build_object('title', home -> 'title', 'rent', home -> 'rent', 'address', home -> 'address',
                                  'landlord', home -> 'landlord', 'available_on', home -> 'available_on'),
    'status', a.status,
    -- The outcome, without staff notes.
    'decline_reason', a.decline_reason,
    'role', p.role,
    'wants_references', l.wants_references,
    'me', jsonb_build_object(
      'name', p.name, 'email', p.email, 'phone', p.phone,
      'employment', p.employment, 'monthly_income', p.monthly_income, 'income_note', p.income_note,
      'rental_history', p.rental_history, 'references', p."references",
      'submitted_at', p.submitted_at,
      'documents', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'file_name', d.file_name)
                                              order by d.created_at)
                             from public.application_documents d
                             where d.person_id = p.id and d.uploaded_at is not null), '[]'::jsonb)),
    -- Household details only for the person who manages the application.
    'household', case when p.role = 'primary' then jsonb_build_object(
      'move_in_on', a.move_in_on, 'occupants', a.occupants, 'has_pets', a.has_pets,
      'pets_detail', a.pets_detail, 'smokes', a.smokes,
      'questions', l.application_questions, 'answers', a.answers) end,
    -- Screening the landlord asked this person for: what, who pays, and where
    -- to consent. Never the results: the agency gives the applicant their
    -- own copy.
    'screenings', coalesce((select jsonb_agg(jsonb_build_object(
                     'checks', s.checks, 'payer', s.payer, 'status', s.status, 'provider', s.provider,
                     'invite_url', case when s.status in ('invited', 'action_needed') then s.invite_url end)
                     order by s.created_at)
                   from public.screening_requests s
                   where s.person_id = p.id and s.status not in ('cancelled', 'failed')), '[]'::jsonb),
    -- Consumer Reporting Act s. 10: when a consumer report played a part in
    -- a decline, the applicant is told, and which agency it came from.
    'screening_agency', case when a.decline_reason = 'screening_result' then
                          (select s.provider from public.screening_requests s
                           where s.application_id = a.id and s.status = 'complete'
                           order by s.completed_at desc limit 1) end,
    -- Everyone on it: names and whether they've finished. No one else's details.
    'people', (select jsonb_agg(jsonb_build_object('name', x.name, 'role', x.role, 'done', x.submitted_at is not null,
                                                   'is_me', x.id = p.id) order by x.created_at)
               from public.application_people x where x.application_id = a.id)
  );
end;
$$;

revoke all on function public.public_page_application from public, anon, authenticated;
grant execute on function public.public_page_application to service_role;

alter publication supabase_realtime add table public.screening_requests;
