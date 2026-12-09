-- ============================================================================
--  Purrperty — Round 2, step 19: notifications for the newer records
-- ============================================================================
--  Staff hear about: a new lead, a viewing booked or cancelled, a signing
--  finished or declined, and an application handed in. (Expiring tenant
--  insurance already notifies through insurance-reminders.) Each goes
--  through emit_to_staff, so the usual notification preferences apply.
-- ============================================================================

create or replace function public.notify_new_lead()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.emit_to_staff(new.organization_id, 'message', 'normal', 'New lead',
    new.name || coalesce(' asked about ' || (select title from public.listings where id = new.listing_id), ' got in touch') || '.',
    null, null, 'rentos://properties/listings');
  return new;
end;
$$;
create trigger leads_notify after insert on public.leads
  for each row execute function public.notify_new_lead();

create or replace function public.notify_showing_booking()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_when text;
begin
  select to_char(s.starts_at at time zone 'America/Toronto', 'Dy Mon FMDD at FMHH12:MI AM') into v_when
    from public.showing_slots s where s.id = new.slot_id;
  if tg_op = 'INSERT' and new.status = 'booked' then
    perform public.emit_to_staff(new.organization_id, 'lease', 'low', 'Viewing booked',
      new.name || ' booked ' || coalesce(v_when, 'a viewing') || '.', null, null, 'rentos://properties/showings');
  elsif tg_op = 'UPDATE' and new.status = 'cancelled' and old.status is distinct from 'cancelled' then
    perform public.emit_to_staff(new.organization_id, 'lease', 'low', 'Viewing cancelled',
      new.name || ' cancelled ' || coalesce(v_when, 'their viewing') || '.', null, null, 'rentos://properties/showings');
  end if;
  return new;
end;
$$;
create trigger showing_bookings_notify after insert or update of status on public.showing_bookings
  for each row execute function public.notify_showing_booking();

create or replace function public.notify_envelope_status()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status is distinct from old.status and new.status in ('completed', 'declined') then
    perform public.emit_to_staff(new.organization_id, 'lease', (case when new.status = 'declined' then 'high' else 'normal' end)::notification_priority,
      case when new.status = 'completed' then 'Signed by everyone' else 'Signing declined' end,
      new.title || case when new.status = 'completed' then ' is signed and sealed.' else ' was declined.' end);
  end if;
  return new;
end;
$$;
create trigger signature_envelopes_notify after update of status on public.signature_envelopes
  for each row execute function public.notify_envelope_status();

create or replace function public.notify_application_submitted()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status = 'submitted' and old.status is distinct from 'submitted' then
    perform public.emit_to_staff(new.organization_id, 'lease', 'normal', 'Application to review',
      'A new application came in for ' || coalesce((select title from public.listings where id = new.listing_id), 'a listing') || '.');
  end if;
  return new;
end;
$$;
create trigger applications_notify after update of status on public.applications
  for each row execute function public.notify_application_submitted();
