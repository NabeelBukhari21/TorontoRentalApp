--  Purrperty — Review fixes
--
--  1. update_if_current: typed values and an atomic version check.
--     The first version cast every patched value to text, so any enum,
--     integer, date or numeric column (properties.kind, year_built…) failed
--     with a type error. It also read the version in one statement and wrote
--     in another, so two editors could both pass the check.
--     Now the patch is turned into a typed row with jsonb_populate_record and
--     the write carries `version = expected` in its own WHERE clause. Zero rows
--     updated means the row moved (or vanished), and the current row comes
--     back as a conflict, as before.

create or replace function public.update_if_current(
  p_table            text,
  p_id               uuid,
  p_expected_version integer,
  p_patch            jsonb,
  p_origin_token     text default null
)
returns jsonb
language plpgsql
security invoker            -- the caller's RLS still governs the write
set search_path = public
as $$
declare
  current_version integer;
  current_row     jsonb;
  updated_row     jsonb;
  set_clause      text;
  bad_key         text;
begin
  -- Allowlist: p_table is interpolated into SQL, so it must never be taken
  -- at face value.
  if p_table not in (
    'properties','units','tenants','leases','maintenance_requests',
    'maintenance_updates','documents','conversations','messages','notifications'
  ) then
    raise exception 'Table % is not updatable through this function', p_table
      using errcode = '42501';
  end if;

  -- Columns the server owns are never patched by a client.
  select key into bad_key
    from jsonb_object_keys(coalesce(p_patch, '{}'::jsonb)) as key
   where key in ('id', 'organization_id', 'version', 'origin_token', 'created_at', 'updated_at')
      or not exists (
        select 1 from information_schema.columns c
         where c.table_schema = 'public' and c.table_name = p_table and c.column_name = key)
   limit 1;
  if bad_key is not null then
    raise exception 'Column % can''t be updated here', bad_key using errcode = '42501';
  end if;

  -- Each value takes its column's real type from the typed row.
  select string_agg(format('%I = p.%I', key, key), ', ')
    into set_clause
    from jsonb_object_keys(coalesce(p_patch, '{}'::jsonb)) as key;

  if set_clause is not null then
    execute format(
      'update public.%1$I t set %2$s, origin_token = $2
         from jsonb_populate_record(null::public.%1$I, $1) p
        where t.id = $3 and t.version = $4
        returning to_jsonb(t.*)',
      p_table, set_clause)
    into updated_row
    using p_patch, p_origin_token, p_id, p_expected_version;

    if updated_row is not null then
      return jsonb_build_object('conflict', false, 'row', updated_row);
    end if;
  end if;

  -- Nothing written: an empty patch, a moved row, or no row at all.
  execute format('select version, to_jsonb(t) from public.%I t where t.id = $1', p_table)
    into current_version, current_row
    using p_id;

  if current_version is null then
    raise exception 'Record not found' using errcode = 'P0002';
  end if;

  if current_version <> p_expected_version then
    return jsonb_build_object(
      'conflict', true,
      'current_version', current_version,
      'remote', current_row
    );
  end if;

  -- Same version, yet the UPDATE touched nothing: the caller can read the
  -- row but RLS doesn't let them change it. Say so, never report a save.
  if set_clause is not null then
    raise exception 'Not allowed to update this record' using errcode = '42501';
  end if;

  return jsonb_build_object('conflict', false, 'row', current_row);
end;
$$;

grant execute on function public.update_if_current to authenticated;

-- ============================================================================
--  2. Property scopes reach search, documents and conversations.
--     The team migration restricted every table with a property_id. Three
--     places carry their property another way: search_index (kind +
--     entity_id), documents (owner_type + owner_id) and conversations
--     (subject_type + subject_id). One resolver maps any record to its
--     property and answers with property_in_scope; unscoped callers (admins,
--     staff with no limits, tenants, vendors) skip it entirely.
-- ============================================================================

create or replace function public.caller_is_scoped()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null and public.is_staff() and not public.is_org_admin()
     and exists (select 1 from public.member_property_scopes s where s.user_id = auth.uid());
$$;

create or replace function public.entity_in_scope(p_kind text, p_id uuid, p_depth integer default 0)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  owner_kind text;
  owner_id   uuid;
begin
  if not public.caller_is_scoped() then return true; end if;
  if p_kind is null or p_id is null then return true; end if;   -- org-wide records
  if p_depth > 2 then return false; end if;

  case p_kind
    when 'property' then
      return public.property_in_scope(p_id);
    when 'unit' then
      return public.property_in_scope((select property_id from public.units where id = p_id));
    when 'lease' then
      return public.property_in_scope((select property_id from public.leases where id = p_id));
    when 'maintenance_request' then
      return public.property_in_scope((select property_id from public.maintenance_requests where id = p_id));
    when 'inspection' then
      return public.property_in_scope((select property_id from public.inspections where id = p_id));
    when 'tenant' then
      -- A tenant belongs to the properties of their leases.
      return exists (
        select 1 from public.leases l
         where (l.primary_tenant_id = p_id or p_id = any (l.tenant_ids))
           and public.property_in_scope(l.property_id));
    when 'document' then
      select d.owner_type::text, d.owner_id into owner_kind, owner_id from public.documents d where d.id = p_id;
      return public.entity_in_scope(owner_kind, owner_id, p_depth + 1);
    when 'conversation' then
      select c.subject_type::text, c.subject_id into owner_kind, owner_id from public.conversations c where c.id = p_id;
      return public.entity_in_scope(owner_kind, owner_id, p_depth + 1);
    when 'message' then
      select c.subject_type::text, c.subject_id into owner_kind, owner_id
        from public.messages m join public.conversations c on c.id = m.conversation_id where m.id = p_id;
      return public.entity_in_scope(owner_kind, owner_id, p_depth + 1);
    else
      -- Vendors, users and the organization itself aren't tied to a property.
      return true;
  end case;
end;
$$;
grant execute on function public.caller_is_scoped to authenticated;
grant execute on function public.entity_in_scope to authenticated;

-- Results, suggestions and snippets all read search_index under the
-- caller's RLS (every search function is security invoker), so one policy
-- covers them all.
create policy search_index_property_scope on public.search_index
  as restrictive for select to authenticated
  using (public.entity_in_scope(kind::text, entity_id));

create policy documents_property_scope on public.documents
  as restrictive for all to authenticated
  using (public.entity_in_scope(owner_type::text, owner_id))
  with check (public.entity_in_scope(owner_type::text, owner_id));

create policy conversations_property_scope on public.conversations
  as restrictive for all to authenticated
  using (public.entity_in_scope(subject_type::text, subject_id))
  with check (public.entity_in_scope(subject_type::text, subject_id));

-- ============================================================================
--  3. One rent payment attempt at a time, per lease and month.
--     Checkout and AutoPay both open attempts through open_rent_attempt,
--     which holds a lock for the lease and month. The partial unique index
--     is the guarantee underneath it: at most one attempt is pending or
--     processing, however requests overlap. An earlier attempt is only
--     closed (p_closed) after Stripe confirmed its session expired; the
--     Edge Function checks that before it calls here.
-- ============================================================================

-- A database from before this rule may hold several open attempts; keep the
-- newest, which is the one a tenant could still be looking at.
update public.online_payments o set status = 'cancelled'
 where o.status = 'pending'
   and exists (select 1 from public.online_payments n
                where n.lease_id = o.lease_id and n.rent_month = o.rent_month
                  and n.status in ('pending', 'processing') and n.created_at > o.created_at);

create unique index online_payments_one_open
  on public.online_payments (lease_id, rent_month)
  where status in ('pending', 'processing');

create or replace function public.open_rent_attempt(
  p_lease_id   uuid,
  p_tenant_id  uuid,
  p_rent_month date,
  p_amount     numeric,
  p_fee        numeric,
  p_account    text,
  p_autopay    boolean default false,
  p_method     online_payment_method default null,
  p_closed     uuid[] default '{}'
)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  l  public.leases;
  v_id uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended('rent-attempt:' || p_lease_id::text || ':' || p_rent_month::text, 0));

  select * into l from public.leases where id = p_lease_id;
  if not found then raise exception 'Lease not found' using errcode = 'P0002'; end if;

  -- Attempts the caller closed in Stripe first.
  update public.online_payments set status = 'cancelled'
   where id = any (coalesce(p_closed, '{}')) and lease_id = p_lease_id and rent_month = p_rent_month and status = 'pending';

  -- Anything still open means a payment is under way: no second one.
  if exists (select 1 from public.online_payments
              where lease_id = p_lease_id and rent_month = p_rent_month and status in ('pending', 'processing')) then
    return null;
  end if;

  insert into public.online_payments (organization_id, lease_id, tenant_id, property_id, rent_month, amount, platform_fee,
                                      method, autopay, stripe_account_id)
  values (l.organization_id, l.id, p_tenant_id, l.property_id, p_rent_month, p_amount, p_fee, p_method, p_autopay, p_account)
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.open_rent_attempt from public, anon, authenticated;
grant execute on function public.open_rent_attempt to service_role;

-- Settlement: a cancelled attempt that Stripe later reports as paid is
-- recorded (the money moved) and staff are told if that makes two.
create or replace function public.record_online_payment(
  p_checkout_session_id text, p_payment_intent_id text, p_status online_payment_status,
  p_method online_payment_method default null, p_failure text default null
)
returns boolean
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  o public.online_payments;
  scheduled public.payments;
  v_payment uuid;
  v_method payment_method;
begin
  select * into o from public.online_payments
   where (p_checkout_session_id is not null and stripe_checkout_session_id = p_checkout_session_id)
      or (p_payment_intent_id is not null and stripe_payment_intent_id = p_payment_intent_id)
   for update;
  if not found then return false; end if;
  -- Done is done: a late or repeated event changes nothing.
  if o.status in ('succeeded', 'failed') then return false; end if;
  -- A cancelled attempt only ever hears again if money really moved on it
  -- (Stripe is the record of that). Its final result is kept, never lost;
  -- "processing" waits for the final event.
  if o.status = 'cancelled' then
    if p_status not in ('succeeded', 'failed') then return false; end if;
    if p_status = 'succeeded' and exists (
      select 1 from public.online_payments x
       where x.lease_id = o.lease_id and x.rent_month = o.rent_month and x.id <> o.id and x.status = 'succeeded') then
      perform public.emit_to_staff(o.organization_id, 'payment', 'high', 'Rent may have been paid twice',
        'Two online payments went through for the same month. Check the rent roll and refund one in Stripe.',
        'payment', null, null, 'online-twice:' || o.id::text);
    end if;
  end if;

  update public.online_payments set
    status = p_status,
    method = coalesce(p_method, method),
    stripe_payment_intent_id = coalesce(stripe_payment_intent_id, p_payment_intent_id),
    failure_reason = case when p_status = 'failed' then left(coalesce(p_failure, 'The payment didn''t go through.'), 300) end
  where id = o.id;

  if p_status = 'succeeded' then
    v_method := case coalesce(p_method, o.method) when 'acss_debit' then 'pre_authorized_debit'::payment_method else 'card'::payment_method end;
    select * into scheduled from public.payments
     where lease_id = o.lease_id and kind = 'rent' and status = 'scheduled'
       and date_trunc('month', due_on) = o.rent_month
     order by due_on limit 1 for update;
    if found and scheduled.amount <= o.amount then
      update public.payments set status = 'paid', paid_at = now(), method = v_method,
             external_reference = coalesce(p_payment_intent_id, o.stripe_payment_intent_id)
       where id = scheduled.id returning id into v_payment;
    else
      if found then
        update public.payments set amount = amount - o.amount where id = scheduled.id;
      end if;
      insert into public.payments (organization_id, lease_id, tenant_id, property_id, amount, kind, method, status, due_on, paid_at,
                                   external_reference, memo)
      values (o.organization_id, o.lease_id, o.tenant_id, o.property_id, o.amount, 'rent', v_method, 'paid', o.rent_month, now(),
              coalesce(p_payment_intent_id, o.stripe_payment_intent_id), 'Paid online')
      returning id into v_payment;
    end if;
    update public.online_payments set payment_id = v_payment where id = o.id;
  elsif p_status = 'failed' then
    perform public.emit_to_staff(o.organization_id, 'payment', 'high', 'Online payment didn''t go through',
      coalesce(p_failure, 'The bank or card declined it.'), 'payment', null, null, 'online:' || o.id::text);
  end if;
  return true;
end;
$$;

revoke all on function public.record_online_payment from public, anon, authenticated;
grant execute on function public.record_online_payment to service_role;

-- ============================================================================
--  4. Legal acceptances, kept on the server.
--     Insert-only for the user: no update or delete policy, so an accepted
--     version can't be rewritten. The time is the server's, not the phone's.
-- ============================================================================

create table public.legal_acceptances (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  document     text not null check (document in ('terms_of_service', 'privacy_policy')),
  version      integer not null check (version > 0),
  accepted_at  timestamptz not null default now(),
  app_version  text check (app_version is null or length(app_version) <= 40),
  unique (user_id, document, version)
);
alter table public.legal_acceptances enable row level security;
alter table public.legal_acceptances force row level security;
create policy legal_acceptances_select on public.legal_acceptances
  for select to authenticated using (user_id = auth.uid());
create policy legal_acceptances_insert on public.legal_acceptances
  for insert to authenticated with check (user_id = auth.uid());
grant select, insert on public.legal_acceptances to authenticated;

-- Records one acceptance; accepting the same version again is a no-op.
create or replace function public.accept_legal_document(p_document text, p_version integer, p_app_version text default null)
returns timestamptz
language plpgsql
volatile
security invoker
set search_path = public
as $$
declare v_at timestamptz;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  insert into public.legal_acceptances (user_id, document, version, app_version)
  values (auth.uid(), p_document, p_version, left(p_app_version, 40))
  on conflict (user_id, document, version) do nothing;
  select accepted_at into v_at from public.legal_acceptances
   where user_id = auth.uid() and document = p_document and version = p_version;
  return v_at;
end;
$$;
grant execute on function public.accept_legal_document to authenticated;

-- ============================================================================
--  5. Deleting your own account (App Store Guideline 5.1.1(v)).
--     The delete-account Edge Function calls account_deletion_preview to show
--     what will go, then delete_my_account_data, then removes the sign-in
--     with the service key. The last owner or admin of a workspace takes the
--     workspace with them: no one would be left who could manage or delete
--     it. A tenant's or vendor's records belong to their landlord and stay;
--     only the sign-in and its link go.
-- ============================================================================

create or replace function public.account_deletion_preview()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'is_staff', public.is_staff(),
    'organization_name', case when public.is_staff() then o.name end,
    'deletes_organization', public.is_staff() and u.role in ('owner', 'admin') and not exists (
      select 1 from public.users x
       where x.organization_id = u.organization_id and x.id <> u.id and x.role in ('owner', 'admin')),
    'teammates', case when public.is_staff() then (
      select count(*) from public.users x where x.organization_id = u.organization_id and x.id <> u.id) else 0 end)
  from public.users u
  left join public.organizations o on o.id = u.organization_id
  where u.id = auth.uid();
$$;
grant execute on function public.account_deletion_preview to authenticated;

-- Returns the deleted workspace's id (for its files), or null.
create or replace function public.delete_my_account_data()
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  preview jsonb := public.account_deletion_preview();
  v_org uuid;
begin
  if auth.uid() is null or preview is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if (preview->>'deletes_organization')::boolean then
    select organization_id into v_org from public.users where id = auth.uid();
    delete from public.organizations where id = v_org;
  end if;
  -- Portal links clear themselves (on delete set null) when the user row goes.
  delete from public.users where id = auth.uid();
  return v_org;
end;
$$;
revoke all on function public.delete_my_account_data from public, anon;
grant execute on function public.delete_my_account_data to authenticated;
