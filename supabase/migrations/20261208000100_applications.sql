-- ============================================================================
--  Purrperty — Round 2 · Step 9 · Applications
-- ============================================================================
--  A rental application, filled in on the public application page (web/pages,
--  kind 'application') and reviewed in the app.
--
--  • Every adult fills in and consents to their own part. The person who
--    starts the application (primary) adds co-applicants and guarantors;
--    each gets their own link. A link opens one person's section, never
--    another's details.
--  • It starts from the listing page ("Apply") or from a lead the landlord
--    invites (pre-filled from the lead's answers).
--  • Only lawful questions: household size, move-in, pets, smoking, work
--    and income (amount, never its source), past homes, references, and up
--    to five of the landlord's own questions. Nothing on the Human Rights
--    Code's protected grounds. No SIN, no ID uploads.
--  • Staff review against the listing's stated needs, the same for everyone,
--    and decide. A decline needs a reason from a fixed, lawful list, and is
--    recorded with who decided and when. The applicant sees the outcome on
--    their link.
--  • Applicant-filled answers can't be changed by staff (applications_guard).
-- ============================================================================

create type application_status as enum ('in_progress', 'submitted', 'approved', 'declined', 'withdrawn', 'unknown');
create type applicant_role as enum ('primary', 'co_applicant', 'guarantor', 'unknown');
create type application_decline_reason as enum (
  'chose_another_applicant',   -- someone else applied for the same home
  'unit_no_longer_available',
  'move_in_date',              -- the dates don't line up
  'occupancy_limit',           -- the unit's fire/building code limit
  'smoking',                   -- a no-smoking building or unit
  'incomplete',                -- required parts were left out
  'could_not_verify',          -- income, work or history couldn't be confirmed
  'references',
  'rental_history',
  'screening_result',          -- step 10: a credit or background report
  'unknown'
);
create type application_document_kind as enum ('proof_of_income', 'employment_letter', 'reference_letter', 'other', 'unknown');

-- ── What the landlord asks, per listing ─────────────────────────────────────

alter table public.listings
  add column accepts_applications boolean not null default true,
  -- [{ "id": "q1", "text": "…" }], at most five, each up to 200 characters.
  -- The app checks the wording for protected grounds before saving.
  add column application_questions jsonb not null default '[]'::jsonb
    check (jsonb_typeof(application_questions) = 'array' and jsonb_array_length(application_questions) <= 5),
  add column wants_references smallint not null default 2 check (wants_references between 0 and 3);

-- ── Tables ──────────────────────────────────────────────────────────────────

create table public.applications (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  listing_id       uuid not null references public.listings (id) on delete cascade,
  lead_id          uuid references public.leads (id) on delete set null,
  status           application_status not null default 'in_progress',
  -- The household, from the primary applicant.
  move_in_on       date,
  occupants        smallint check (occupants is null or occupants between 1 and 20),
  has_pets         boolean,
  pets_detail      text check (pets_detail is null or length(pets_detail) <= 200),
  smokes           boolean,
  -- [{ "question": "…", "answer": "…" }]: the question text is kept with
  -- the answer, so a later edit to the listing doesn't change what was asked.
  answers          jsonb not null default '[]'::jsonb check (jsonb_typeof(answers) = 'array'),
  submitted_at     timestamptz,
  -- The decision (staff).
  decided_at       timestamptz,
  decided_by       uuid references auth.users (id) on delete set null,
  decline_reason   application_decline_reason,
  decline_note     text check (decline_note is null or length(decline_note) <= 500),
  staff_note       text check (staff_note is null or length(staff_note) <= 2000),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted_at       timestamptz,
  check (status <> 'declined' or decline_reason is not null)
);

create index applications_org_idx on public.applications (organization_id, created_at desc) where deleted_at is null;
create index applications_listing_idx on public.applications (listing_id);
create index applications_lead_idx on public.applications (lead_id);

create table public.application_people (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  application_id   uuid not null references public.applications (id) on delete cascade,
  role             applicant_role not null default 'co_applicant',
  name             text not null check (length(trim(name)) between 1 and 120),
  email            text check (email is null or email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  phone            text check (phone is null or phone ~ '^\+?[0-9 ().-]{7,20}$'),
  -- [{ "employer", "title", "since", "contact" }], up to 3.
  employment       jsonb not null default '[]'::jsonb check (jsonb_typeof(employment) = 'array' and jsonb_array_length(employment) <= 3),
  -- Total, before tax. Never where it comes from (a protected ground).
  monthly_income   numeric(12,2) check (monthly_income is null or monthly_income between 0 and 1000000),
  income_note      text check (income_note is null or length(income_note) <= 300),
  -- [{ "address", "from", "to", "rent", "landlord", "landlord_contact" }], up to 3.
  rental_history   jsonb not null default '[]'::jsonb check (jsonb_typeof(rental_history) = 'array' and jsonb_array_length(rental_history) <= 3),
  -- [{ "name", "relationship", "contact" }], up to 3.
  "references"     jsonb not null default '[]'::jsonb check (jsonb_typeof("references") = 'array' and jsonb_array_length("references") <= 3),
  consent_at       timestamptz,
  consent_ip       text,
  consent_ua       text,
  submitted_at     timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create index application_people_app_idx on public.application_people (application_id);
create unique index application_people_one_primary on public.application_people (application_id) where role = 'primary';

create table public.application_documents (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  application_id   uuid not null references public.applications (id) on delete cascade,
  person_id        uuid not null references public.application_people (id) on delete cascade,
  kind             application_document_kind not null default 'other',
  file_name        text not null check (length(trim(file_name)) between 1 and 200),
  content_type     text not null check (content_type in ('application/pdf', 'image/jpeg', 'image/png', 'image/heic')),
  size_bytes       integer not null check (size_bytes between 1 and 10485760),
  -- <org>/<application>/<document id>.<ext> in the 'applications' bucket.
  path             text not null unique,
  -- Set once the file is really in storage.
  uploaded_at      timestamptz,
  created_at       timestamptz not null default now()
);

create index application_documents_app_idx on public.application_documents (application_id);

do $$
declare t text;
begin
  foreach t in array array['applications', 'application_people', 'application_documents']
  loop
    execute format('create trigger %I before insert on public.%I for each row execute function public.force_org_id_or_trusted()',
                   t || '_force_org_id', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
  end loop;
end;
$$;

create trigger applications_touch_updated_at before update on public.applications
  for each row execute function public.touch_updated_at();
create trigger application_people_touch_updated_at before update on public.application_people
  for each row execute function public.touch_updated_at();

-- ── Staff decide; only applicants change their answers ──────────────────────
--  Not security definer: current_user is the real caller. The public
--  functions below run as the owner, which is trusted.

create or replace function public.applications_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  trusted boolean := current_user in ('service_role', 'postgres', 'supabase_admin');
begin
  if tg_op = 'UPDATE' and not trusted then
    if new.listing_id is distinct from old.listing_id or new.lead_id is distinct from old.lead_id
       or new.organization_id is distinct from old.organization_id
       or new.move_in_on is distinct from old.move_in_on or new.occupants is distinct from old.occupants
       or new.has_pets is distinct from old.has_pets or new.pets_detail is distinct from old.pets_detail
       or new.smokes is distinct from old.smokes or new.answers is distinct from old.answers
       or new.submitted_at is distinct from old.submitted_at or new.created_at is distinct from old.created_at then
      raise exception 'Only the applicant can change their answers' using errcode = '42501';
    end if;
    if new.status is distinct from old.status then
      -- Staff decide on complete applications, or reopen a decision.
      if new.status in ('approved', 'declined') and old.status not in ('submitted', 'approved', 'declined')
         and not (new.status = 'declined' and old.status = 'in_progress') then
        raise exception 'Wait until everyone on the application has finished their part' using errcode = 'P0001';
      end if;
      if new.status in ('in_progress', 'withdrawn', 'unknown') then
        raise exception 'Only the applicant can do that' using errcode = '42501';
      end if;
      if new.status = 'submitted' and old.status not in ('approved', 'declined') then
        raise exception 'That can''t be changed back' using errcode = 'P0001';
      end if;
    end if;
  end if;

  if tg_op = 'UPDATE' and new.status is distinct from old.status then
    if new.status in ('approved', 'declined') then
      new.decided_at := now();
      new.decided_by := auth.uid();
    else
      new.decided_at := null;
      new.decided_by := null;
    end if;
  end if;
  if new.status <> 'declined' then
    new.decline_reason := null;
    new.decline_note := null;
  elsif new.decline_reason is null or new.decline_reason = 'unknown' then
    raise exception 'Choose why it was declined' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create trigger applications_guard before insert or update on public.applications
  for each row execute function public.applications_guard();

-- A submitted application moves its lead to "applied".
create or replace function public.application_lead_status()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.lead_id is not null and new.status = 'submitted' and old.status = 'in_progress' then
    update public.leads set status = 'applied'
     where id = new.lead_id and status in ('new', 'contacted', 'showing');
  end if;
  return new;
end;
$$;

create trigger application_lead_status after update on public.applications
  for each row execute function public.application_lead_status();

-- ── RLS: staff read everything and decide; applicants use their link ────────

create policy applications_select on public.applications
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());
create policy applications_update on public.applications
  for update to authenticated
  using (organization_id = public.current_org_id() and public.is_staff())
  with check (organization_id = public.current_org_id() and public.is_staff());

create policy application_people_select on public.application_people
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());

create policy application_documents_select on public.application_documents
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff() and uploaded_at is not null);
-- Staff may delete files once they're done with them (privacy).
create policy application_documents_delete on public.application_documents
  for delete to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());

-- ── Files ───────────────────────────────────────────────────────────────────

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('applications', 'applications', false, 10485760,
        array['application/pdf', 'image/jpeg', 'image/png', 'image/heic'])
on conflict (id) do nothing;

create policy applications_files_staff_read on storage.objects
  for select to authenticated
  using (bucket_id = 'applications' and public.storage_path_in_org(name) and public.is_staff());
create policy applications_files_staff_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'applications' and public.storage_path_in_org(name) and public.is_staff());
-- Uploads come only through signed upload URLs made by public-pages.

-- ── Links: one per person ───────────────────────────────────────────────────

create or replace function public.public_link_subject_application(p_subject_id uuid, p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.application_people p
                 join public.applications a on a.id = p.application_id
                 where p.id = p_subject_id and p.organization_id = p_org and a.deleted_at is null);
$$;

revoke all on function public.public_link_subject_application from public, anon, authenticated;

-- ── Helpers ─────────────────────────────────────────────────────────────────

-- Keeps only the named keys of up to `max_items` objects, as trimmed text
-- of at most 200 characters. Anything else a visitor sends is dropped.
create or replace function public._clean_items(p_items jsonb, p_keys text[], p_max int)
returns jsonb
language sql
immutable
as $$
  select coalesce(jsonb_agg(item order by ord), '[]'::jsonb)
  from (
    select ord, jsonb_object_agg(k, left(trim(e ->> k), 200)) as item
    from jsonb_array_elements(case when jsonb_typeof(p_items) = 'array' then p_items else '[]'::jsonb end)
           with ordinality as x(e, ord)
    cross join unnest(p_keys) as k
    where ord <= p_max and jsonb_typeof(e) = 'object' and nullif(trim(e ->> k), '') is not null
    group by ord
  ) cleaned;
$$;

revoke all on function public._clean_items from public, anon, authenticated;

create or replace function public._application_person(p_token text)
returns public.application_people
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  lk public.public_links := public._public_link(p_token, 'application');
  p public.application_people;
begin
  if lk.id is null then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  select * into p from public.application_people where id = lk.subject_id;
  if not found then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  return p;
end;
$$;

revoke all on function public._application_person from public, anon, authenticated;

-- Starts an application with its primary applicant. Server side only.
create or replace function public._start_application(
  l public.listings, p_lead_id uuid, p_name text, p_email text, p_phone text,
  p_move_in date, p_occupants smallint, p_pets boolean, p_pets_detail text, p_smokes boolean
)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_app uuid;
  v_person uuid;
begin
  insert into public.applications (organization_id, listing_id, lead_id, move_in_on, occupants, has_pets, pets_detail, smokes)
  values (l.organization_id, l.id, p_lead_id, p_move_in, p_occupants, p_pets, p_pets_detail, p_smokes)
  returning id into v_app;
  insert into public.application_people (organization_id, application_id, role, name, email, phone)
  values (l.organization_id, v_app, 'primary', p_name, p_email, p_phone)
  returning id into v_person;
  return v_person;
end;
$$;

revoke all on function public._start_application from public, anon, authenticated;

-- ── Staff: invite a lead to apply ───────────────────────────────────────────
--  Pre-filled from the lead. If they already have an application in
--  progress, a fresh link to it is returned instead.

create or replace function public.invite_application(p_lead_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  ld public.leads;
  l public.listings;
  v_person uuid;
begin
  if not public.is_staff() then
    raise exception 'Only staff can invite applicants' using errcode = '42501';
  end if;
  select * into ld from public.leads
   where id = p_lead_id and organization_id = public.current_org_id() and deleted_at is null;
  if not found then
    raise exception 'That person isn''t in your inbox' using errcode = '42501';
  end if;
  select * into l from public.listings where id = ld.listing_id and deleted_at is null;
  if not found or l.status not in ('live', 'paused') then
    raise exception 'Invite them from a listing that''s up' using errcode = 'P0001';
  end if;
  if ld.email is null and ld.phone is null then
    raise exception 'Add their email or phone first' using errcode = 'P0001';
  end if;

  select p.id into v_person from public.application_people p
    join public.applications a on a.id = p.application_id
   where a.lead_id = ld.id and a.listing_id = l.id and a.status = 'in_progress' and a.deleted_at is null and p.role = 'primary';
  if v_person is null then
    v_person := public._start_application(l, ld.id, ld.name, ld.email, ld.phone,
                                          ld.move_in_on, ld.occupants, ld.has_pets, ld.pets_detail, ld.smokes);
  end if;
  return jsonb_build_object(
    'application_id', (select application_id from public.application_people where id = v_person),
    'person_id', v_person,
    'token', public.issue_public_link_server('application', v_person, l.organization_id, interval '30 days'));
end;
$$;

revoke all on function public.invite_application from public, anon;
grant execute on function public.invite_application to authenticated;

-- ── Public: apply from the listing page (server only) ───────────────────────

create or replace function public.public_action_listing_apply(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  lk public.public_links := public._public_link(p_token, 'listing');
  l public.listings;
  v_name text := trim(coalesce(p_data ->> 'name', ''));
  v_email text := nullif(lower(trim(coalesce(p_data ->> 'email', ''))), '');
  v_phone text := nullif(trim(coalesce(p_data ->> 'phone', '')), '');
  v_lead uuid;
  v_person uuid;
begin
  if lk.id is null then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  select * into l from public.listings where id = lk.subject_id and deleted_at is null;
  if not found or l.status <> 'live' or not l.accepts_applications then
    raise exception 'This home isn''t taking applications right now' using errcode = 'P0001';
  end if;
  if coalesce(p_data ->> 'website', '') <> '' then
    return jsonb_build_object('ok', true);
  end if;
  if length(v_name) not between 1 and 120 then
    raise exception 'Add your name' using errcode = 'P0001';
  end if;
  if v_email is null or v_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Add an email the landlord can reach you at' using errcode = 'P0001';
  end if;
  if v_phone is not null and v_phone !~ '^\+?[0-9 ().-]{7,20}$' then
    raise exception 'That phone number doesn''t look right' using errcode = 'P0001';
  end if;
  if (p_data ->> 'consent')::boolean is not true then
    raise exception 'Agree to share your application with the landlord first' using errcode = 'P0001';
  end if;
  if (select count(*) from public.applications where listing_id = l.id and created_at > now() - interval '1 hour') >= 30 then
    raise exception 'Lots of people are applying right now. Try again in a little while.' using errcode = 'P0001';
  end if;
  -- Never hand out an existing application to whoever types its email.
  if exists (select 1 from public.application_people p join public.applications a on a.id = p.application_id
             where a.listing_id = l.id and a.status in ('in_progress', 'submitted') and a.deleted_at is null
               and lower(p.email) = v_email) then
    raise exception 'You''ve already started an application for this home. Use the link from then, or ask the landlord to send it again.'
      using errcode = 'P0001';
  end if;

  select id into v_lead from public.leads
   where listing_id = l.id and lower(email) = v_email and deleted_at is null
   order by created_at desc limit 1;
  if v_lead is null then
    insert into public.leads (organization_id, listing_id, source, name, email, phone, consent_at)
    values (l.organization_id, l.id, 'listing_page', v_name, v_email, v_phone, now())
    returning id into v_lead;
  end if;

  v_person := public._start_application(
    l, v_lead, v_name, v_email, v_phone,
    (select move_in_on from public.leads where id = v_lead), (select occupants from public.leads where id = v_lead),
    (select has_pets from public.leads where id = v_lead), (select pets_detail from public.leads where id = v_lead),
    (select smokes from public.leads where id = v_lead));
  return jsonb_build_object('ok', true,
    'token', public.issue_public_link_server('application', v_person, l.organization_id, interval '30 days'));
end;
$$;

revoke all on function public.public_action_listing_apply from public, anon, authenticated;
grant execute on function public.public_action_listing_apply to service_role;

-- The listing page needs to know whether to show "Apply".
create or replace function public.public_page_listing(p_token text, p_data jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  lk public.public_links := public._public_link(p_token, 'listing');
  l public.listings;
begin
  if lk.id is null then return null; end if;
  select * into l from public.listings where id = lk.subject_id and deleted_at is null;
  if not found or l.status in ('draft', 'paused') then return null; end if;
  if l.status = 'leased' then
    return jsonb_build_object('status', 'leased', 'title', l.title);
  end if;
  update public.listings set view_count = view_count + 1 where id = l.id;
  return public._listing_public(l)
    || jsonb_build_object('status', 'live', 'showings', public._listing_open_showings(l.id),
                          'accepts_applications', l.accepts_applications);
end;
$$;

revoke all on function public.public_page_listing from public, anon, authenticated;
grant execute on function public.public_page_listing to service_role;

-- ── Public: the application page (server only) ──────────────────────────────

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
    -- Everyone on it: names and whether they've finished. No one else's details.
    'people', (select jsonb_agg(jsonb_build_object('name', x.name, 'role', x.role, 'done', x.submitted_at is not null,
                                                   'is_me', x.id = p.id) order by x.created_at)
               from public.application_people x where x.application_id = a.id)
  );
end;
$$;

revoke all on function public.public_page_application from public, anon, authenticated;
grant execute on function public.public_page_application to service_role;

-- Saves this person's part (and, for the primary, the household). Can be
-- called any number of times until they submit.
create or replace function public.public_action_application_save(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  p public.application_people := public._application_person(p_token);
  a public.applications;
  l public.listings;
  v_income numeric;
begin
  select * into a from public.applications where id = p.application_id and deleted_at is null for update;
  if a.status <> 'in_progress' or p.submitted_at is not null then
    raise exception 'This part was already sent, so it can''t be changed' using errcode = 'P0001';
  end if;
  begin
    v_income := nullif(p_data ->> 'monthly_income', '')::numeric;
  exception when others then
    raise exception 'Write income as a number, e.g. 4200' using errcode = 'P0001';
  end;

  update public.application_people set
    name = coalesce(nullif(left(trim(p_data ->> 'name'), 120), ''), name),
    email = case when p_data ? 'email' then nullif(lower(trim(p_data ->> 'email')), '') else email end,
    phone = case when p_data ? 'phone' then nullif(trim(p_data ->> 'phone'), '') else phone end,
    employment = public._clean_items(p_data -> 'employment', array['employer', 'title', 'since', 'contact'], 3),
    monthly_income = v_income,
    income_note = left(nullif(trim(coalesce(p_data ->> 'income_note', '')), ''), 300),
    rental_history = public._clean_items(p_data -> 'rental_history',
                       array['address', 'from', 'to', 'rent', 'landlord', 'landlord_contact'], 3),
    "references" = public._clean_items(p_data -> 'references', array['name', 'relationship', 'contact'], 3)
  where id = p.id;

  if p.role = 'primary' then
    select * into l from public.listings where id = a.listing_id;
    update public.applications set
      move_in_on = nullif(p_data ->> 'move_in_on', '')::date,
      occupants = nullif(p_data ->> 'occupants', '')::smallint,
      has_pets = nullif(p_data ->> 'has_pets', '')::boolean,
      pets_detail = left(nullif(trim(coalesce(p_data ->> 'pets_detail', '')), ''), 200),
      smokes = nullif(p_data ->> 'smokes', '')::boolean,
      -- Answers only to the questions this listing asks, with their text.
      answers = coalesce((
        select jsonb_agg(jsonb_build_object('question', q ->> 'text',
                                            'answer', left(trim(p_data -> 'answers' ->> (q ->> 'id')), 1000)) order by ord)
        from jsonb_array_elements(l.application_questions) with ordinality as x(q, ord)
        where nullif(trim(p_data -> 'answers' ->> (q ->> 'id')), '') is not null), '[]'::jsonb)
    where id = a.id;
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.public_action_application_save from public, anon, authenticated;
grant execute on function public.public_action_application_save to service_role;

-- The primary applicant adds an adult who will live there, or a guarantor.
-- Returns their link to pass on.
create or replace function public.public_action_application_add_person(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  p public.application_people := public._application_person(p_token);
  a public.applications;
  v_name text := trim(coalesce(p_data ->> 'name', ''));
  v_email text := nullif(lower(trim(coalesce(p_data ->> 'email', ''))), '');
  v_role applicant_role := case when p_data ->> 'role' = 'guarantor' then 'guarantor' else 'co_applicant' end;
  v_new uuid;
begin
  if p.role <> 'primary' then
    raise exception 'Only the person who started the application can add people' using errcode = 'P0001';
  end if;
  select * into a from public.applications where id = p.application_id and deleted_at is null for update;
  if a.status <> 'in_progress' then
    raise exception 'This application was already sent' using errcode = 'P0001';
  end if;
  if length(v_name) not between 1 and 120 then
    raise exception 'Add their name' using errcode = 'P0001';
  end if;
  if v_email is not null and v_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'That email doesn''t look right' using errcode = 'P0001';
  end if;
  if (select count(*) from public.application_people where application_id = a.id) >= 6 then
    raise exception 'An application can have up to six people' using errcode = 'P0001';
  end if;
  insert into public.application_people (organization_id, application_id, role, name, email)
  values (a.organization_id, a.id, v_role, v_name, v_email)
  returning id into v_new;
  return jsonb_build_object('ok', true, 'name', v_name,
    'token', public.issue_public_link_server('application', v_new, a.organization_id, interval '30 days'));
end;
$$;

revoke all on function public.public_action_application_add_person from public, anon, authenticated;
grant execute on function public.public_action_application_add_person to service_role;

-- Sends this person's part, with their consent. When everyone has, the
-- application is complete and goes to the landlord.
create or replace function public.public_action_application_submit(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  p public.application_people := public._application_person(p_token);
  a public.applications;
  l public.listings;
  waiting int;
begin
  select * into a from public.applications where id = p.application_id and deleted_at is null for update;
  if a.status <> 'in_progress' or p.submitted_at is not null then
    raise exception 'This part was already sent' using errcode = 'P0001';
  end if;
  select * into l from public.listings where id = a.listing_id;
  if (p_data ->> 'consent')::boolean is not true then
    raise exception 'Agree to share your application with the landlord first' using errcode = 'P0001';
  end if;
  if p.email is null and p.phone is null then
    raise exception 'Add an email or phone number' using errcode = 'P0001';
  end if;
  if p.role = 'primary' then
    if a.move_in_on is null or a.occupants is null then
      raise exception 'Add when you''d move in and how many people will live there' using errcode = 'P0001';
    end if;
    if jsonb_array_length(p."references") < l.wants_references then
      raise exception '%', format('The landlord asks for %s reference%s. Add them before sending.',
                                  l.wants_references, case when l.wants_references = 1 then '' else 's' end)
        using errcode = 'P0001';
    end if;
  end if;

  update public.application_people
     set submitted_at = now(), consent_at = now(),
         consent_ip = left(p_data ->> '_ip', 64), consent_ua = left(p_data ->> '_ua', 300)
   where id = p.id;

  select count(*) into waiting from public.application_people
   where application_id = a.id and submitted_at is null;
  if waiting = 0 then
    update public.applications set status = 'submitted', submitted_at = now() where id = a.id;
  end if;
  return jsonb_build_object('ok', true, 'complete', waiting = 0, 'waiting_for', waiting);
end;
$$;

revoke all on function public.public_action_application_submit from public, anon, authenticated;
grant execute on function public.public_action_application_submit to service_role;

create or replace function public.public_action_application_withdraw(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  p public.application_people := public._application_person(p_token);
begin
  if p.role <> 'primary' then
    raise exception 'Only the person who started the application can withdraw it' using errcode = 'P0001';
  end if;
  update public.applications set status = 'withdrawn'
   where id = p.application_id and status in ('in_progress', 'submitted') and deleted_at is null;
  if not found then
    raise exception 'This application can''t be withdrawn now' using errcode = 'P0001';
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.public_action_application_withdraw from public, anon, authenticated;
grant execute on function public.public_action_application_withdraw to service_role;

-- Reserves a place for a file. public-pages then makes a signed upload URL
-- for the returned path, and the page confirms once the file is up.
create or replace function public.public_action_application_upload(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  p public.application_people := public._application_person(p_token);
  a public.applications;
  v_type text := p_data ->> 'content_type';
  v_size int;
  v_id uuid := gen_random_uuid();
  v_path text;
begin
  select * into a from public.applications where id = p.application_id and deleted_at is null;
  if a.status <> 'in_progress' or p.submitted_at is not null then
    raise exception 'This part was already sent' using errcode = 'P0001';
  end if;
  if v_type is null or v_type not in ('application/pdf', 'image/jpeg', 'image/png', 'image/heic') then
    raise exception 'Upload a PDF or a photo (JPEG, PNG or HEIC)' using errcode = 'P0001';
  end if;
  v_size := (p_data ->> 'size')::int;
  if v_size is null or v_size not between 1 and 10485760 then
    raise exception 'Files can be up to 10 MB' using errcode = 'P0001';
  end if;
  if (select count(*) from public.application_documents where person_id = p.id) >= 10 then
    raise exception 'Up to 10 files each' using errcode = 'P0001';
  end if;
  v_path := format('%s/%s/%s.%s', a.organization_id, a.id, v_id,
                   case v_type when 'application/pdf' then 'pdf' when 'image/png' then 'png'
                               when 'image/heic' then 'heic' else 'jpg' end);
  insert into public.application_documents (id, organization_id, application_id, person_id, kind, file_name, content_type, size_bytes, path)
  values (v_id, a.organization_id, a.id, p.id,
          coalesce(nullif(p_data ->> 'kind', '')::application_document_kind, 'other'),
          left(coalesce(nullif(trim(p_data ->> 'file_name'), ''), 'Document'), 200), v_type, v_size, v_path);
  return jsonb_build_object('ok', true, 'document_id', v_id, 'path', v_path);
end;
$$;

revoke all on function public.public_action_application_upload from public, anon, authenticated;
grant execute on function public.public_action_application_upload to service_role;

create or replace function public.public_action_application_confirm_upload(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  p public.application_people := public._application_person(p_token);
  d public.application_documents;
begin
  select * into d from public.application_documents
   where id = (p_data ->> 'document_id')::uuid and person_id = p.id;
  if not found then
    raise exception 'That file wasn''t found' using errcode = 'P0001';
  end if;
  if not exists (select 1 from storage.objects o where o.bucket_id = 'applications' and o.name = d.path) then
    raise exception 'The file didn''t finish uploading. Try again.' using errcode = 'P0001';
  end if;
  update public.application_documents set uploaded_at = coalesce(uploaded_at, now()) where id = d.id;
  return jsonb_build_object('ok', true, 'id', d.id, 'kind', d.kind, 'file_name', d.file_name);
end;
$$;

revoke all on function public.public_action_application_confirm_upload from public, anon, authenticated;
grant execute on function public.public_action_application_confirm_upload to service_role;

-- Removes one of this person's files before they send their part. The
-- object itself is deleted by public-pages (it returns the path).
create or replace function public.public_action_application_remove_document(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  p public.application_people := public._application_person(p_token);
  v_path text;
begin
  if p.submitted_at is not null then
    raise exception 'This part was already sent' using errcode = 'P0001';
  end if;
  delete from public.application_documents
   where id = (p_data ->> 'document_id')::uuid and person_id = p.id
  returning path into v_path;
  return jsonb_build_object('ok', true, 'removed_path', v_path);
end;
$$;

revoke all on function public.public_action_application_remove_document from public, anon, authenticated;
grant execute on function public.public_action_application_remove_document to service_role;

alter publication supabase_realtime add table public.applications;
