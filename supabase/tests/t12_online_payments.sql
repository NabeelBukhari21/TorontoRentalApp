-- Step 13: online rent payments.
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into public.rent_payment_settings (organization_id, accepts_online, remind_days_before, remind_days_after)
values (gen_random_uuid(), true, '{3}', '{2}');
select tests.check((select organization_id from public.rent_payment_settings) = 'aaaaaaaa-0000-0000-0000-0000000000aa', 'settings stamped');
do $$ begin
  insert into public.payout_accounts (organization_id, stripe_account_id) values (gen_random_uuid(), 'acct_123');
  raise exception 'CHECK FAILED: staff wrote a payout account';
exception when insufficient_privilege then null; end $$;

@as admin
set role service_role;
insert into public.payout_accounts (organization_id, stripe_account_id, details_submitted, charges_enabled, payouts_enabled)
values ('aaaaaaaa-0000-0000-0000-0000000000aa', 'acct_1AAA', true, true, true);
do $$ begin
  insert into public.payout_accounts (organization_id, property_id, stripe_account_id)
  values ('aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000a002', 'acct_1BBB');
  raise exception 'CHECK FAILED: per-property payout account without Premium';
exception when insufficient_privilege then null; end $$;
reset role;

-- The tenant (T1, lease 1, rent 2100) sees what's owed this month.
@as user 11111111-0000-0000-0000-000000000001
select tests.check((public.tenant_rent_options() ->> 'owing')::numeric = 2100, 'owes this month''s rent');
select tests.check((public.tenant_rent_options() ->> 'accepts_online')::boolean, 'landlord takes online payments');
insert into tests.vars values ('month', date_trunc('month', current_date)::date::text);

@as admin
set role service_role;
insert into public.online_payments (organization_id, lease_id, tenant_id, property_id, rent_month, amount, stripe_checkout_session_id, stripe_account_id)
values ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001',
        'aaaaaaaa-0000-0000-0000-00000000a001', tests.var('month')::date, 2100, 'cs_test_1', 'acct_1AAA');
select tests.check(public.record_online_payment('cs_test_1', 'pi_test_1', 'processing', 'acss_debit'), 'processing recorded');
reset role;
@as user 11111111-0000-0000-0000-000000000001
select tests.check((public.tenant_rent_options() ->> 'owing')::numeric = 0, 'a PAD in progress counts, so no double payment');
select tests.check((select count(*) from public.online_payments) = 1, 'tenant sees their payment');
select tests.check((select count(*) from public.payments where status = 'paid' and external_reference = 'pi_test_1') = 0, 'not paid until Stripe says so');

@as admin
set role service_role;
select tests.check(public.record_online_payment(null, 'pi_test_1', 'succeeded', 'acss_debit'), 'succeeded recorded');
select tests.check(not public.record_online_payment(null, 'pi_test_1', 'succeeded', 'acss_debit'), 'repeat ignored');
select tests.check(not public.record_online_payment(null, 'pi_test_1', 'failed'), 'no going back from paid');
select tests.check((select count(*) from public.payments where status = 'paid' and external_reference = 'pi_test_1') = 1, 'one paid row');
select tests.check((select method from public.payments where external_reference = 'pi_test_1') = 'pre_authorized_debit', 'as PAD');
-- A failed card payment.
insert into public.online_payments (organization_id, lease_id, tenant_id, property_id, rent_month, amount, stripe_checkout_session_id, stripe_account_id)
values ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000003', '22222222-0000-0000-0000-000000000004',
        'aaaaaaaa-0000-0000-0000-00000000a002', tests.var('month')::date, 2500, 'cs_test_2', 'acct_1AAA');
select public.record_online_payment('cs_test_2', 'pi_test_2', 'failed', 'card', 'Your card was declined.');
select tests.check((select failure_reason from public.online_payments where stripe_checkout_session_id = 'cs_test_2') = 'Your card was declined.', 'failure kept');
-- AutoPay, then the tenant stops it.
insert into public.autopay_enrollments (organization_id, lease_id, tenant_id, method, stripe_customer_id, payment_method_id, mandate_id, description)
values ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000003', '22222222-0000-0000-0000-000000000004',
        'acss_debit', 'cus_1', 'pm_1', 'mandate_1', 'RBC ••6789');
do $$ begin
  insert into public.autopay_enrollments (organization_id, lease_id, tenant_id, method, stripe_customer_id, payment_method_id)
  values ('aaaaaaaa-0000-0000-0000-0000000000aa', '33333333-0000-0000-0000-000000000001', '22222222-0000-0000-0000-000000000001',
          'acss_debit', 'cus_2', 'pm_2');
  raise exception 'CHECK FAILED: PAD AutoPay without a mandate';
exception when check_violation then null; end $$;
-- Reminders: lease 3 (rent due on the 1st) is owed; three days before next month's due date.
select tests.check(exists (select 1 from public.due_rent_reminders((date_trunc('month', current_date) + interval '1 month' - interval '3 days')::date)
                           where lease_id = '33333333-0000-0000-0000-000000000003'), 'reminder due three days before');
select tests.check(not exists (select 1 from public.due_rent_reminders((date_trunc('month', current_date) + interval '1 month' - interval '4 days')::date)
                               where lease_id = '33333333-0000-0000-0000-000000000003' and offset_days = 4), 'not on other days');
reset role;

@as user 11111111-0000-0000-0000-000000000004
select tests.check((select count(*) from public.online_payments) = 1, 'T4 sees only their own payment');
select public.cancel_autopay((select id from public.autopay_enrollments));
select tests.check((select not active from public.autopay_enrollments), 'tenant stopped AutoPay');
@as user 11111111-0000-0000-0000-000000000001
do $$ begin
  perform public.cancel_autopay((select id from public.autopay_enrollments limit 1));
  raise exception 'CHECK FAILED: cancelled someone else''s AutoPay';
exception when raise_exception then null; end $$;
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.online_payments) = 0, 'Org B sees no payments');
select tests.check((select count(*) from public.payout_accounts) = 0, 'Org B sees no payout accounts');
@as anon
do $$ begin
  perform public.record_online_payment('cs_test_1', null, 'succeeded');
  raise exception 'CHECK FAILED: anon recorded a payment';
exception when insufficient_privilege then null; end $$;
@as admin
select 'step 13 online payments' as passed;
