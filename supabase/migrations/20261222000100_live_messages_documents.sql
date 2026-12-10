--  Purrperty — Live data, part 4: messages and documents.
--
--  Messages: one conversation per tenant (or vendor) and organization. Staff
--  see their organization's inbox; a tenant sees their own thread. Sending,
--  starting a thread and marking read are functions that decide who is
--  asking, because tenants have no organization and the org-stamp trigger
--  refused their messages outright (the same bug fixed for maintenance).
--
--  Documents: the organization's files in the `documents` bucket under
--  <organization>/, filed by category; favourites are per person.

drop trigger if exists messages_force_org_id on public.messages;
create trigger messages_force_org_id before insert on public.messages
  for each row execute function public.force_org_id_or_trusted();
drop trigger if exists conversation_participants_force_org_id on public.conversation_participants;
create trigger conversation_participants_force_org_id before insert on public.conversation_participants
  for each row execute function public.force_org_id_or_trusted();
drop trigger if exists conversations_force_org_id on public.conversations;
create trigger conversations_force_org_id before insert on public.conversations
  for each row execute function public.force_org_id_or_trusted();

-- ── Messages ────────────────────────────────────────────────────────────────

-- Staff, or a participant (the tenant in their own thread).
create or replace function public._conversation_actor(p_conversation uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when c.organization_id = public.current_org_id() and public.is_staff()
         and public.entity_in_scope(c.subject_type::text, c.subject_id) then 'staff'
    when public.current_tenant_id() is not null and exists (
      select 1 from public.conversation_participants p
       where p.conversation_id = c.id and p.tenant_id = public.current_tenant_id()) then 'tenant'
    when public.current_vendor_id() is not null and c.subject_type = 'vendor' and c.subject_id = public.current_vendor_id() then 'vendor'
  end
  from public.conversations c where c.id = p_conversation and c.deleted_at is null;
$$;

-- The organization's thread with a tenant; started (empty) when there's none.
create or replace function public.conversation_with_tenant(p_tenant_id uuid)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  t public.tenants;
  v_id uuid;
begin
  select * into t from public.tenants where id = p_tenant_id and deleted_at is null;
  if not found or t.organization_id is distinct from public.current_org_id() or not public.is_staff()
     or not public.entity_in_scope('tenant', t.id) then
    raise exception 'Tenant not found' using errcode = 'P0002';
  end if;
  select id into v_id from public.conversations
   where organization_id = t.organization_id and subject_type = 'tenant' and subject_id = t.id and deleted_at is null
   order by created_at limit 1;
  if v_id is null then
    insert into public.conversations (organization_id, kind, display_name, subject_type, subject_id)
    values (t.organization_id, 'direct', t.full_name, 'tenant', t.id) returning id into v_id;
    insert into public.conversation_participants (conversation_id, organization_id, tenant_id, role)
    values (v_id, t.organization_id, t.id, 'tenant');
  end if;
  return v_id;
end;
$$;

-- The tenant's own thread with their landlord (for the portal).
create or replace function public.my_landlord_conversation()
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  t public.tenants;
  v_id uuid;
begin
  select * into t from public.tenants where id = public.current_tenant_id();
  if not found then raise exception 'Sign in as a tenant' using errcode = '42501'; end if;
  select id into v_id from public.conversations
   where organization_id = t.organization_id and subject_type = 'tenant' and subject_id = t.id and deleted_at is null
   order by created_at limit 1;
  if v_id is null then
    insert into public.conversations (organization_id, kind, display_name, subject_type, subject_id)
    values (t.organization_id, 'direct', t.full_name, 'tenant', t.id) returning id into v_id;
    insert into public.conversation_participants (conversation_id, organization_id, tenant_id, role)
    values (v_id, t.organization_id, t.id, 'tenant');
  end if;
  return v_id;
end;
$$;

create or replace function public.send_message(p_conversation uuid, p_body text, p_attachments jsonb default '[]'::jsonb)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_actor text := public._conversation_actor(p_conversation);
  c public.conversations;
  v_sender uuid;
  v_id uuid;
begin
  if v_actor is null then raise exception 'Not allowed' using errcode = '42501'; end if;
  if length(trim(coalesce(p_body, ''))) = 0 and jsonb_array_length(coalesce(p_attachments, '[]')) = 0 then
    raise exception 'Write a message' using errcode = '22023';
  end if;
  select * into c from public.conversations where id = p_conversation;
  v_sender := case v_actor when 'tenant' then public.current_tenant_id()
                           when 'vendor' then public.current_vendor_id()
                           else auth.uid() end;
  -- Staff join the thread the first time they write in it.
  if v_actor = 'staff' and not exists (
      select 1 from public.conversation_participants where conversation_id = c.id and user_id = auth.uid()) then
    insert into public.conversation_participants (conversation_id, organization_id, user_id, role, last_read_at)
    values (c.id, c.organization_id, auth.uid(), 'staff', clock_timestamp());
  end if;
  insert into public.messages (organization_id, conversation_id, sender_id, sender_role, body, attachments, kind, read_by, created_at)
  values (c.organization_id, c.id, v_sender, v_actor::participant_role, left(trim(coalesce(p_body, '')), 4000),
          coalesce(p_attachments, '[]'),
          case when jsonb_array_length(coalesce(p_attachments, '[]')) > 0 then 'attachment' else 'text' end::message_kind,
          array[v_sender], clock_timestamp())
  returning id into v_id;
  update public.conversations set last_message_at = now() where id = c.id;
  return v_id;
end;
$$;

create or replace function public.mark_conversation_read(p_conversation uuid)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_actor text := public._conversation_actor(p_conversation);
  c public.conversations;
begin
  if v_actor is null then raise exception 'Not allowed' using errcode = '42501'; end if;
  select * into c from public.conversations where id = p_conversation;
  if v_actor = 'tenant' then
    update public.conversation_participants set last_read_at = clock_timestamp()
     where conversation_id = c.id and tenant_id = public.current_tenant_id();
  elsif v_actor = 'staff' then
    update public.conversation_participants set last_read_at = clock_timestamp()
     where conversation_id = c.id and user_id = auth.uid();
    if not found then
      insert into public.conversation_participants (conversation_id, organization_id, user_id, role, last_read_at)
      values (c.id, c.organization_id, auth.uid(), 'staff', clock_timestamp());
    end if;
  end if;
end;
$$;

-- The landlord's name, for their own tenants and vendors (who can't read
-- the organizations table).
create or replace function public.landlord_name(p_org uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select o.name from public.organizations o
   where o.id = p_org
     and (o.id = public.current_org_id()
          or exists (select 1 from public.tenants t where t.id = public.current_tenant_id() and t.organization_id = o.id)
          or exists (select 1 from public.vendors v where v.id = public.current_vendor_id() and v.organization_id = o.id));
$$;
grant execute on function public.landlord_name to authenticated;

-- The caller's inbox: one row per thread with the other side's name.
create or replace function public.inbox()
returns table (id uuid, name text, role text, context text, last_message text, last_at timestamptz, unread integer)
language sql
stable
security invoker
set search_path = public
as $$
  select c.id,
         case when public.is_staff() then coalesce(t.full_name, v.company_name, c.display_name)
              else coalesce(public.landlord_name(c.organization_id), 'Your landlord') end,
         case when c.subject_type = 'vendor' then 'vendor' else 'tenant' end,
         case when public.is_staff() then coalesce(concat_ws(' · ', 'Unit ' || cl.unit_label, cl.property_name), v.company_name, '')
              else 'Your landlord' end,
         coalesce(lm.body, ''),
         coalesce(lm.created_at, c.created_at),
         (select count(*)::int from public.messages m
           where m.conversation_id = c.id and m.deleted_at is null
             and m.sender_id is distinct from coalesce(public.current_tenant_id(), auth.uid())
             and m.created_at > coalesce((select p.last_read_at from public.conversation_participants p
                                           where p.conversation_id = c.id
                                             and (p.user_id = auth.uid() or p.tenant_id = public.current_tenant_id())
                                           limit 1), '-infinity'))
    from public.conversations c
    left join public.tenants t on c.subject_type = 'tenant' and t.id = c.subject_id
    left join public.vendors v on c.subject_type = 'vendor' and v.id = c.subject_id
    left join public.tenant_directory cl on cl.id = t.id
    left join lateral (select m.body, m.created_at from public.messages m
                        where m.conversation_id = c.id and m.deleted_at is null
                        order by m.created_at desc limit 1) lm on true
   where c.deleted_at is null and lm.created_at is not null
   order by coalesce(lm.created_at, c.created_at) desc;
$$;

grant execute on function public._conversation_actor, public.conversation_with_tenant, public.my_landlord_conversation,
  public.send_message, public.mark_conversation_read, public.inbox to authenticated;

-- ── Documents ───────────────────────────────────────────────────────────────

create table public.document_favorites (
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  document_id  uuid not null references public.documents (id) on delete cascade,
  created_at   timestamptz not null default now(),
  primary key (user_id, document_id)
);
alter table public.document_favorites enable row level security;
alter table public.document_favorites force row level security;
create policy document_favorites_own on public.document_favorites
  for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, delete on public.document_favorites to authenticated;

create or replace function public.toggle_document_favorite(p_document uuid)
returns boolean
language plpgsql
volatile
security invoker
set search_path = public
as $$
begin
  if not exists (select 1 from public.documents where id = p_document) then
    raise exception 'Document not found' using errcode = 'P0002';
  end if;
  delete from public.document_favorites where user_id = auth.uid() and document_id = p_document;
  if found then return false; end if;
  insert into public.document_favorites (document_id) values (p_document);
  return true;
end;
$$;

-- The document library, with whether the caller starred each file.
create or replace view public.document_library
with (security_invoker = on) as
select d.id, d.organization_id, d.name, d.category, d.file_kind, d.file_storage_path, d.file_name,
       d.file_byte_size, d.tags, d.created_at,
       exists (select 1 from public.document_favorites f where f.document_id = d.id and f.user_id = auth.uid()) as is_favorite
  from public.documents d
 where d.deleted_at is null;

grant select on public.document_library to authenticated;
grant execute on function public.toggle_document_favorite to authenticated;
