-- ============================================================================
--  Purrperty — Round 2 · Step 7 · Leads and pre-screening
-- ============================================================================
--  Everyone who asks about a listing becomes a lead in one inbox: from the
--  public listing page, a listing phone number (texts and calls, through
--  the telephony-webhook Edge Function), or added by hand.
--
--  The pre-screen is the same for everyone and asks only lawful things:
--  move-in date, how many people, pets, smoking, and (optional) an income
--  range. Nothing about age, family, children, origin, religion, disability
--  or source of income. Purrperty compares answers with the landlord's own
--  stated needs and never ranks or scores people.
-- ============================================================================

create type lead_source as enum ('listing_page', 'phone', 'sms', 'feed', 'manual', 'unknown');
create type lead_status as enum ('new', 'contacted', 'showing', 'applied', 'not_a_fit', 'closed', 'unknown');

create table public.leads (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  listing_id       uuid references public.listings (id) on delete set null,
  source           lead_source not null default 'manual',
  status           lead_status not null default 'new',
  name             text not null check (length(trim(name)) between 1 and 120),
  email            text check (email is null or email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  phone            text check (phone is null or phone ~ '^\+?[0-9 ().-]{7,20}$'),
  message          text check (message is null or length(message) <= 2000),
  -- Pre-screen answers. Only these keys are ever stored.
  move_in_on       date,
  occupants        smallint check (occupants is null or occupants between 1 and 20),
  has_pets         boolean,
  pets_detail      text check (pets_detail is null or length(pets_detail) <= 200),
  smokes           boolean,
  income_range     text check (income_range is null or income_range in ('under_3k', '3k_5k', '5k_8k', 'over_8k', 'prefer_not')),
  consent_at       timestamptz,
  status_note      text check (status_note is null or length(status_note) <= 500),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted_at       timestamptz
);

create index leads_org_created_idx on public.leads (organization_id, created_at desc) where deleted_at is null;
create index leads_listing_idx on public.leads (listing_id);

create trigger leads_force_org_id before insert on public.leads
  for each row execute function public.force_org_id_or_trusted();
create trigger leads_touch_updated_at before update on public.leads
  for each row execute function public.touch_updated_at();
alter table public.leads enable row level security;
alter table public.leads force row level security;

create policy leads_select on public.leads
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());

create policy leads_write on public.leads
  for all to authenticated
  using (organization_id = public.current_org_id() and public.is_staff())
  with check (organization_id = public.current_org_id() and public.is_staff());

-- What the landlord needs, stated once per listing, shown next to answers.
alter table public.listings
  add column needs_move_in_by date,
  add column allows_smoking boolean not null default false,
  add column max_occupants smallint check (max_occupants is null or max_occupants between 1 and 20);

comment on column public.listings.max_occupants is
  'From fire and building code occupancy limits for the unit, not a preference about families.';

-- ── Asking from the public page (server only) ───────────────────────────────

create or replace function public.public_action_listing_inquire(p_token text, p_data jsonb)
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
  v_email text := nullif(trim(coalesce(p_data ->> 'email', '')), '');
  v_phone text := nullif(trim(coalesce(p_data ->> 'phone', '')), '');
begin
  if lk.id is null then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  select * into l from public.listings where id = lk.subject_id and deleted_at is null;
  if not found or l.status <> 'live' then
    raise exception 'This home isn''t taking inquiries right now' using errcode = 'P0001';
  end if;
  -- A hidden field people never fill: bots do.
  if coalesce(p_data ->> 'website', '') <> '' then
    return jsonb_build_object('ok', true);
  end if;
  if length(v_name) not between 1 and 120 then
    raise exception 'Add your name' using errcode = 'P0001';
  end if;
  if v_email is null and v_phone is null then
    raise exception 'Add an email or phone number so they can reply' using errcode = 'P0001';
  end if;
  if v_email is not null and v_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'That email doesn''t look right' using errcode = 'P0001';
  end if;
  if v_phone is not null and v_phone !~ '^\+?[0-9 ().-]{7,20}$' then
    raise exception 'That phone number doesn''t look right' using errcode = 'P0001';
  end if;
  if (p_data ->> 'consent')::boolean is not true then
    raise exception 'Agree to share your answers with the landlord first' using errcode = 'P0001';
  end if;
  -- Limits: 60 inquiries an hour per listing; one per contact per day.
  if (select count(*) from public.leads where listing_id = l.id and created_at > now() - interval '1 hour') >= 60 then
    raise exception 'Lots of people are asking right now. Try again in a little while.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.leads where listing_id = l.id and created_at > now() - interval '1 day'
             and ((v_email is not null and lower(email) = lower(v_email)) or (v_phone is not null and phone = v_phone))) then
    return jsonb_build_object('ok', true, 'duplicate', true);
  end if;

  insert into public.leads (organization_id, listing_id, source, name, email, phone, message,
                            move_in_on, occupants, has_pets, pets_detail, smokes, income_range, consent_at)
  values (l.organization_id, l.id, 'listing_page', v_name, v_email, v_phone,
          left(nullif(trim(coalesce(p_data ->> 'message', '')), ''), 2000),
          (p_data ->> 'move_in_on')::date,
          (p_data ->> 'occupants')::smallint,
          (p_data ->> 'has_pets')::boolean,
          left(nullif(trim(coalesce(p_data ->> 'pets_detail', '')), ''), 200),
          (p_data ->> 'smokes')::boolean,
          nullif(p_data ->> 'income_range', ''),
          now());
  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.public_action_listing_inquire from public, anon, authenticated;
grant execute on function public.public_action_listing_inquire to service_role;

-- ── Listing phone numbers (Premium) ─────────────────────────────────────────
--  A number per listing, from the telephony provider. Calls and texts to it
--  become leads; the landlord's own number stays private.

create table public.listing_phone_numbers (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  listing_id       uuid references public.listings (id) on delete set null,
  e164             text not null unique check (e164 ~ '^\+[1-9][0-9]{6,14}$'),
  provider_sid     text,
  forward_to       text check (forward_to is null or forward_to ~ '^\+[1-9][0-9]{6,14}$'),
  created_at       timestamptz not null default now(),
  released_at      timestamptz
);

create trigger listing_phone_numbers_force_org_id before insert on public.listing_phone_numbers
  for each row execute function public.force_org_id_or_trusted();
alter table public.listing_phone_numbers enable row level security;
alter table public.listing_phone_numbers force row level security;

create policy listing_phone_numbers_select on public.listing_phone_numbers
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());

-- Called by telephony-webhook after it verified the provider's signature.
create or replace function public.record_phone_lead(
  p_to text, p_from text, p_kind lead_source, p_body text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  n public.listing_phone_numbers;
begin
  select * into n from public.listing_phone_numbers where e164 = p_to and released_at is null;
  if not found then return null; end if;
  -- One lead per caller per listing per day; later texts add to the message.
  update public.leads
     set message = left(coalesce(message || E'\n', '') || coalesce(p_body, ''), 2000), updated_at = now()
   where listing_id is not distinct from n.listing_id and phone = p_from and created_at > now() - interval '1 day';
  if not found then
    insert into public.leads (organization_id, listing_id, source, name, phone, message)
    values (n.organization_id, n.listing_id, p_kind, 'Caller ' || right(p_from, 4), p_from, left(p_body, 2000));
  end if;
  return jsonb_build_object('forward_to', n.forward_to,
                            'listing_title', (select title from public.listings where id = n.listing_id));
end;
$$;

revoke all on function public.record_phone_lead from public, anon, authenticated;
grant execute on function public.record_phone_lead to service_role;

alter publication supabase_realtime add table public.leads;
