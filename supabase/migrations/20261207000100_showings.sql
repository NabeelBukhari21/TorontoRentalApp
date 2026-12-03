-- ============================================================================
--  Purrperty — Round 2 · Step 8 · Showings
-- ============================================================================
--  A listing gets viewing times (one-on-one or group). People book a seat
--  from the public listing page and get their own link to cancel; staff
--  can also book a lead by hand, check people in and mark no-shows.
--
--  Ontario, RTA s.26(3): a landlord may show an occupied unit to new
--  renters without written notice only when the tenancy is ending (notice
--  given or an agreement to end it), only between 8 a.m. and 8 p.m., and
--  after informing (or making a reasonable effort to inform) the tenant.
--  The database refuses a time in an occupied unit that breaks the first
--  two; the app drafts the message to the tenant for the third, and
--  records when it was sent.
-- ============================================================================

create type showing_status as enum ('open', 'cancelled', 'unknown');
create type showing_booking_status as enum ('booked', 'cancelled', 'attended', 'no_show', 'unknown');

create table public.showing_slots (
  id                    uuid primary key default gen_random_uuid(),
  organization_id       uuid not null references public.organizations (id) on delete cascade,
  listing_id            uuid not null references public.listings (id) on delete cascade,
  starts_at             timestamptz not null,
  ends_at               timestamptz not null,
  -- 1 = one-on-one; more = a group viewing (open house).
  capacity              smallint not null default 1 check (capacity between 1 and 30),
  status                showing_status not null default 'open',
  -- Shown to people who book, e.g. "Buzz 204, meet in the lobby".
  visitor_note          text check (visitor_note is null or length(visitor_note) <= 300),
  -- Stamped by the server from the unit's live lease. Not the client's say.
  occupied              boolean not null default false,
  -- Staff confirm the tenancy is ending (s.26(3)(a)). Required when occupied.
  tenancy_ending        boolean not null default false,
  tenant_informed_at    timestamptz,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  check (ends_at > starts_at and ends_at - starts_at <= interval '4 hours')
);

create index showing_slots_listing_idx on public.showing_slots (listing_id, starts_at);
create index showing_slots_org_idx on public.showing_slots (organization_id, starts_at);

create table public.showing_bookings (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  slot_id          uuid not null references public.showing_slots (id) on delete cascade,
  lead_id          uuid references public.leads (id) on delete set null,
  name             text not null check (length(trim(name)) between 1 and 120),
  email            text check (email is null or email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  phone            text check (phone is null or phone ~ '^\+?[0-9 ().-]{7,20}$'),
  status           showing_booking_status not null default 'booked',
  checked_in_at    timestamptz,
  reminded_at      timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create index showing_bookings_slot_idx on public.showing_bookings (slot_id);
create index showing_bookings_lead_idx on public.showing_bookings (lead_id);

-- ── Guards ──────────────────────────────────────────────────────────────────

create or replace function public.showing_slot_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  l public.listings;
  local_start timestamp;
  local_end timestamp;
begin
  select * into l from public.listings where id = new.listing_id;
  if not found or l.organization_id <> new.organization_id then
    raise exception 'That listing isn''t yours' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' and not l.status in ('draft', 'live', 'paused') then
    raise exception 'This listing is closed' using errcode = 'P0001';
  end if;

  new.occupied := exists (
    select 1 from public.leases
    where unit_id = l.unit_id and status in ('active', 'expiring') and deleted_at is null);

  if new.status = 'open' and new.occupied
     and (tg_op = 'INSERT' or new.starts_at is distinct from old.starts_at or new.ends_at is distinct from old.ends_at
          or new.tenancy_ending is distinct from old.tenancy_ending) then
    if not new.tenancy_ending then
      raise exception 'Someone lives here. Showing it to new renters is allowed only once the tenancy is ending (RTA s.26(3)).'
        using errcode = 'P0001';
    end if;
    local_start := new.starts_at at time zone 'America/Toronto';
    local_end := new.ends_at at time zone 'America/Toronto';
    if local_start::date <> local_end::date
       or local_start::time < time '08:00' or local_end::time > time '20:00' then
      raise exception 'In a home someone lives in, showings have to be between 8 a.m. and 8 p.m. (RTA s.26(3)).'
        using errcode = 'P0001';
    end if;
  end if;

  -- Shrinking below the people already booked would strand them.
  if tg_op = 'UPDATE' and new.capacity < old.capacity and new.capacity <
     (select count(*) from public.showing_bookings where slot_id = new.id and status = 'booked') then
    raise exception 'More people are booked than that' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create trigger showing_slots_force_org_id before insert on public.showing_slots
  for each row execute function public.force_org_id_or_trusted();
create trigger showing_slots_guard before insert or update on public.showing_slots
  for each row execute function public.showing_slot_guard();
create trigger showing_slots_touch_updated_at before update on public.showing_slots
  for each row execute function public.touch_updated_at();

-- A cancelled time cancels its bookings.
create or replace function public.showing_slot_cancelled()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status = 'cancelled' and old.status <> 'cancelled' then
    update public.showing_bookings set status = 'cancelled' where slot_id = new.id and status = 'booked';
  end if;
  return null;
end;
$$;

create trigger showing_slots_cancelled after update on public.showing_slots
  for each row execute function public.showing_slot_cancelled();

create or replace function public.showing_booking_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.showing_slots;
  taken integer;
begin
  select * into s from public.showing_slots where id = new.slot_id for update;
  if not found or s.organization_id <> new.organization_id then
    raise exception 'That time isn''t yours' using errcode = '42501';
  end if;
  if new.lead_id is not null and not exists (
       select 1 from public.leads where id = new.lead_id and organization_id = new.organization_id) then
    raise exception 'That person isn''t yours' using errcode = '42501';
  end if;
  if new.status = 'booked' and (tg_op = 'INSERT' or old.status <> 'booked') then
    if s.status <> 'open' then
      raise exception 'That time was cancelled' using errcode = 'P0001';
    end if;
    select count(*) into taken from public.showing_bookings
     where slot_id = s.id and status = 'booked' and id <> new.id;
    if taken >= s.capacity then
      raise exception 'That time is full' using errcode = 'P0001';
    end if;
  end if;
  if new.status = 'attended' and new.checked_in_at is null then
    new.checked_in_at := now();
  end if;
  if new.status <> 'attended' then
    new.checked_in_at := null;
  end if;
  return new;
end;
$$;

create trigger showing_bookings_force_org_id before insert on public.showing_bookings
  for each row execute function public.force_org_id_or_trusted();
create trigger showing_bookings_guard before insert or update on public.showing_bookings
  for each row execute function public.showing_booking_guard();
create trigger showing_bookings_touch_updated_at before update on public.showing_bookings
  for each row execute function public.touch_updated_at();

-- Booking a viewing moves a new lead along.
create or replace function public.showing_booking_lead_status()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.lead_id is not null and new.status = 'booked' then
    update public.leads set status = 'showing'
     where id = new.lead_id and status in ('new', 'contacted');
  end if;
  return null;
end;
$$;

create trigger showing_bookings_lead_status after insert on public.showing_bookings
  for each row execute function public.showing_booking_lead_status();

-- ── Access ──────────────────────────────────────────────────────────────────

alter table public.showing_slots enable row level security;
alter table public.showing_slots force row level security;
alter table public.showing_bookings enable row level security;
alter table public.showing_bookings force row level security;

create policy showing_slots_staff on public.showing_slots
  for all to authenticated
  using (organization_id = public.current_org_id() and public.is_staff())
  with check (organization_id = public.current_org_id() and public.is_staff());

-- The tenant who lives there sees when people are coming (not who).
-- Security definer: tenants can't read listings themselves.
create or replace function public.lives_in_listing_unit(p_listing_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.current_tenant_id() is not null and exists (
    select 1 from public.listings l
    join public.leases le on le.unit_id = l.unit_id
    where l.id = p_listing_id and le.status in ('active', 'expiring') and le.deleted_at is null
      and public.current_tenant_id() = any (le.tenant_ids || le.primary_tenant_id));
$$;

revoke all on function public.lives_in_listing_unit from public, anon;
grant execute on function public.lives_in_listing_unit to authenticated;

create policy showing_slots_tenant on public.showing_slots
  for select to authenticated
  using (occupied and status = 'open' and public.lives_in_listing_unit(listing_id));

create policy showing_bookings_staff on public.showing_bookings
  for all to authenticated
  using (organization_id = public.current_org_id() and public.is_staff())
  with check (organization_id = public.current_org_id() and public.is_staff());

-- ── Public: open times on the listing page ──────────────────────────────────

create or replace function public._listing_open_showings(p_listing_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', s.id, 'starts_at', s.starts_at, 'ends_at', s.ends_at,
           'group', s.capacity > 1,
           'seats_left', s.capacity - (select count(*) from public.showing_bookings b
                                       where b.slot_id = s.id and b.status = 'booked'))
           order by s.starts_at), '[]'::jsonb)
  from public.showing_slots s
  where s.listing_id = p_listing_id and s.status = 'open'
    and s.starts_at > now() + interval '1 hour' and s.starts_at < now() + interval '30 days'
    and s.capacity > (select count(*) from public.showing_bookings b
                      where b.slot_id = s.id and b.status = 'booked');
$$;

revoke all on function public._listing_open_showings from public, anon, authenticated;

-- Same page as step 6, plus the open viewing times.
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
    || jsonb_build_object('status', 'live', 'showings', public._listing_open_showings(l.id));
end;
$$;

revoke all on function public.public_page_listing from public, anon, authenticated;
grant execute on function public.public_page_listing to service_role;

-- A showing link opens one booking.
create or replace function public.public_link_subject_showing(p_subject_id uuid, p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.showing_bookings b
                 where b.id = p_subject_id and b.organization_id = p_org);
$$;

revoke all on function public.public_link_subject_showing from public, anon, authenticated;

-- ── Public: book a time (server only) ───────────────────────────────────────

create or replace function public.public_action_listing_book(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  lk public.public_links := public._public_link(p_token, 'listing');
  l public.listings;
  s public.showing_slots;
  v_name text := trim(coalesce(p_data ->> 'name', ''));
  v_email text := nullif(lower(trim(coalesce(p_data ->> 'email', ''))), '');
  v_phone text := nullif(trim(coalesce(p_data ->> 'phone', '')), '');
  v_slot uuid;
  v_lead uuid;
  v_booking uuid;
  v_existing public.showing_bookings;
  v_manage text;
begin
  if lk.id is null then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  select * into l from public.listings where id = lk.subject_id and deleted_at is null;
  if not found or l.status <> 'live' then
    raise exception 'This home isn''t taking bookings right now' using errcode = 'P0001';
  end if;
  if coalesce(p_data ->> 'website', '') <> '' then
    return jsonb_build_object('ok', true);
  end if;
  begin
    v_slot := (p_data ->> 'slot_id')::uuid;
  exception when others then
    raise exception 'Pick a time' using errcode = 'P0001';
  end;
  select * into s from public.showing_slots where id = v_slot and listing_id = l.id for update;
  if not found or s.status <> 'open' or s.starts_at <= now() + interval '1 hour' then
    raise exception 'That time isn''t available any more. Pick another.' using errcode = 'P0001';
  end if;
  if length(v_name) not between 1 and 120 then
    raise exception 'Add your name' using errcode = 'P0001';
  end if;
  if v_email is null and v_phone is null then
    raise exception 'Add an email or phone number so they can reach you' using errcode = 'P0001';
  end if;
  if v_email is not null and v_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'That email doesn''t look right' using errcode = 'P0001';
  end if;
  if v_phone is not null and v_phone !~ '^\+?[0-9 ().-]{7,20}$' then
    raise exception 'That phone number doesn''t look right' using errcode = 'P0001';
  end if;
  if (p_data ->> 'consent')::boolean is not true then
    raise exception 'Agree to share your contact details with the landlord first' using errcode = 'P0001';
  end if;
  if (select count(*) from public.showing_bookings b join public.showing_slots x on x.id = b.slot_id
      where x.listing_id = l.id and b.created_at > now() - interval '1 hour') >= 60 then
    raise exception 'Lots of people are booking right now. Try again in a little while.' using errcode = 'P0001';
  end if;

  -- Already booked for this home? Keep that one; one upcoming visit each.
  select b.* into v_existing from public.showing_bookings b join public.showing_slots x on x.id = b.slot_id
   where x.listing_id = l.id and b.status = 'booked' and x.starts_at > now()
     and ((v_email is not null and lower(b.email) = v_email) or (v_phone is not null and b.phone = v_phone))
   limit 1;
  if found then
    raise exception 'You already have a viewing booked for this home. Use the link from that booking to change it.'
      using errcode = 'P0001';
  end if;

  if s.capacity <= (select count(*) from public.showing_bookings where slot_id = s.id and status = 'booked') then
    raise exception 'That time just filled up. Pick another.' using errcode = 'P0001';
  end if;

  -- Join their inquiry if they sent one, so the landlord sees one person.
  select id into v_lead from public.leads
   where listing_id = l.id and deleted_at is null
     and ((v_email is not null and lower(email) = v_email) or (v_phone is not null and phone = v_phone))
   order by created_at desc limit 1;
  if v_lead is null then
    insert into public.leads (organization_id, listing_id, source, name, email, phone, consent_at)
    values (l.organization_id, l.id, 'listing_page', v_name, v_email, v_phone, now())
    returning id into v_lead;
  end if;

  insert into public.showing_bookings (organization_id, slot_id, lead_id, name, email, phone)
  values (l.organization_id, s.id, v_lead, v_name, v_email, v_phone)
  returning id into v_booking;

  v_manage := public.issue_public_link_server('showing', v_booking, l.organization_id,
                                              greatest(s.ends_at - now() + interval '1 day', interval '1 day'));
  return jsonb_build_object('ok', true, 'starts_at', s.starts_at, 'ends_at', s.ends_at, 'manage_token', v_manage);
end;
$$;

revoke all on function public.public_action_listing_book from public, anon, authenticated;
grant execute on function public.public_action_listing_book to service_role;

-- ── Public: one booking, and cancelling it (server only) ────────────────────

create or replace function public.public_page_showing(p_token text, p_data jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  lk public.public_links := public._public_link(p_token, 'showing');
  b public.showing_bookings;
  s public.showing_slots;
  l public.listings;
begin
  if lk.id is null then return null; end if;
  select * into b from public.showing_bookings where id = lk.subject_id;
  if not found then return null; end if;
  select * into s from public.showing_slots where id = b.slot_id;
  select * into l from public.listings where id = s.listing_id;
  return jsonb_build_object(
    'name', b.name,
    'status', b.status,
    'starts_at', s.starts_at,
    'ends_at', s.ends_at,
    'group', s.capacity > 1,
    'visitor_note', s.visitor_note,
    'listing', public._listing_public(l) - 'description' - 'photos' - 'features' - 'utilities_included',
    'can_cancel', b.status = 'booked' and s.starts_at > now()
  );
end;
$$;

revoke all on function public.public_page_showing from public, anon, authenticated;
grant execute on function public.public_page_showing to service_role;

create or replace function public.public_action_showing_cancel(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  lk public.public_links := public._public_link(p_token, 'showing');
  b public.showing_bookings;
begin
  if lk.id is null then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  select * into b from public.showing_bookings where id = lk.subject_id for update;
  if not found then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  if b.status = 'cancelled' then
    return jsonb_build_object('ok', true);
  end if;
  if b.status <> 'booked' or (select starts_at from public.showing_slots where id = b.slot_id) <= now() then
    raise exception 'This viewing has already happened' using errcode = 'P0001';
  end if;
  update public.showing_bookings set status = 'cancelled' where id = b.id;
  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.public_action_showing_cancel from public, anon, authenticated;
grant execute on function public.public_action_showing_cancel to service_role;

-- ── Reminders (showing-reminders Edge Function) ─────────────────────────────
--  One email per booking, the day before (within 24 hours of the start).

create or replace function public.due_showing_reminders()
returns table (booking_id uuid, organization_id uuid, name text, email text,
               starts_at timestamptz, ends_at timestamptz, title text, place text,
               visitor_note text, organization text)
language sql
stable
security definer
set search_path = public
as $$
  select b.id, b.organization_id, b.name, b.email, s.starts_at, s.ends_at, l.title,
         concat_ws(', ', case when l.show_unit_number then 'Unit ' || u.label end, p.address_line1, p.address_city),
         s.visitor_note, o.name
  from public.showing_bookings b
  join public.showing_slots s on s.id = b.slot_id
  join public.listings l on l.id = s.listing_id
  join public.units u on u.id = l.unit_id
  join public.properties p on p.id = l.property_id
  join public.organizations o on o.id = b.organization_id
  where b.status = 'booked' and b.email is not null and b.reminded_at is null
    and s.status = 'open' and s.starts_at > now() + interval '1 hour' and s.starts_at <= now() + interval '24 hours';
$$;

revoke all on function public.due_showing_reminders from public, anon, authenticated;
grant execute on function public.due_showing_reminders to service_role;

create or replace function public.record_showing_reminder(p_booking_id uuid)
returns void
language sql
volatile
security definer
set search_path = public
as $$
  update public.showing_bookings set reminded_at = now() where id = p_booking_id;
$$;

revoke all on function public.record_showing_reminder from public, anon, authenticated;
grant execute on function public.record_showing_reminder to service_role;

alter publication supabase_realtime add table public.showing_slots, public.showing_bookings;
