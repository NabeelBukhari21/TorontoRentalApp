-- ============================================================================
--  Purrperty — Round 2 · Step 2 · Home Guide
-- ============================================================================
--  A welcome guide per building and per unit: Wi-Fi, appliances, garbage
--  day, rules, who to call. Tenants read it in their portal and ask Purr
--  questions about it; questions the guide can't answer reach the landlord,
--  who can add the answer to the guide.
--
--  Who sees what:
--  • Staff of the organization: everything, including soft-deleted rows.
--  • A tenant: their unit's entries and their building's shared entries,
--    only while they hold a CURRENT lease (active or expiring, as primary
--    tenant or roommate). A past tenant must not keep reading the Wi-Fi
--    password or the door code. (The older tenant policies show every
--    unit ever leased; that's right for history, wrong here.)
--  • Private entries (passwords, codes) follow the same rows; the flag also
--    keeps them out of anything sent to an AI provider.
-- ============================================================================

create type home_guide_section as enum (
  'welcome', 'internet', 'appliances', 'garbage', 'utilities', 'parking',
  'rules', 'emergency', 'contacts', 'move_out', 'other', 'unknown'
);

create type home_guide_question_status as enum (
  'answered', 'forwarded', 'added_to_guide', 'dismissed', 'unknown'
);

alter type ai_task_kind add value if not exists 'home_guide_answer';

-- ── Tenancy helper ──────────────────────────────────────────────────────────

create or replace function public.current_tenant_unit_ids()
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select l.unit_id
  from public.leases l
  where l.deleted_at is null
    and l.status in ('active', 'expiring')
    and public.current_tenant_id() is not null
    and (l.primary_tenant_id = public.current_tenant_id()
         or public.current_tenant_id() = any (l.tenant_ids));
$$;

comment on function public.current_tenant_unit_ids is
  'Units the caller lives in now: current leases only, roommates included.';

grant execute on function public.current_tenant_unit_ids to authenticated;

-- The buildings of those units. Security definer because the units policy
-- only shows a unit to its primary tenant, and roommates need this too.
create or replace function public.current_tenant_property_ids()
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select distinct u.property_id
  from public.units u
  where u.id in (select public.current_tenant_unit_ids());
$$;

grant execute on function public.current_tenant_property_ids to authenticated;

-- ── Entries ─────────────────────────────────────────────────────────────────

create table public.home_guide_entries (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete cascade,
  property_id     uuid not null references public.properties (id) on delete cascade,
  -- Null: shared by the whole building.
  unit_id         uuid references public.units (id) on delete cascade,
  section         home_guide_section not null default 'other',
  title           text not null check (length(trim(title)) between 1 and 120),
  body            text not null default '' check (length(body) <= 4000),
  is_private      boolean not null default false,
  position        integer not null default 0,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz
);

create index home_guide_entries_property_idx on public.home_guide_entries (property_id, unit_id) where deleted_at is null;

-- The unit must belong to the property, or a guide could leak across buildings.
create or replace function public.home_guide_unit_matches_property()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.unit_id is not null and not exists (
    select 1 from public.units u where u.id = new.unit_id and u.property_id = new.property_id
  ) then
    raise exception 'That unit isn''t in this property' using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger home_guide_entries_unit_check
  before insert or update of unit_id, property_id on public.home_guide_entries
  for each row execute function public.home_guide_unit_matches_property();

-- ── Questions ───────────────────────────────────────────────────────────────

create table public.home_guide_questions (
  id                 uuid primary key default gen_random_uuid(),
  organization_id    uuid not null references public.organizations (id) on delete cascade,
  property_id        uuid not null references public.properties (id) on delete cascade,
  unit_id            uuid references public.units (id) on delete cascade,
  tenant_id          uuid references public.tenants (id) on delete set null,
  question           text not null check (length(trim(question)) between 2 and 500),
  answered_entry_id  uuid references public.home_guide_entries (id) on delete set null,
  status             home_guide_question_status not null default 'answered',
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

create index home_guide_questions_open_idx on public.home_guide_questions (organization_id, status, created_at desc);

-- ── Stamping, timestamps, RLS ───────────────────────────────────────────────

do $$
declare t text;
begin
  foreach t in array array['home_guide_entries', 'home_guide_questions']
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

create policy home_guide_entries_select on public.home_guide_entries
  for select to authenticated
  using (
    (organization_id = public.current_org_id() and public.is_staff())
    or (
      deleted_at is null
      and (
        unit_id in (select public.current_tenant_unit_ids())
        or (unit_id is null and property_id in (select public.current_tenant_property_ids()))
      )
    )
  );

create policy home_guide_entries_write on public.home_guide_entries
  for all to authenticated
  using (organization_id = public.current_org_id() and public.is_staff() and public.can_manage_portfolio())
  with check (organization_id = public.current_org_id() and public.is_staff() and public.can_manage_portfolio());

create policy home_guide_questions_select on public.home_guide_questions
  for select to authenticated
  using (
    (organization_id = public.current_org_id() and public.is_staff())
    or (tenant_id is not null and tenant_id = public.current_tenant_id())
  );

-- Staff triage questions (forward, add to guide, dismiss). Tenants only ask,
-- through ask_home_guide() below.
create policy home_guide_questions_update on public.home_guide_questions
  for update to authenticated
  using (organization_id = public.current_org_id() and public.is_staff())
  with check (organization_id = public.current_org_id() and public.is_staff());

-- ── Asking ──────────────────────────────────────────────────────────────────
--  A tenant records a question about the unit they live in now. The
--  organization and property come from the unit, never from the caller.
--  `p_answered_entry_id` is the entry that answered it, or null when the
--  guide had no answer (then it's 'forwarded' for the landlord to see).

create or replace function public.ask_home_guide(
  p_unit_id uuid,
  p_question text,
  p_answered_entry_id uuid default null
)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  v_org uuid;
  v_property uuid;
  v_id uuid;
begin
  if v_tenant is null or p_unit_id not in (select public.current_tenant_unit_ids()) then
    raise exception 'You can only ask about the home you live in' using errcode = '42501';
  end if;
  if p_question is null or length(trim(p_question)) < 2 or length(p_question) > 500 then
    raise exception 'Ask in 2 to 500 characters' using errcode = '22023';
  end if;
  -- Light rate limit: 30 questions an hour per tenant.
  if (select count(*) from public.home_guide_questions
      where tenant_id = v_tenant and created_at > now() - interval '1 hour') >= 30 then
    raise exception 'That''s a lot of questions. Try again in a little while.' using errcode = 'P0001';
  end if;

  select u.organization_id, u.property_id into v_org, v_property from public.units u where u.id = p_unit_id;

  if p_answered_entry_id is not null and not exists (
    select 1 from public.home_guide_entries e
    where e.id = p_answered_entry_id and e.deleted_at is null and e.property_id = v_property
      and (e.unit_id is null or e.unit_id = p_unit_id)
  ) then
    p_answered_entry_id := null;
  end if;

  insert into public.home_guide_questions
    (organization_id, property_id, unit_id, tenant_id, question, answered_entry_id, status)
  values
    (v_org, v_property, p_unit_id, v_tenant, trim(p_question), p_answered_entry_id,
     (case when p_answered_entry_id is null then 'forwarded' else 'answered' end)::home_guide_question_status)
  returning id into v_id;
  return v_id;
end;
$$;

grant execute on function public.ask_home_guide to authenticated;

-- ── Context for the AI answer (server only) ─────────────────────────────────
--  What the home-guide-answer function may send to an AI provider for this
--  tenant and unit: shared and unit entries, never private ones. Security
--  definer (roommates can't read the unit row), so it checks the caller
--  itself: nothing comes back unless they live in that unit now.

create or replace function public.home_guide_ai_context(p_unit_id uuid)
returns table (entry_id uuid, section home_guide_section, title text, body text, organization_id uuid)
language sql
stable
security definer
set search_path = public
as $$
  select e.id, e.section, e.title, e.body, e.organization_id
  from public.home_guide_entries e
  join public.units u on u.id = p_unit_id
  where e.deleted_at is null
    and e.is_private = false
    and e.property_id = u.property_id
    and (e.unit_id is null or e.unit_id = p_unit_id)
    and p_unit_id in (select public.current_tenant_unit_ids())
  order by e.section, e.position, e.title;
$$;

grant execute on function public.home_guide_ai_context to authenticated;

-- ── Realtime ────────────────────────────────────────────────────────────────

alter publication supabase_realtime add table public.home_guide_entries, public.home_guide_questions;
