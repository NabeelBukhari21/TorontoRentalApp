--  Purrperty — Live data, part 5: the tenant and vendor portals.
--
--  A tenant or vendor who signs in is linked by their sign-in (the
--  portal_user_id their invite set), never by an email the phone sends.
--  Each portal gets its account in one call, including the thread with
--  their landlord, started if there's none yet.

-- Who the caller is in a conversation: staff, tenant or vendor.
create or replace function public.my_participant_role()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when public.current_tenant_id() is not null then 'tenant'
    when public.current_vendor_id() is not null then 'vendor'
    when public.is_staff() then 'staff'
  end;
$$;

create or replace function public._landlord_contact(p_org uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  -- Without a support address, the owner's: the one a small landlord
  -- gives tenants for e-Transfers anyway.
  select jsonb_build_object('name', o.name, 'phone', o.phone,
           'email', coalesce(o.support_email,
                             (select u.email from public.users u
                               where u.organization_id = o.id and u.role = 'owner' and u.deleted_at is null
                               order by u.created_at limit 1)))
    from public.organizations o where o.id = p_org;
$$;
revoke all on function public._landlord_contact from public, anon, authenticated;

-- The tenant's portal account, or null when this sign-in isn't linked.
create or replace function public.my_tenant_account()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  t public.tenants;
begin
  select * into t from public.tenants where id = public.current_tenant_id() and deleted_at is null;
  if not found then return null; end if;
  return jsonb_build_object(
    'tenant_id', t.id,
    'tenant_name', t.full_name,
    'conversation_id', public.my_landlord_conversation(),
    'landlord', public._landlord_contact(t.organization_id));
end;
$$;

-- The vendor's thread with the organization that hired them.
create or replace function public.my_client_conversation()
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v public.vendors;
  v_id uuid;
begin
  select * into v from public.vendors where id = public.current_vendor_id();
  if not found then raise exception 'Sign in as a vendor' using errcode = '42501'; end if;
  select id into v_id from public.conversations
   where organization_id = v.organization_id and subject_type = 'vendor' and subject_id = v.id and deleted_at is null
   order by created_at limit 1;
  if v_id is null then
    insert into public.conversations (organization_id, kind, display_name, subject_type, subject_id)
    values (v.organization_id, 'direct', v.company_name, 'vendor', v.id) returning id into v_id;
    insert into public.conversation_participants (conversation_id, organization_id, user_id, role)
    values (v_id, v.organization_id, auth.uid(), 'vendor');
  end if;
  return v_id;
end;
$$;

create or replace function public.my_vendor_account()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v public.vendors;
begin
  select * into v from public.vendors where id = public.current_vendor_id() and deleted_at is null;
  if not found then return null; end if;
  return jsonb_build_object(
    'vendor_id', v.id,
    'company', v.company_name,
    'contact_name', coalesce(v.contact_name, v.company_name),
    'conversation_id', public.my_client_conversation(),
    'client', public._landlord_contact(v.organization_id));
end;
$$;

grant execute on function public.my_participant_role, public.my_tenant_account, public.my_client_conversation,
  public.my_vendor_account to authenticated;

-- Home's "done this week" needs when a repair was resolved: the board
-- gains resolved_at (appended, so existing readers are unaffected).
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
             where mu.request_id = r.id and mu.kind = 'comment' and mu.body is not null), '[]'::jsonb) as comments,
  r.resolved_at
from public.maintenance_requests r
join public.properties p on p.id = r.property_id
left join public.units u on u.id = r.unit_id
left join public.tenants t on t.id = r.tenant_id
left join public.vendors v on v.id = r.assigned_vendor_id
where r.deleted_at is null and r.status <> 'cancelled';
