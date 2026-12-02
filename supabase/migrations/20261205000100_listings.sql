-- ============================================================================
--  Purrperty — Round 2 · Step 6 · Listings
-- ============================================================================
--  A listing advertises a vacant unit: words, photos, rent, when it's free.
--  Staff write it; it goes three places:
--   • the public listing page (web/pages, kind 'listing'), through a share
--     link, served by public_page_listing() as the server;
--   • a listing feed per organization, for rental sites that read feeds
--     (listing-feed Edge Function), unlocked by a feed token;
--   • a posting kit in the app (text and photos to paste where no feed is
--     taken), which needs nothing from the server.
--
--  Only what a public ad should show leaves the database: never the unit's
--  tenant history, the landlord's notes, or another unit's data. The street
--  address is shown; the unit number only if the landlord chose to.
-- ============================================================================

create type listing_status as enum ('draft', 'live', 'paused', 'leased', 'unknown');

create table public.listings (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  property_id      uuid not null references public.properties (id) on delete cascade,
  unit_id          uuid not null references public.units (id) on delete cascade,
  status           listing_status not null default 'draft',
  title            text not null check (length(trim(title)) between 3 and 120),
  description      text not null default '' check (length(description) <= 6000),
  rent             numeric(12,2) not null check (rent > 0),
  available_on     date,
  bedrooms         smallint not null default 1 check (bedrooms between 0 and 20),
  bathrooms        numeric(3,1) not null default 1 check (bathrooms >= 0),
  square_feet      integer check (square_feet is null or square_feet between 50 and 50000),
  features         text[] not null default '{}',
  utilities_included text[] not null default '{}',
  parking          text check (parking is null or length(parking) <= 200),
  pets_note        text check (pets_note is null or length(pets_note) <= 300),
  show_unit_number boolean not null default false,
  -- [{ "path": "<org>/<listing>/<file>", "caption": "…" }], in order.
  photos           jsonb not null default '[]'::jsonb check (jsonb_typeof(photos) = 'array'),
  in_feed          boolean not null default true,
  published_at     timestamptz,
  leased_at        timestamptz,
  view_count       integer not null default 0 check (view_count >= 0),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted_at       timestamptz
);

-- One open listing per unit.
create unique index listings_one_open_per_unit on public.listings (unit_id)
  where status in ('draft', 'live', 'paused') and deleted_at is null;
create index listings_org_status_idx on public.listings (organization_id, status);

create table public.listing_feeds (
  id               uuid primary key default gen_random_uuid(),
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  token_hash       text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  created_at       timestamptz not null default now(),
  revoked_at       timestamptz,
  last_read_at     timestamptz
);

do $$
declare t text;
begin
  foreach t in array array['listings', 'listing_feeds']
  loop
    execute format(
      'create trigger %I before insert on public.%I
         for each row execute function public.force_org_id_or_trusted()',
      t || '_force_org_id', t
    );
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
  end loop;
end;
$$;

create trigger listings_touch_updated_at before update on public.listings
  for each row execute function public.touch_updated_at();

-- The unit must be in the property; publishing stamps the date once.
create or replace function public.listing_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.units u where u.id = new.unit_id and u.property_id = new.property_id) then
    raise exception 'That unit isn''t in this property' using errcode = '23514';
  end if;
  if new.status = 'live' and new.published_at is null then
    new.published_at := now();
  end if;
  if new.status = 'leased' and new.leased_at is null then
    new.leased_at := now();
  end if;
  return new;
end;
$$;

create trigger listings_guard before insert or update on public.listings
  for each row execute function public.listing_guard();

create policy listings_select on public.listings
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());

create policy listings_write on public.listings
  for all to authenticated
  using (organization_id = public.current_org_id() and public.is_staff() and public.can_manage_portfolio())
  with check (organization_id = public.current_org_id() and public.is_staff() and public.can_manage_portfolio());

create policy listing_feeds_select on public.listing_feeds
  for select to authenticated
  using (organization_id = public.current_org_id() and public.is_staff());

-- ── Feed tokens (staff) ─────────────────────────────────────────────────────

create or replace function public.issue_listing_feed()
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
  if caller_org is null or not public.is_staff() or not public.can_manage_portfolio() then
    raise exception 'Only staff can make a listing feed' using errcode = '42501';
  end if;
  -- One live feed per organization: a new one replaces the old.
  update public.listing_feeds set revoked_at = now()
   where organization_id = caller_org and revoked_at is null;
  token := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  insert into public.listing_feeds (organization_id, token_hash)
  values (caller_org, encode(sha256(convert_to(token, 'UTF8')), 'hex'));
  return token;
end;
$$;

grant execute on function public.issue_listing_feed to authenticated;

-- ── What the public may see of a listing ────────────────────────────────────

create or replace function public._listing_public(l public.listings)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', l.id,
    'title', l.title,
    'description', l.description,
    'rent', l.rent,
    'available_on', l.available_on,
    'bedrooms', l.bedrooms,
    'bathrooms', l.bathrooms,
    'square_feet', l.square_feet,
    'features', to_jsonb(l.features),
    'utilities_included', to_jsonb(l.utilities_included),
    'parking', l.parking,
    'pets_note', l.pets_note,
    'photos', l.photos,
    'published_at', l.published_at,
    'address', jsonb_build_object(
      'unit', case when l.show_unit_number then u.label end,
      'line1', p.address_line1,
      'city', p.address_city,
      'province', p.address_province,
      'neighbourhood', p.neighborhood
    ),
    'landlord', o.name
  )
  from public.properties p, public.units u, public.organizations o
  where p.id = l.property_id and u.id = l.unit_id and o.id = l.organization_id;
$$;

revoke all on function public._listing_public from public, anon, authenticated;

-- A listing link opens a listing of the caller's organization.
create or replace function public.public_link_subject_listing(p_subject_id uuid, p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.listings l
                 where l.id = p_subject_id and l.organization_id = p_org and l.deleted_at is null);
$$;

revoke all on function public.public_link_subject_listing from public, anon, authenticated;

-- The public page (server only). Draft or paused listings show nothing;
-- a leased one says so without its details.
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
  return public._listing_public(l) || jsonb_build_object('status', 'live');
end;
$$;

revoke all on function public.public_page_listing from public, anon, authenticated;
grant execute on function public.public_page_listing to service_role;

-- The feed (server only): every live listing marked for the feed, for the
-- organization the token belongs to.
create or replace function public.listing_feed(p_token text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  f public.listing_feeds;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into f from public.listing_feeds
   where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') and revoked_at is null;
  if not found then return null; end if;
  update public.listing_feeds set last_read_at = now() where id = f.id;
  return jsonb_build_object(
    'organization', (select name from public.organizations where id = f.organization_id),
    'listings', coalesce((
      select jsonb_agg(public._listing_public(l) order by l.published_at desc)
      from public.listings l
      where l.organization_id = f.organization_id and l.status = 'live'
        and l.in_feed and l.deleted_at is null), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.listing_feed from public, anon, authenticated;
grant execute on function public.listing_feed to service_role;

-- ── Photos ──────────────────────────────────────────────────────────────────
--  listing-photos/<org>/<listing>/<file>. Private: the public page and the
--  feed hand out signed links.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('listing-photos', 'listing-photos', false, 10485760, array['image/jpeg', 'image/png', 'image/heic', 'image/webp'])
on conflict (id) do nothing;

create policy listing_photos_staff_read on storage.objects
  for select to authenticated
  using (bucket_id = 'listing-photos' and public.storage_path_in_org(name) and public.is_staff());

create policy listing_photos_staff_write on storage.objects
  for insert to authenticated
  with check (bucket_id = 'listing-photos' and public.storage_path_in_org(name)
              and public.is_staff() and public.can_manage_portfolio());

create policy listing_photos_staff_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'listing-photos' and public.storage_path_in_org(name)
         and public.is_staff() and public.can_manage_portfolio());

-- ── AI audit ────────────────────────────────────────────────────────────────

alter type ai_task_kind add value if not exists 'listing_description';
