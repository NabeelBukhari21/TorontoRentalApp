--  Purrperty — Live data, part 3: maintenance, shared by staff, tenants and
--  vendors.
--
--  Every change goes through one function that decides who is asking
--  (_request_actor) and what they may do: staff run the job, the tenant who
--  reported it can comment, the assigned vendor can accept, decline, book a
--  visit, add notes and mark it done. Each change leaves a row in
--  maintenance_updates, which is the job's timeline and comment thread,
--  with the author's name stored so every role can read it.
--
--  The broad "vendor may update their job" policy goes: it allowed any
--  column (cost, priority, title). Vendors now act only through functions.

alter table public.maintenance_requests
  add column if not exists access_permission boolean,
  add column if not exists access_window text check (access_window is null or length(access_window) <= 40);
alter table public.maintenance_updates
  add column if not exists author_name text;

drop policy if exists requests_update_vendor on public.maintenance_requests;

-- Fix: force_org_id stamps the caller's organization on every insert and
-- refuses callers without one, so a tenant's repair request or a tenant's
-- or vendor's comment could never be written. These two tables move to
-- force_org_id_or_trusted (20261201000100), which is not security definer:
-- it trusts an organization only when the real caller is a server role,
-- i.e. inside the functions below; app writes are still stamped.
drop trigger if exists maintenance_requests_force_org_id on public.maintenance_requests;
drop trigger if exists maintenance_updates_force_org_id on public.maintenance_updates;
create trigger maintenance_requests_force_org_id before insert on public.maintenance_requests
  for each row execute function public.force_org_id_or_trusted();
create trigger maintenance_updates_force_org_id before insert on public.maintenance_updates
  for each row execute function public.force_org_id_or_trusted();

-- Who is asking about a request: 'staff', 'tenant', 'vendor', or null.
create or replace function public._request_actor(p_request uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when r.organization_id = public.current_org_id() and public.can_manage_maintenance()
         and public.property_in_scope(r.property_id) then 'staff'
    when r.assigned_vendor_id is not null and r.assigned_vendor_id = public.current_vendor_id() then 'vendor'
    when r.tenant_id is not null and r.tenant_id = public.current_tenant_id() then 'tenant'
  end
  from public.maintenance_requests r
  where r.id = p_request and r.deleted_at is null;
$$;

-- The caller's display name for the thread.
create or replace function public._actor_name(p_actor text)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case p_actor
    when 'vendor' then (select coalesce(v.contact_name, v.company_name) from public.vendors v where v.id = public.current_vendor_id())
    when 'tenant' then (select t.full_name from public.tenants t where t.id = public.current_tenant_id())
    else coalesce((select u.full_name from public.users u where u.id = auth.uid()), 'Your landlord')
  end;
$$;

create or replace function public._log_request(
  p_request uuid, p_actor text, p_kind update_kind, p_body text,
  p_from request_status default null, p_to request_status default null, p_internal boolean default false
)
returns void
language sql
volatile
security definer
set search_path = public
as $$
  insert into public.maintenance_updates (organization_id, request_id, author_user_id, author_tenant_id, author_vendor_id,
                                          author_name, kind, body, from_status, to_status, is_internal)
  select r.organization_id, r.id,
         case when p_actor = 'staff' then auth.uid() end,
         case when p_actor = 'tenant' then public.current_tenant_id() end,
         case when p_actor = 'vendor' then public.current_vendor_id() end,
         public._actor_name(p_actor), p_kind, p_body, p_from, p_to, p_internal
    from public.maintenance_requests r where r.id = p_request;
$$;

-- ── Reads ───────────────────────────────────────────────────────────────────

create or replace view public.maintenance_board
with (security_invoker = on) as
select
  r.id, r.organization_id, r.property_id, r.unit_id, r.tenant_id,
  r.title, coalesce(r.details, '') as details, r.category, r.priority, r.status,
  r.photos, r.video_path, r.scheduled_for, r.created_at, r.tenant_reply_sent_at,
  r.access_permission, r.access_window,
  r.summary, r.urgency_score, r.category_confidence, r.suggested_actions, r.suggested_vendor_id, r.draft_tenant_reply,
  p.name as property_name,
  concat_ws(', ', p.address_line1, p.address_city) as property_address,
  u.label as unit_label,
  t.full_name as tenant_name,
  v.id as vendor_id, v.company_name as vendor_company, coalesce(v.contact_name, v.company_name) as vendor_contact,
  v.trades as vendor_trades, coalesce(v.rating, 0) as vendor_rating, v.completed_job_count as vendor_jobs,
  v.response_time_hours as vendor_response_hours,
  coalesce((select jsonb_agg(jsonb_build_object(
              'author', coalesce(mu.author_name, 'Someone'),
              'is_manager', mu.author_user_id is not null,
              'body', mu.body, 'at', mu.created_at) order by mu.created_at)
              from public.maintenance_updates mu
             where mu.request_id = r.id and mu.kind = 'comment' and mu.body is not null), '[]'::jsonb) as comments
from public.maintenance_requests r
join public.properties p on p.id = r.property_id
left join public.units u on u.id = r.unit_id
left join public.tenants t on t.id = r.tenant_id
left join public.vendors v on v.id = r.assigned_vendor_id
where r.deleted_at is null and r.status <> 'cancelled';

-- A job's timeline: what happened, newest first.
create or replace function public.request_timeline(p_request uuid)
returns table (kind update_kind, title text, detail text, happened_at timestamptz)
language sql
stable
security invoker
set search_path = public
as $$
  select mu.kind,
         case mu.kind
           when 'created' then 'Request received'
           when 'status_changed' then 'Moved to ' || initcap(replace(mu.to_status::text, '_', ' '))
           when 'vendor_assigned' then 'Assigned to ' || coalesce(mu.body, 'a vendor')
           when 'scheduled' then 'Visit booked'
           when 'tenant_notified' then 'Reply sent to the tenant'
           when 'resolved' then 'Marked done'
           else coalesce(mu.author_name, 'Update')
         end,
         case when mu.kind in ('vendor_assigned', 'status_changed') then coalesce(mu.author_name, '') else coalesce(mu.body, '') end,
         mu.created_at
    from public.maintenance_updates mu
   where mu.request_id = p_request and mu.kind <> 'comment'
   order by mu.created_at desc;
$$;

-- ── Writes ──────────────────────────────────────────────────────────────────

-- Staff report anywhere they manage; a tenant reports for their own unit.
create or replace function public.create_maintenance_request(
  p_property_id uuid, p_unit_id uuid, p_title text, p_details text,
  p_category vendor_trade, p_priority request_priority,
  p_access_permission boolean default null, p_access_window text default null
)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_org uuid;
  v_tenant uuid;
  v_actor text;
  v_id uuid;
begin
  if length(trim(coalesce(p_title, ''))) < 3 then
    raise exception 'Describe the problem in a few words' using errcode = '22023';
  end if;
  select organization_id into v_org from public.properties where id = p_property_id and deleted_at is null;
  if v_org is null then raise exception 'Property not found' using errcode = 'P0002'; end if;
  if p_unit_id is not null and not exists (select 1 from public.units where id = p_unit_id and property_id = p_property_id) then
    raise exception 'That unit isn''t in this property' using errcode = '22023';
  end if;

  if v_org = public.current_org_id() and public.can_manage_maintenance() and public.property_in_scope(p_property_id) then
    v_actor := 'staff';
    select cl.tenant_id into v_tenant from public.current_leases cl where cl.unit_id = p_unit_id limit 1;
  elsif public.current_tenant_id() is not null and p_unit_id is not null and exists (
      select 1 from public.leases l
       where l.unit_id = p_unit_id and l.deleted_at is null and l.status in ('active', 'expiring')
         and (l.primary_tenant_id = public.current_tenant_id() or public.current_tenant_id() = any (l.tenant_ids))) then
    v_actor := 'tenant';
    v_tenant := public.current_tenant_id();
  else
    raise exception 'You can''t report a repair here' using errcode = '42501';
  end if;

  insert into public.maintenance_requests (organization_id, property_id, unit_id, tenant_id, reported_by_user_id,
                                           title, details, category, priority, access_permission, access_window)
  values (v_org, p_property_id, p_unit_id, v_tenant, auth.uid(), trim(p_title), nullif(trim(p_details), ''),
          p_category, p_priority, p_access_permission, p_access_window)
  returning id into v_id;
  perform public._log_request(v_id, v_actor, 'created', null);
  return v_id;
end;
$$;

-- Photos and the video, once uploaded to maintenance-media/<org>/<request>/.
create or replace function public.attach_request_media(p_request uuid, p_photo_paths text[], p_video_path text default null)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_actor text := public._request_actor(p_request);
  v_prefix text;
  v_path text;
begin
  if v_actor not in ('staff', 'tenant') then raise exception 'Not allowed' using errcode = '42501'; end if;
  select organization_id::text || '/' || id::text || '/' into v_prefix from public.maintenance_requests where id = p_request;
  foreach v_path in array coalesce(p_photo_paths, '{}') || coalesce(array[p_video_path], '{}') loop
    if v_path is not null and v_path not like v_prefix || '%' then
      raise exception 'Files go in this request''s own folder' using errcode = '22023';
    end if;
  end loop;
  update public.maintenance_requests set
    photos = photos || coalesce((select jsonb_agg(jsonb_build_object('path', p)) from unnest(p_photo_paths) p), '[]'::jsonb),
    video_path = coalesce(p_video_path, video_path)
  where id = p_request;
  if coalesce(array_length(p_photo_paths, 1), 0) > 0 then
    perform public._log_request(p_request, v_actor, 'photos_added', array_length(p_photo_paths, 1) || ' photos');
  end if;
end;
$$;

create or replace function public.set_request_status(p_request uuid, p_status request_status)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  r public.maintenance_requests;
begin
  if public._request_actor(p_request) is distinct from 'staff' then raise exception 'Not allowed' using errcode = '42501'; end if;
  select * into r from public.maintenance_requests where id = p_request for update;
  if r.status = p_status then return; end if;
  update public.maintenance_requests set status = p_status,
         resolved_at = case when p_status = 'completed' then now() else resolved_at end
   where id = p_request;
  perform public._log_request(p_request, 'staff', 'status_changed', null, r.status, p_status);
end;
$$;

create or replace function public.assign_request_vendor(p_request uuid, p_vendor uuid)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v public.vendors;
begin
  if public._request_actor(p_request) is distinct from 'staff' then raise exception 'Not allowed' using errcode = '42501'; end if;
  select * into v from public.vendors where id = p_vendor and organization_id = public.current_org_id() and deleted_at is null;
  if not found then raise exception 'Vendor not found' using errcode = 'P0002'; end if;
  update public.maintenance_requests set assigned_vendor_id = v.id,
         status = case when status in ('new', 'triaged') then 'in_progress'::request_status else status end
   where id = p_request;
  perform public._log_request(p_request, 'staff', 'vendor_assigned', v.company_name);
end;
$$;

-- A comment from whoever may see the job. Staff can keep a note internal.
create or replace function public.add_request_comment(p_request uuid, p_body text, p_internal boolean default false)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_actor text := public._request_actor(p_request);
begin
  if v_actor is null then raise exception 'Not allowed' using errcode = '42501'; end if;
  if length(trim(coalesce(p_body, ''))) = 0 then return; end if;
  perform public._log_request(p_request, v_actor, 'comment', left(trim(p_body), 4000), null, null,
                              v_actor = 'staff' and coalesce(p_internal, false));
end;
$$;

create or replace function public.mark_request_reply_sent(p_request uuid)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if public._request_actor(p_request) is distinct from 'staff' then raise exception 'Not allowed' using errcode = '42501'; end if;
  update public.maintenance_requests set tenant_reply_sent_at = now() where id = p_request;
  perform public._log_request(p_request, 'staff', 'tenant_notified', null);
end;
$$;

-- Staff or the assigned vendor book (or rebook) a visit.
create or replace function public.book_request_visit(p_request uuid, p_at timestamptz, p_note text default null)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_actor text := public._request_actor(p_request);
  r public.maintenance_requests;
  v_when text;
begin
  if v_actor not in ('staff', 'vendor') then raise exception 'Not allowed' using errcode = '42501'; end if;
  if p_at <= now() then raise exception 'Choose a time in the future' using errcode = '22023'; end if;
  select * into r from public.maintenance_requests where id = p_request for update;
  update public.maintenance_requests set scheduled_for = p_at, status = 'scheduled' where id = p_request;
  v_when := to_char(p_at at time zone 'America/Toronto', 'Dy Mon FMDD, FMHH12:MI AM');
  perform public._log_request(p_request, v_actor, 'scheduled', v_when);
  perform public._log_request(p_request, v_actor, 'comment',
    case when r.scheduled_for is null then 'Booked' else 'Rebooked' end || ' a visit for ' || v_when || '.'
    || coalesce(' ' || nullif(trim(p_note), ''), ''));
end;
$$;

-- ── The assigned vendor ─────────────────────────────────────────────────────

create or replace function public.vendor_accept_job(p_request uuid)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare r public.maintenance_requests;
begin
  if public._request_actor(p_request) is distinct from 'vendor' then raise exception 'Not allowed' using errcode = '42501'; end if;
  select * into r from public.maintenance_requests where id = p_request for update;
  if r.status not in ('new', 'triaged') then return; end if;
  update public.maintenance_requests set status = 'in_progress' where id = p_request;
  perform public._log_request(p_request, 'vendor', 'status_changed', null, r.status, 'in_progress');
  perform public._log_request(p_request, 'vendor', 'comment', 'Accepted the job.');
end;
$$;

create or replace function public.vendor_decline_job(p_request uuid, p_reason text default null)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  r public.maintenance_requests;
  v_reason text := nullif(trim(p_reason), '');
begin
  if public._request_actor(p_request) is distinct from 'vendor' then raise exception 'Not allowed' using errcode = '42501'; end if;
  select * into r from public.maintenance_requests where id = p_request for update;
  -- The note first, while the vendor can still write to the job.
  perform public._log_request(p_request, 'vendor', 'comment',
    case when v_reason is null then 'Declined the job.' else 'Declined the job: ' || v_reason end);
  update public.maintenance_requests set assigned_vendor_id = null, scheduled_for = null, status = 'new' where id = p_request;
  perform public.emit_to_staff(r.organization_id, 'maintenance', 'high'::notification_priority, 'A vendor declined a job',
    r.title || coalesce(' · ' || v_reason, ''), 'maintenance_request', r.id, null, 'declined:' || r.id::text);
end;
$$;

create or replace function public.vendor_complete_job(p_request uuid, p_notes text)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare r public.maintenance_requests;
begin
  if public._request_actor(p_request) is distinct from 'vendor' then raise exception 'Not allowed' using errcode = '42501'; end if;
  if length(trim(coalesce(p_notes, ''))) = 0 then
    raise exception 'Say what was done, so the landlord and tenant know' using errcode = '22023';
  end if;
  select * into r from public.maintenance_requests where id = p_request for update;
  update public.maintenance_requests set status = 'completed', resolved_at = now() where id = p_request;
  perform public._log_request(p_request, 'vendor', 'resolved', null, r.status, 'completed');
  perform public._log_request(p_request, 'vendor', 'comment', 'Marked done: ' || trim(p_notes));
end;
$$;

grant select on public.maintenance_board to authenticated;
grant execute on function public.request_timeline, public.create_maintenance_request, public.attach_request_media,
  public.set_request_status, public.assign_request_vendor, public.add_request_comment, public.mark_request_reply_sent,
  public.book_request_visit, public.vendor_accept_job, public.vendor_decline_job, public.vendor_complete_job
  to authenticated;
revoke all on function public._request_actor, public._actor_name, public._log_request from public, anon;
grant execute on function public._request_actor, public._actor_name to authenticated;
