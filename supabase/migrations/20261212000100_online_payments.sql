-- ============================================================================
--  Purrperty — Round 2 · Step 13 · Online rent payments
-- ============================================================================
--  Tenants pay rent in the portal by card or Canadian pre-authorized debit
--  (PAD), once or with AutoPay, through Stripe Checkout. The money goes to
--  the landlord's own Stripe account (a destination charge); Purrperty never
--  holds it.
--
--  • Tenants never pay a fee. The Residential Tenancies Act bars charges
--    beyond rent, and the Landlord and Tenant Board says a landlord can't
--    require paying by card or automatic debit: paying online is always
--    optional, e-Transfer stays, and the tenant pays exactly what's owed.
--    Any processing cost is the landlord's; Premium waives Purrperty's own
--    platform fee.
--  • The amount is worked out here, never taken from the phone: the
--    lease's rent for the month less what's been paid for it.
--  • A payment row is written only by the Stripe webhook (service role),
--    once, when Stripe says the money arrived. PAD takes about five
--    business days, so it shows as "processing" until then.
--  • Reminders follow a schedule the landlord sets. Never a late fee.
-- ============================================================================

create type online_payment_status as enum ('pending', 'processing', 'succeeded', 'failed', 'cancelled', 'unknown');
create type online_payment_method as enum ('card', 'acss_debit', 'unknown');

-- ── Payments can come from the server ───────────────────────────────────────
--  The original stamping trigger on payments (force_org_id) refused any
--  insert without a signed-in staff member, so the payment webhook could
--  never write the rows it's meant to own. The trusted variant keeps the
--  same rule for the app and lets the server name the organization.

--  The same holds for notifications and activities, which server-side
--  writes raise (a payment arriving notifies staff).
do $$
declare t text;
begin
  foreach t in array array['payments', 'notifications', 'activities']
  loop
    execute format('drop trigger if exists %I on public.%I', t || '_force_org_id', t);
    execute format('create trigger %I before insert on public.%I for each row execute function public.force_org_id_or_trusted()',
                   t || '_force_org_id', t);
  end loop;
end;
$$;

-- ── The landlord's settings ─────────────────────────────────────────────────

create table public.rent_payment_settings (
  organization_id      uuid primary key references public.organizations (id) on delete cascade,
  accepts_online       boolean not null default false,
  allow_card           boolean not null default true,
  allow_pad            boolean not null default true,
  allow_autopay        boolean not null default true,
  -- Reminders: days before the due date, on it, and days after.
  remind_days_before   smallint[] not null default '{3}' check (remind_days_before <@ array[1,2,3,5,7]::smallint[]),
  remind_on_due        boolean not null default true,
  remind_days_after    smallint[] not null default '{2}' check (remind_days_after <@ array[1,2,3,5,7,10]::smallint[]),
  remind_channels      text[] not null default '{push,email}' check (remind_channels <@ array['push', 'email', 'sms']),
  updated_at           timestamptz not null default now(),
  check (allow_card or allow_pad)
);

create trigger rent_payment_settings_force_org_id before insert on public.rent_payment_settings
  for each row execute function public.force_org_id_or_trusted();
create trigger rent_payment_settings_touch_updated_at before update on public.rent_payment_settings
  for each row execute function public.touch_updated_at();
alter table public.rent_payment_settings enable row level security;
alter table public.rent_payment_settings force row level security;
create policy rent_payment_settings_select on public.rent_payment_settings
  for select to authenticated using (organization_id = public.current_org_id() and public.is_staff());
create policy rent_payment_settings_write on public.rent_payment_settings
  for all to authenticated
  using (organization_id = public.current_org_id() and public.can_manage_portfolio())
  with check (organization_id = public.current_org_id() and public.can_manage_portfolio());

-- ── Where the money goes ────────────────────────────────────────────────────
--  A Stripe connected account per organization, and (Premium) per
--  property. Written by stripe-connect and stripe-webhook only.

create table public.payout_accounts (
  id                 uuid primary key default gen_random_uuid(),
  organization_id    uuid not null references public.organizations (id) on delete cascade,
  -- Null: the organization's default.
  property_id        uuid references public.properties (id) on delete cascade,
  label              text check (label is null or length(label) <= 80),
  stripe_account_id  text not null unique check (stripe_account_id ~ '^acct_[A-Za-z0-9]+$'),
  details_submitted  boolean not null default false,
  charges_enabled    boolean not null default false,
  payouts_enabled    boolean not null default false,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

create unique index payout_accounts_one_default on public.payout_accounts (organization_id) where property_id is null;
create unique index payout_accounts_one_per_property on public.payout_accounts (property_id) where property_id is not null;

create trigger payout_accounts_force_org_id before insert on public.payout_accounts
  for each row execute function public.force_org_id_or_trusted();
create trigger payout_accounts_touch_updated_at before update on public.payout_accounts
  for each row execute function public.touch_updated_at();
alter table public.payout_accounts enable row level security;
alter table public.payout_accounts force row level security;
create policy payout_accounts_select on public.payout_accounts
  for select to authenticated using (organization_id = public.current_org_id() and public.is_staff());

-- A payout account for one property (rather than the whole company) is Premium.
create or replace function public.payout_accounts_premium_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.property_id is not null and not public.org_has_premium(new.organization_id) then
    raise exception 'A payout account per property is part of Premium' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger payout_accounts_premium_guard before insert or update on public.payout_accounts
  for each row execute function public.payout_accounts_premium_guard();

-- ── Tenants' Stripe customers, payments and AutoPay ─────────────────────────

create table public.stripe_customers (
  tenant_id           uuid primary key references public.tenants (id) on delete cascade,
  organization_id     uuid not null references public.organizations (id) on delete cascade,
  stripe_customer_id  text not null unique,
  created_at          timestamptz not null default now()
);
alter table public.stripe_customers enable row level security;
alter table public.stripe_customers force row level security;
-- No policies: the server's only.

create table public.online_payments (
  id                          uuid primary key default gen_random_uuid(),
  organization_id             uuid not null references public.organizations (id) on delete cascade,
  lease_id                    uuid not null references public.leases (id) on delete cascade,
  tenant_id                   uuid not null references public.tenants (id) on delete cascade,
  property_id                 uuid not null references public.properties (id) on delete cascade,
  -- The month's rent it's for (first of the month).
  rent_month                  date not null check (extract(day from rent_month) = 1),
  amount                      numeric(12,2) not null check (amount > 0),
  -- What Purrperty kept (0 on Premium). The tenant never pays it.
  platform_fee                numeric(12,2) not null default 0 check (platform_fee >= 0),
  method                      online_payment_method,
  status                      online_payment_status not null default 'pending',
  autopay                     boolean not null default false,
  stripe_checkout_session_id  text unique,
  stripe_payment_intent_id    text unique,
  stripe_account_id           text not null,
  failure_reason              text check (failure_reason is null or length(failure_reason) <= 300),
  payment_id                  uuid unique references public.payments (id) on delete set null,
  created_at                  timestamptz not null default now(),
  updated_at                  timestamptz not null default now()
);

create index online_payments_lease_idx on public.online_payments (lease_id, rent_month);
create trigger online_payments_touch_updated_at before update on public.online_payments
  for each row execute function public.touch_updated_at();
alter table public.online_payments enable row level security;
alter table public.online_payments force row level security;
create policy online_payments_select on public.online_payments
  for select to authenticated
  using ((organization_id = public.current_org_id() and public.is_staff()) or tenant_id = public.current_tenant_id());

create table public.autopay_enrollments (
  id                  uuid primary key default gen_random_uuid(),
  organization_id     uuid not null references public.organizations (id) on delete cascade,
  lease_id            uuid not null references public.leases (id) on delete cascade,
  tenant_id           uuid not null references public.tenants (id) on delete cascade,
  method              online_payment_method not null,
  stripe_customer_id  text not null,
  payment_method_id   text not null,
  -- PAD needs the mandate id on every later charge (Stripe: ACSS set-up).
  mandate_id          text,
  -- Shown to the tenant: "Visa ending 4242", "RBC ••6789".
  description         text check (description is null or length(description) <= 80),
  active              boolean not null default true,
  created_at          timestamptz not null default now(),
  cancelled_at        timestamptz,
  check (method <> 'acss_debit' or mandate_id is not null)
);

create unique index autopay_one_active_per_lease on public.autopay_enrollments (lease_id) where active;
alter table public.autopay_enrollments enable row level security;
alter table public.autopay_enrollments force row level security;
create policy autopay_enrollments_select on public.autopay_enrollments
  for select to authenticated
  using ((organization_id = public.current_org_id() and public.is_staff()) or tenant_id = public.current_tenant_id());

-- The tenant can stop AutoPay any time; it's their choice, not the landlord's.
create or replace function public.cancel_autopay(p_enrollment_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  update public.autopay_enrollments set active = false, cancelled_at = now()
   where id = p_enrollment_id and tenant_id = public.current_tenant_id() and active;
  if not found then
    raise exception 'That AutoPay isn''t yours or is already off' using errcode = 'P0001';
  end if;
end;
$$;

revoke all on function public.cancel_autopay from public, anon;
grant execute on function public.cancel_autopay to authenticated;

-- ── What's owed (server truth) ──────────────────────────────────────────────

-- The lease's rent for a month, less what's been paid toward it and what
-- Stripe is processing now (a PAD takes days), so no one pays twice. An
-- unfinished checkout doesn't count: rent-checkout expires it first.
create or replace function public._rent_owing(p_lease_id uuid, p_month date)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select greatest(0,
    l.rent
    - coalesce((select sum(p.amount) from public.payments p
                where p.lease_id = l.id and p.kind = 'rent' and p.status = 'paid'
                  and date_trunc('month', p.due_on) = date_trunc('month', p_month)), 0)
    - coalesce((select sum(o.amount) from public.online_payments o
                where o.lease_id = l.id and o.rent_month = date_trunc('month', p_month)::date
                  and o.status = 'processing'), 0))
  from public.leases l where l.id = p_lease_id;
$$;

revoke all on function public._rent_owing from public, anon, authenticated;
grant execute on function public._rent_owing to service_role;

-- For the tenant's portal: their lease, this month's rent still owed, and
-- what the landlord accepts. Nothing about other tenants.
create or replace function public.tenant_rent_options()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tenant uuid := public.current_tenant_id();
  l public.leases;
  s public.rent_payment_settings;
  v_month date := date_trunc('month', current_date)::date;
begin
  if v_tenant is null then return null; end if;
  select * into l from public.leases
   where v_tenant = any(tenant_ids || primary_tenant_id) and status in ('active', 'expiring') and deleted_at is null
   order by term_start desc limit 1;
  if not found then return null; end if;
  select * into s from public.rent_payment_settings where organization_id = l.organization_id;
  return jsonb_build_object(
    'lease_id', l.id,
    'rent', l.rent,
    'due_on', make_date(extract(year from v_month)::int, extract(month from v_month)::int, l.rent_due_day),
    'owing', public._rent_owing(l.id, v_month),
    'accepts_online', coalesce(s.accepts_online, false)
      and exists (select 1 from public.payout_accounts a where a.organization_id = l.organization_id
                  and (a.property_id = l.property_id or a.property_id is null) and a.charges_enabled),
    'allow_card', coalesce(s.allow_card, true),
    'allow_pad', coalesce(s.allow_pad, true),
    'allow_autopay', coalesce(s.allow_autopay, true),
    'autopay', (select jsonb_build_object('id', e.id, 'method', e.method, 'description', e.description)
                from public.autopay_enrollments e where e.lease_id = l.id and e.tenant_id = v_tenant and e.active));
end;
$$;

revoke all on function public.tenant_rent_options from public, anon;
grant execute on function public.tenant_rent_options to authenticated;

-- ── Server: recording what Stripe says ──────────────────────────────────────
--  Called by stripe-webhook after it verified Stripe's signature. Matches by
--  Checkout session or payment intent. On success, once: the scheduled rent
--  row for the month (if any) becomes paid, or a paid row is added, so the
--  rent roll and the accounts read it like any payment.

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
  if o.status in ('succeeded', 'failed', 'cancelled') then return false; end if;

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

-- Reminders sent, so each goes once.
create table public.rent_reminder_log (
  lease_id    uuid not null references public.leases (id) on delete cascade,
  rent_month  date not null,
  offset_days smallint not null,
  sent_at     timestamptz not null default now(),
  primary key (lease_id, rent_month, offset_days)
);
alter table public.rent_reminder_log enable row level security;
alter table public.rent_reminder_log force row level security;

-- Who to remind today, by the landlord's schedule: leases with rent still
-- owed whose due date is N days away (or N days past). Server only.
create or replace function public.due_rent_reminders(p_today date default current_date)
returns table (lease_id uuid, organization_id uuid, tenant_id uuid, portal_user_id uuid, tenant_name text,
               email text, phone text, rent_month date, due_on date, offset_days smallint, owing numeric,
               channels text[], autopay boolean)
language sql
stable
security definer
set search_path = public
as $$
  with months as (
    select l.*, s.remind_days_before, s.remind_on_due, s.remind_days_after, s.remind_channels,
           m.month::date as rent_month,
           make_date(extract(year from m.month)::int, extract(month from m.month)::int, l.rent_due_day) as due_on
    from public.leases l
    join public.rent_payment_settings s on s.organization_id = l.organization_id
    cross join lateral (values (date_trunc('month', p_today)), (date_trunc('month', p_today) + interval '1 month')) as m(month)
    where l.status in ('active', 'expiring') and l.deleted_at is null
  ), wanted as (
    select m.*, (m.due_on - p_today)::smallint as offset_days from months m
    where (m.due_on - p_today) = any(m.remind_days_before)
       or (m.remind_on_due and m.due_on = p_today)
       or (p_today - m.due_on) = any(m.remind_days_after)
  )
  select w.id, w.organization_id, t.id, t.portal_user_id, t.full_name, t.email, t.phone, w.rent_month, w.due_on,
         w.offset_days, public._rent_owing(w.id, w.rent_month), w.remind_channels,
         exists (select 1 from public.autopay_enrollments e where e.lease_id = w.id and e.active)
  from wanted w
  join public.tenants t on t.id = w.primary_tenant_id
  where public._rent_owing(w.id, w.rent_month) > 0
    and not exists (select 1 from public.rent_reminder_log r
                    where r.lease_id = w.id and r.rent_month = w.rent_month and r.offset_days = w.offset_days);
$$;

revoke all on function public.due_rent_reminders from public, anon, authenticated;
grant execute on function public.due_rent_reminders to service_role;

alter publication supabase_realtime add table public.online_payments;
