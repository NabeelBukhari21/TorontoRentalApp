-- Step 4: e-signatures.
-- A tiny valid-looking PNG (signature bytes): magic + padding.
@as admin
insert into tests.vars values ('png', encode('\x89504e470d0a1a0a'::bytea || decode(repeat('00', 120), 'hex'), 'base64'));

@as user aaaaaaaa-0000-0000-0000-000000000001
insert into public.signature_envelopes (id, organization_id, title) values
  ('66666666-0000-0000-0000-000000000001', gen_random_uuid(), 'Lease, Unit 101');
insert into public.signature_signers (envelope_id, organization_id, position, name, role, tenant_id) values
  ('66666666-0000-0000-0000-000000000001', gen_random_uuid(), 1, 'Tara One', 'tenant', '22222222-0000-0000-0000-000000000001');
insert into public.signature_signers (envelope_id, organization_id, position, name, role, user_id) values
  ('66666666-0000-0000-0000-000000000001', gen_random_uuid(), 2, 'Owner A', 'landlord', 'aaaaaaaa-0000-0000-0000-000000000001');
insert into public.signature_signers (id, envelope_id, organization_id, position, name, role, email) values
  ('77777777-0000-0000-0000-000000000003', '66666666-0000-0000-0000-000000000001', gen_random_uuid(), 3, 'Gus Guarantor', 'guarantor', 'gus@example.com');
select tests.check((select count(*) from public.signature_events where kind = 'created') = 1, 'created event');

-- No document yet: can't send.
do $$ begin
  perform public.send_envelope('66666666-0000-0000-0000-000000000001', repeat('a', 64));
  raise exception 'CHECK FAILED: sent without a document';
exception when raise_exception then null; end $$;

-- Draft is invisible to the tenant.
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.signature_envelopes) = 0, 'tenant can''t see a draft');

-- Upload the original (staff, draft only) and send.
@as user aaaaaaaa-0000-0000-0000-000000000001
update public.signature_envelopes set document_path = 'aaaaaaaa-0000-0000-0000-0000000000aa/66666666-0000-0000-0000-000000000001/original.pdf'
  where id = '66666666-0000-0000-0000-000000000001';
insert into storage.objects (bucket_id, name) values ('signatures', 'aaaaaaaa-0000-0000-0000-0000000000aa/66666666-0000-0000-0000-000000000001/original.pdf');
select public.send_envelope('66666666-0000-0000-0000-000000000001', repeat('a', 64));
select tests.check((select status from public.signature_envelopes) = 'sent', 'sent');
-- After sending, staff can't edit the envelope, its signers, or upload a new original.
update public.signature_envelopes set title = 'Changed' where id = '66666666-0000-0000-0000-000000000001';
select tests.check((select title from public.signature_envelopes) = 'Lease, Unit 101', 'sent envelope is frozen');
update public.signature_signers set name = 'Someone else' where position = 1;
select tests.check((select name from public.signature_signers where position = 1) = 'Tara One', 'signers frozen');
do $$ begin
  insert into storage.objects (bucket_id, name) values ('signatures', 'aaaaaaaa-0000-0000-0000-0000000000aa/66666666-0000-0000-0000-000000000001/original.pdf');
  raise exception 'CHECK FAILED: replaced the original after sending';
exception when insufficient_privilege then null; end $$;

-- Org B sees nothing.
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.signature_envelopes) + (select count(*) from public.signature_signers)
  + (select count(*) from public.signature_events) = 0, 'Org B sees nothing');

-- Order: the landlord (position 2) can't sign before the tenant.
@as user aaaaaaaa-0000-0000-0000-000000000001
do $$ begin
  perform public.sign_envelope((select id from public.signature_signers where position = 2), 'Owner A', tests.var('png'), true);
  raise exception 'CHECK FAILED: signed out of order';
exception when raise_exception then null; end $$;

-- A different tenant can't sign T1's place.
@as user 11111111-0000-0000-0000-000000000004
select tests.check((select count(*) from public.signature_envelopes) = 0, 'other tenant sees nothing');
do $$ begin
  perform public.sign_envelope((select id from public.signature_signers limit 1), 'Bea', tests.var('png'), true);
  raise exception 'CHECK FAILED: signed someone else''s place';
exception when insufficient_privilege then null; end $$;

-- T1 signs in the app; consent and a real PNG are required.
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.signature_envelopes) = 1, 'T1 sees the envelope once sent');
do $$ begin
  perform public.sign_envelope((select id from public.signature_signers where position = 1), 'Tara One', tests.var('png'), false);
  raise exception 'CHECK FAILED: signed without consent';
exception when raise_exception then null; end $$;
do $$ begin
  perform public.sign_envelope((select id from public.signature_signers where position = 1), 'Tara One', encode('not a png at all, just text that is long enough to pass the size check........................................................'::bytea, 'base64'), true);
  raise exception 'CHECK FAILED: accepted a non-PNG signature';
exception when raise_exception then null; end $$;
select tests.check((public.sign_envelope((select id from public.signature_signers where position = 1), 'Tara One', tests.var('png'), true) ->> 'all_signed') = 'false', 'T1 signed, not all yet');
do $$ begin
  perform public.sign_envelope((select id from public.signature_signers where position = 1), 'Tara One', tests.var('png'), true);
  raise exception 'CHECK FAILED: signed twice';
exception when raise_exception then null; end $$;
do $$ begin
  insert into public.signature_events (organization_id, envelope_id, kind) values
    ('aaaaaaaa-0000-0000-0000-0000000000aa', '66666666-0000-0000-0000-000000000001', 'signed');
  raise exception 'CHECK FAILED: tenant wrote an event';
exception when insufficient_privilege then null; end $$;

-- The landlord signs next, in the app.
@as user aaaaaaaa-0000-0000-0000-000000000001
select public.sign_envelope((select id from public.signature_signers where position = 2), 'Owner A', tests.var('png'), true);
update public.signature_events set detail = 'tampered';
delete from public.signature_events;
select tests.check(not exists (select 1 from public.signature_events where detail = 'tampered') and (select count(*) from public.signature_events) >= 4, 'events can''t be edited or deleted');

-- The guarantor signs on the public page: a link, then the server-only functions.
insert into tests.vars select 'gtok', public.issue_public_link('signing', '77777777-0000-0000-0000-000000000003');
@as anon
do $$ begin
  perform public.public_page_signing(tests.var('gtok'));
  raise exception 'CHECK FAILED: anon called the server-only page function';
exception when insufficient_privilege then null; end $$;
@as admin
set role service_role;
select tests.check((public.public_page_signing(tests.var('gtok'), '{"_ip":"203.0.113.9","_ua":"Test"}') ->> 'your_turn') = 'true', 'guarantor''s turn');
select tests.check(public.public_page_signing(repeat('0', 64)) is null, 'bad token shows nothing');
select tests.check((public.public_action_signing_sign(tests.var('gtok'),
  jsonb_build_object('typed_name', 'Gus Guarantor', 'signature_png', tests.var('png'), 'consent', true, '_ip', '203.0.113.9', '_ua', 'Test')) ->> 'all_signed') = 'true', 'all signed');
select tests.check((select signed_ip from public.signature_signers where position = 3) = '203.0.113.9', 'IP recorded from the server');
select tests.check((select status from public.signature_envelopes) = 'signed', 'envelope signed, awaiting seal');
select tests.check((select count(*) from public.due_signature_reminders()) = 0, 'no reminders once signed');
select public.record_envelope_sealed('66666666-0000-0000-0000-000000000001',
  'aaaaaaaa-0000-0000-0000-0000000000aa/66666666-0000-0000-0000-000000000001/sealed.pdf', repeat('b', 64));
select tests.check((select status from public.signature_envelopes) = 'completed', 'sealed and completed');
reset role;

-- The tenant can read the files of an envelope they sign; Org B can't.
@as admin
insert into storage.objects (bucket_id, name) values ('signatures', 'aaaaaaaa-0000-0000-0000-0000000000aa/66666666-0000-0000-0000-000000000001/sealed.pdf');
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from storage.objects where bucket_id = 'signatures') = 2, 'signer reads original and sealed');
@as user 11111111-0000-0000-0000-000000000004
select tests.check((select count(*) from storage.objects where bucket_id = 'signatures') = 0, 'non-signer reads nothing');

-- Reminders and declines on a second envelope.
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into public.signature_envelopes (id, organization_id, title, document_path, reminder_every_days) values
  ('66666666-0000-0000-0000-000000000002', gen_random_uuid(), 'Pet addendum',
   'aaaaaaaa-0000-0000-0000-0000000000aa/66666666-0000-0000-0000-000000000002/original.pdf', 1);
insert into storage.objects (bucket_id, name) values ('signatures', 'aaaaaaaa-0000-0000-0000-0000000000aa/66666666-0000-0000-0000-000000000002/original.pdf');
insert into public.signature_signers (id, envelope_id, organization_id, position, name, role, email, tenant_id) values
  ('77777777-0000-0000-0000-000000000010', '66666666-0000-0000-0000-000000000002', gen_random_uuid(), 1, 'Tara One', 'tenant', 't1@example.com', '22222222-0000-0000-0000-000000000001');
select public.send_envelope('66666666-0000-0000-0000-000000000002', repeat('c', 64));
@as admin
update public.signature_envelopes set sent_at = now() - interval '2 days' where id = '66666666-0000-0000-0000-000000000002';
set role service_role;
select tests.check((select count(*) from public.due_signature_reminders()) = 1, 'one reminder due');
select public.record_signature_reminder('77777777-0000-0000-0000-000000000010');
select tests.check((select count(*) from public.due_signature_reminders()) = 0, 'reminded, not due again yet');
reset role;
@as user 11111111-0000-0000-0000-000000000001
select public.decline_envelope('77777777-0000-0000-0000-000000000010', 'Pets aren''t mentioned correctly');
select tests.check((select status from public.signature_envelopes where id = '66666666-0000-0000-0000-000000000002') = 'declined', 'declined');
@as user aaaaaaaa-0000-0000-0000-000000000001
do $$ begin
  perform public.void_envelope('66666666-0000-0000-0000-000000000002', 'x');
  raise exception 'CHECK FAILED: voided a declined envelope';
exception when raise_exception then null; end $$;
@as admin
select 'step 4 e-signatures' as passed;
