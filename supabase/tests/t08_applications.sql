-- Step 9: applications.
@as admin
set session_replication_role = replica;
insert into public.units (id, organization_id, property_id, label) values
  ('aaaaaaaa-0000-0000-0000-00000000b009', 'aaaaaaaa-0000-0000-0000-0000000000aa', 'aaaaaaaa-0000-0000-0000-00000000a001', '109');
set session_replication_role = origin;
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into public.listings (id, organization_id, property_id, unit_id, title, rent, status, application_questions, wants_references) values
  ('88888888-0000-0000-0000-000000000009', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b009',
   'Maple Court 109', 2300, 'live', '[{"id":"q1","text":"Do you need parking?"}]', 1);
insert into public.leads (id, organization_id, listing_id, name, email, move_in_on, occupants, smokes)
  values ('99999999-0000-0000-0000-000000000001', gen_random_uuid(), '88888888-0000-0000-0000-000000000009',
          'Lena Park', 'lena@example.com', '2027-02-01', 2, false);
insert into tests.vars select 'inv', public.invite_application('99999999-0000-0000-0000-000000000001') ->> 'token';
insert into tests.vars select 'lst', public.issue_public_link('listing', '88888888-0000-0000-0000-000000000009');
select tests.check((select occupants from public.applications) = 2, 'invite pre-fills from the lead');
select tests.check((select count(*) from public.application_people where role = 'primary') = 1, 'primary applicant made');
-- Inviting again reuses the application.
select public.invite_application('99999999-0000-0000-0000-000000000001');
select tests.check((select count(*) from public.applications) = 1, 'invite again reuses');

@as admin
set role service_role;
-- Applying from the listing page.
do $$ begin
  perform public.public_action_listing_apply(tests.var('lst'), '{"name":"Omar","email":"omar@example.com"}');
  raise exception 'CHECK FAILED: no consent accepted';
exception when raise_exception then null; end $$;
do $$ begin
  perform public.public_action_listing_apply(tests.var('lst'), '{"name":"Lena","email":"LENA@example.com","consent":true}');
  raise exception 'CHECK FAILED: existing application handed out by email';
exception when raise_exception then null; end $$;
insert into tests.vars select 'own', public.public_action_listing_apply(tests.var('lst'),
  '{"name":"Omar Haddad","email":"omar@example.com","consent":true}') ->> 'token';
select tests.check(tests.var('own') ~ '^[0-9a-f]{64}$', 'apply returns a link');
select tests.check(exists (select 1 from public.leads where email = 'omar@example.com'), 'apply makes a lead');

-- The invited primary fills in their part; unknown keys are dropped.
select public.public_action_application_save(tests.var('inv'), '{
  "move_in_on":"2027-02-01","occupants":"2","has_pets":"true","pets_detail":"One cat","smokes":"false",
  "monthly_income":"5200","income_note":"Two jobs",
  "employment":[{"employer":"TTC","title":"Operator","since":"2021","salary_source":"x"}],
  "references":[{"name":"Sam","relationship":"Manager","contact":"sam@example.com","dob":"1990"}],
  "answers":{"q1":"No","q9":"sneaky"},
  "religion":"x","organization_id":"bbbbbbbb-0000-0000-0000-0000000000bb"}');
select tests.check((select employment -> 0 ? 'salary_source' from public.application_people where role = 'primary' and name = 'Lena Park') = false, 'unknown item keys dropped');
select tests.check((select "references" -> 0 ? 'dob' from public.application_people where name = 'Lena Park') = false, 'reference extras dropped');
select tests.check((select jsonb_array_length(answers) from public.applications where lead_id = '99999999-0000-0000-0000-000000000001') = 1, 'only asked questions kept');
select tests.check((select answers -> 0 ->> 'question' from public.applications where lead_id = '99999999-0000-0000-0000-000000000001') = 'Do you need parking?', 'question text kept with answer');

-- A co-applicant, with their own link.
insert into tests.vars select 'co', public.public_action_application_add_person(tests.var('inv'), '{"name":"Jae Park","email":"jae@example.com"}') ->> 'token';
do $$ begin
  perform public.public_action_application_add_person(tests.var('co'), '{"name":"Someone"}');
  raise exception 'CHECK FAILED: co-applicant added people';
exception when raise_exception then null; end $$;
select tests.check((public.public_page_application(tests.var('co'), '{}') -> 'household') = 'null'::jsonb, 'co-applicant sees no household details');
select tests.check(jsonb_array_length(public.public_page_application(tests.var('co'), '{}') -> 'people') = 2, 'co-applicant sees who is on it');
select tests.check((public.public_page_application(tests.var('co'), '{}') -> 'me' ->> 'monthly_income') is null, 'co-applicant sees only their own part');

-- Files: the object must really be there.
insert into tests.vars select 'doc', public.public_action_application_upload(tests.var('inv'),
  '{"kind":"proof_of_income","file_name":"paystub.pdf","content_type":"application/pdf","size":20000}') ->> 'document_id';
do $$ begin
  perform public.public_action_application_upload(tests.var('inv'), '{"content_type":"text/html","size":10}');
  raise exception 'CHECK FAILED: html accepted';
exception when raise_exception then null; end $$;
do $$ begin
  perform public.public_action_application_confirm_upload(tests.var('inv'), jsonb_build_object('document_id', tests.var('doc')));
  raise exception 'CHECK FAILED: confirmed a missing file';
exception when raise_exception then null; end $$;
insert into storage.objects (bucket_id, name) select 'applications', path from public.application_documents;
select public.public_action_application_confirm_upload(tests.var('inv'), jsonb_build_object('document_id', tests.var('doc')));

-- Submitting.
do $$ begin
  perform public.public_action_application_submit(tests.var('inv'), '{"consent":false}');
  raise exception 'CHECK FAILED: submit without consent';
exception when raise_exception then null; end $$;
select tests.check((public.public_action_application_submit(tests.var('inv'), '{"consent":true,"_ip":"1.2.3.4"}') ->> 'complete') = 'false', 'waits for the co-applicant');
select tests.check((select status from public.applications where lead_id = '99999999-0000-0000-0000-000000000001') = 'in_progress', 'still in progress');
do $$ begin
  perform public.public_action_application_save(tests.var('inv'), '{"occupants":"5"}');
  raise exception 'CHECK FAILED: edited after sending';
exception when raise_exception then null; end $$;
select public.public_action_application_submit(tests.var('co'), '{"consent":true}');
select tests.check((select status from public.applications where lead_id = '99999999-0000-0000-0000-000000000001') = 'submitted', 'complete when everyone sent');
select tests.check((select status from public.leads where id = '99999999-0000-0000-0000-000000000001') = 'applied', 'lead moves to applied');
select tests.check((select consent_ip from public.application_people where name = 'Lena Park') = '1.2.3.4', 'consent recorded');
reset role;

@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select count(*) from public.applications) = 2, 'staff see both applications');
select tests.check((select count(*) from public.application_documents) = 1, 'staff see uploaded files');
do $$ begin
  update public.applications set occupants = 1 where lead_id = '99999999-0000-0000-0000-000000000001';
  raise exception 'CHECK FAILED: staff changed an answer';
exception when insufficient_privilege then null; end $$;
do $$ begin
  update public.applications set status = 'declined' where lead_id = '99999999-0000-0000-0000-000000000001';
  raise exception 'CHECK FAILED: declined without a reason';
exception when raise_exception then null; end $$;
do $$ begin
  update public.applications set status = 'approved' where status = 'in_progress';
  if found then raise exception 'CHECK FAILED: approved an incomplete application'; end if;
exception when raise_exception then null; end $$;
update public.applications set status = 'approved' where lead_id = '99999999-0000-0000-0000-000000000001';
select tests.check((select decided_by from public.applications where status = 'approved') = 'aaaaaaaa-0000-0000-0000-000000000001', 'who decided is recorded');
update public.applications set status = 'declined', decline_reason = 'chose_another_applicant' where status = 'in_progress';
select tests.check((select decline_reason from public.applications where status = 'declined') = 'chose_another_applicant', 'declined with a reason');

@as admin
set role service_role;
select tests.check((public.public_page_application(tests.var('own'), '{}') ->> 'decline_reason') = 'chose_another_applicant', 'applicant sees the outcome');
select tests.check((public.public_page_application(tests.var('own'), '{}') ? 'staff_note') = false, 'no staff notes on the page');
reset role;

@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.applications) = 0, 'Org B sees no applications');
select tests.check((select count(*) from public.application_people) = 0, 'Org B sees no applicants');
do $$ begin
  perform public.invite_application('99999999-0000-0000-0000-000000000001');
  raise exception 'CHECK FAILED: Org B invited Org A''s lead';
exception when insufficient_privilege then null; end $$;
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.applications) = 0, 'tenants see no applications');
@as anon
do $$ begin
  perform public.public_action_application_save(tests.var('inv'), '{}');
  raise exception 'CHECK FAILED: anon called save directly';
exception when insufficient_privilege then null; end $$;
@as admin
select 'step 9 applications' as passed;
