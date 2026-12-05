-- ============================================================================
--  Purrperty — Round 2, step 17: team and guests
-- ============================================================================
--  • Roles scoped to properties: an owner or admin can limit a teammate
--    (property manager, maintenance coordinator, viewer) to some
--    properties. RESTRICTIVE policies on every table with a property_id
--    (and properties itself) AND that limit onto the existing rules, so
--    nothing else has to change. No rows means every property, as before.
--  • Seats by plan: 2 on Free, 10 on Premium. Members plus open invites
--    count; invite_member refuses past the limit.
--  • Guest inspector (Premium): a one-time public link (kind 'inspection')
--    lets someone outside the team fill in a condition report. Submitting
--    saves the findings for the team to review and sign, and turns the
--    link off.
--  • Activity log: activities are already readable by staff; the app
--    lists them.
-- ============================================================================

-- ── Property scopes ─────────────────────────────────────────────────────────

create table public.member_property_scopes (
  organization_id  uuid not null references public.organizations (id) on delete cascade,
  user_id          uuid not null references public.users (id) on delete cascade,
  property_id      uuid not null references public.properties (id) on delete cascade,
  created_at       timestamptz not null default now(),
  primary key (user_id, property_id)
);
alter table public.member_property_scopes enable row level security;
alter table public.member_property_scopes force row level security;
create policy member_property_scopes_select on public.member_property_scopes
  for select to authenticated
  using (organization_id = public.current_org_id() and (public.is_org_admin() or user_id = auth.uid()));

-- True when the caller may see this property: not staff (tenants, vendors
-- and anon are governed by the other rules), an owner or admin, a teammate
-- with no limit, or a teammate whose limit includes it. A row with no
-- property (org-wide) is only for teammates without a limit.
create or replace function public.property_in_scope(p_property uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select case
    when auth.uid() is null or not public.is_staff() or public.is_org_admin() then true
    when not exists (select 1 from public.member_property_scopes s where s.user_id = auth.uid()) then true
    when p_property is null then false
    else exists (select 1 from public.member_property_scopes s where s.user_id = auth.uid() and s.property_id = p_property)
  end;
$$;
grant execute on function public.property_in_scope to authenticated, anon;

do $$
declare t text;
begin
  execute 'create policy properties_property_scope on public.properties as restrictive for all to authenticated
             using (public.property_in_scope(id)) with check (public.property_in_scope(id))';
  for t in
    select c.table_name from information_schema.columns c
      join information_schema.tables tb on tb.table_schema = c.table_schema and tb.table_name = c.table_name
     where c.table_schema = 'public' and c.column_name = 'property_id' and tb.table_type = 'BASE TABLE'
       and c.table_name not in ('member_property_scopes')
  loop
    execute format('create policy %I on public.%I as restrictive for all to authenticated
                      using (public.property_in_scope(property_id)) with check (public.property_in_scope(property_id))',
                   t || '_property_scope', t);
  end loop;
end $$;

-- Owners and admins set a teammate's properties. Empty means all.
create or replace function public.set_member_scope(p_user_id uuid, p_property_ids uuid[])
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_org uuid := public.current_org_id();
  v_role user_role;
begin
  if not public.is_org_admin() then
    raise exception 'Only an owner or admin can change access' using errcode = '42501';
  end if;
  select role into v_role from public.users where id = p_user_id and organization_id = v_org and deleted_at is null;
  if not found then
    raise exception 'That person isn''t on your team' using errcode = '42501';
  end if;
  if v_role in ('owner', 'admin') then
    raise exception 'Owners and admins always see every property' using errcode = 'P0001';
  end if;
  if exists (select 1 from unnest(coalesce(p_property_ids, '{}')) p(id)
              where not exists (select 1 from public.properties pr where pr.id = p.id and pr.organization_id = v_org)) then
    raise exception 'Those properties aren''t all yours' using errcode = '42501';
  end if;
  delete from public.member_property_scopes where user_id = p_user_id;
  insert into public.member_property_scopes (organization_id, user_id, property_id)
  select v_org, p_user_id, id from unnest(coalesce(p_property_ids, '{}')) as p(id)
  on conflict do nothing;
  insert into public.activities (organization_id, actor_user_id, verb, subject_type, subject_id, summary)
  values (v_org, auth.uid(), 'updated', 'user', p_user_id,
          case when coalesce(array_length(p_property_ids, 1), 0) = 0 then 'Gave access to every property'
               else 'Limited access to ' || array_length(p_property_ids, 1) || ' properties' end);
end;
$$;
revoke all on function public.set_member_scope from public, anon;
grant execute on function public.set_member_scope to authenticated;

-- ── Seats ───────────────────────────────────────────────────────────────────

create or replace function public.org_seat_limit(p_org uuid)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select case when public.org_has_premium(p_org) then 10 else 2 end;
$$;
revoke all on function public.org_seat_limit from public, anon, authenticated;

-- Members (not suspended or removed) plus open invites for new people.
create or replace function public.org_seats_used(p_org uuid)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select (select count(*) from public.users u
           where u.organization_id = p_org and u.deleted_at is null and u.status in ('active', 'invited'))::int
       + (select count(*) from public.organization_invites i
           where i.organization_id = p_org and i.accepted_at is null and i.expires_at > now()
             and not exists (select 1 from public.users u where u.organization_id = p_org and lower(u.email) = i.email))::int;
$$;
revoke all on function public.org_seats_used from public, anon, authenticated;

create or replace function public.current_seats()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.current_org_id() is null or not public.is_staff() then null else jsonb_build_object(
    'used', public.org_seats_used(public.current_org_id()),
    'limit', public.org_seat_limit(public.current_org_id()),
    'premium', public.org_has_premium(public.current_org_id())) end;
$$;
revoke all on function public.current_seats from public, anon;
grant execute on function public.current_seats to authenticated;

-- invite_member, now with the seat limit (re-inviting someone is free).
create or replace function public.invite_member(p_email text, p_role user_role default 'property_manager')
returns public.organization_invites
language plpgsql
security definer
set search_path = public
as $$
declare
  row_out public.organization_invites;
  v_org uuid := public.current_org_id();
  v_email text := lower(trim(p_email));
begin
  if not public.is_org_admin() then
    raise exception 'Only an owner or admin may invite' using errcode = '42501';
  end if;
  if p_role = 'owner' then
    raise exception 'Ownership is transferred, not invited' using errcode = '42501';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Check the email address' using errcode = '22023';
  end if;
  if not exists (select 1 from public.organization_invites where organization_id = v_org and email = v_email and accepted_at is null and expires_at > now())
     and not exists (select 1 from public.users where organization_id = v_org and lower(email) = v_email and deleted_at is null)
     and public.org_seats_used(v_org) >= public.org_seat_limit(v_org) then
    raise exception 'Your plan''s seats are full' using errcode = 'P0001', hint = 'seat_limit';
  end if;

  insert into public.organization_invites (organization_id, email, role, invited_by)
  values (v_org, v_email, p_role, auth.uid())
  on conflict (organization_id, email)
    do update set role = excluded.role, expires_at = now() + interval '14 days'
  returning * into row_out;

  insert into public.activities (organization_id, actor_user_id, verb, subject_type, summary)
  values (v_org, auth.uid(), 'invited', 'user', 'Invited ' || v_email);
  return row_out;
end;
$$;
grant execute on function public.invite_member to authenticated;

-- ── Guest inspector (Premium) ───────────────────────────────────────────────

alter table public.inspections
  add column guest_inspector_name text check (guest_inspector_name is null or length(trim(guest_inspector_name)) between 1 and 120),
  add column guest_submitted_at timestamptz;

-- An inspection link opens an open (not signed) report of a Premium org.
create or replace function public.public_link_subject_inspection(p_subject_id uuid, p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.org_has_premium(p_org) and exists (
    select 1 from public.inspections i
     where i.id = p_subject_id and i.organization_id = p_org and i.deleted_at is null
       and i.status in ('scheduled', 'in_progress') and i.tenant_signed_at is null and i.staff_signed_at is null);
$$;
revoke all on function public.public_link_subject_inspection from public, anon, authenticated;

-- What the inspector sees: the place, the kind, and what's there so far
-- (or the move-in report's rooms and items, for a move-out).
create or replace function public.public_page_inspection(p_token text, p_data jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  lk public.public_links := public._public_link(p_token, 'inspection');
  i public.inspections;
  v_rows jsonb;
begin
  if lk.id is null then return null; end if;
  select * into i from public.inspections where id = lk.subject_id and deleted_at is null;
  if not found or not public.public_link_subject_inspection(i.id, i.organization_id) then return null; end if;
  v_rows := case when jsonb_array_length(i.findings) > 0 then i.findings
                 else coalesce((select findings from public.inspections where id = i.compared_to_id), '[]'::jsonb) end;
  return jsonb_build_object(
    'kind', i.kind,
    'property', (select name from public.properties where id = i.property_id),
    'unit', (select label from public.units where id = i.unit_id),
    'scheduled_for', i.scheduled_for,
    'organization', (select name from public.organizations where id = i.organization_id),
    'rows', (select coalesce(jsonb_agg(jsonb_build_object(
                'room', coalesce(f->>'room', f->>'area'), 'item', f->>'item',
                'severity', case when jsonb_array_length(i.findings) > 0 then f->>'severity' else 'ok' end,
                'notes', case when jsonb_array_length(i.findings) > 0 then f->>'notes' end)), '[]'::jsonb)
             from jsonb_array_elements(v_rows) f));
end;
$$;
revoke all on function public.public_page_inspection from public, anon, authenticated;
grant execute on function public.public_page_inspection to service_role;

-- The inspector submits once: findings for the team to review and sign.
create or replace function public.public_action_inspection_submit(p_token text, p_data jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  lk public.public_links := public._public_link(p_token, 'inspection');
  i public.inspections;
  v_name text := trim(coalesce(p_data->>'inspector_name', ''));
  v_rows jsonb := coalesce(p_data->'findings', '[]'::jsonb);
  v_findings jsonb;
begin
  if lk.id is null then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  select * into i from public.inspections where id = lk.subject_id and deleted_at is null for update;
  if not found or not public.public_link_subject_inspection(i.id, i.organization_id) then
    raise exception 'This link has expired or was turned off' using errcode = 'P0001';
  end if;
  if length(v_name) not between 1 and 120 then
    raise exception 'Add your name' using errcode = 'P0001';
  end if;
  if jsonb_typeof(v_rows) <> 'array' or jsonb_array_length(v_rows) not between 1 and 200 then
    raise exception 'Add at least one room or item' using errcode = 'P0001';
  end if;
  if exists (select 1 from jsonb_array_elements(v_rows) f
              where length(trim(coalesce(f->>'room', ''))) not between 1 and 80
                 or length(coalesce(f->>'item', '')) > 80
                 or length(coalesce(f->>'notes', '')) > 1000
                 or coalesce(f->>'severity', 'ok') not in ('ok', 'minor', 'major', 'hazard')) then
    raise exception 'Check each row: a room, a condition, and short notes' using errcode = 'P0001';
  end if;
  select jsonb_agg(jsonb_build_object(
           'id', gen_random_uuid(),
           'area', trim(f->>'room') || coalesce(' — ' || nullif(trim(f->>'item'), ''), ''),
           'room', trim(f->>'room'), 'item', nullif(trim(f->>'item'), ''),
           'severity', coalesce(f->>'severity', 'ok'), 'notes', nullif(trim(f->>'notes'), ''), 'photos', '[]'::jsonb))
    into v_findings from jsonb_array_elements(v_rows) f;
  update public.inspections
     set findings = v_findings, summary = nullif(left(trim(coalesce(p_data->>'summary', '')), 4000), ''),
         status = 'in_progress', guest_inspector_name = v_name, guest_submitted_at = now()
   where id = i.id;
  update public.public_links set revoked_at = now() where id = lk.id;
  perform public.emit_to_staff(i.organization_id, 'inspection', 'normal', 'Inspection report in',
    v_name || ' finished the ' || replace(i.kind::text, '_', '-') || ' report. Review and sign it.',
    'inspection', i.id);
  insert into public.activities (organization_id, verb, subject_type, subject_id, summary, is_system_generated)
  values (i.organization_id, 'completed', 'inspection', i.id, v_name || ' (guest inspector) submitted a report', true);
  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.public_action_inspection_submit from public, anon, authenticated;
grant execute on function public.public_action_inspection_submit to service_role;
