-- Step 10: screening. Builds on t08's applications (Lena Park: approved,
-- Omar Haddad: declined, in progress).
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into tests.vars select 'lena', id::text from public.application_people where name = 'Lena Park';
insert into tests.vars select 'omar', id::text from public.application_people where name = 'Omar Haddad';
do $$ begin
  perform public.request_screening(tests.var('omar')::uuid, array['credit']::screening_check[], 'applicant');
  raise exception 'CHECK FAILED: screened an incomplete application';
exception when raise_exception then null; end $$;
do $$ begin
  perform public.request_screening(tests.var('lena')::uuid, array[]::screening_check[], 'applicant');
  raise exception 'CHECK FAILED: no checks accepted';
exception when raise_exception then null; end $$;
insert into tests.vars select 'req', public.request_screening(tests.var('lena')::uuid, array['credit', 'tenant_records', 'credit']::screening_check[], 'applicant')::text;
select tests.check((select cardinality(checks) from public.screening_requests) = 2, 'checks de-duplicated');
select tests.check((select provider from public.screening_requests) = 'certn', 'default provider');
do $$ begin
  perform public.request_screening(tests.var('lena')::uuid, array['criminal']::screening_check[], 'landlord');
  raise exception 'CHECK FAILED: two open requests for one person';
exception when raise_exception then null; end $$;
do $$ begin
  update public.screening_requests set status = 'complete';
  if found then raise exception 'CHECK FAILED: staff wrote a result'; end if;
end $$;
select tests.check((select status from public.screening_requests) = 'requested', 'staff can''t write status');

@as admin
set role service_role;
select public.record_screening_invite(tests.var('req')::uuid, 'case-123', 'https://example.certn.co/invite/abc');
select tests.check((select status from public.screening_requests) = 'invited', 'invited');
select tests.check((public.public_page_application(
  (select v from tests.vars where k = 'inv'), '{}') -> 'screenings' -> 0 ->> 'invite_url') = 'https://example.certn.co/invite/abc',
  'applicant sees where to consent');
select tests.check(public.record_screening_event('certn', 'ev1', 'case-123', 'in_progress'), 'event applied');
select tests.check(not public.record_screening_event('certn', 'ev1', 'case-123', 'in_progress'), 'retry ignored');
select tests.check(not public.record_screening_event('certn', 'ev2', 'case-999', 'complete'), 'unknown case ignored');
select public.record_screening_event('certn', 'ev3', 'case-123', 'complete',
  '[{"check":"credit","outcome":"clear","score":712},{"check":"tenant_records","outcome":"not_available"}]', 'org/req.pdf');
select tests.check((select status from public.screening_requests) = 'complete', 'complete');
select tests.check(not public.record_screening_event('certn', 'ev4', 'case-123', 'in_progress'), 'no going backwards');
select tests.check((select jsonb_array_length(results) from public.screening_requests) = 2, 'results stored');
select tests.check((public.public_page_application((select v from tests.vars where k = 'inv'), '{}') -> 'screenings' -> 0 ? 'results') = false,
  'applicant page never shows results');
-- Document check columns, written by the server.
select public.record_document_check((select id from public.application_documents limit 1), 'looks_ok', 'No signs of editing');
select tests.check((select check_status from public.application_documents limit 1) = 'looks_ok', 'document check recorded');
-- Plan rule.
select tests.check(not public.org_has_premium('aaaaaaaa-0000-0000-0000-0000000000aa'), 'starter plan isn''t Premium');
reset role;

@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select count(*) from public.screening_requests where status = 'complete') = 1, 'staff see the result');
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.screening_requests) = 0, 'Org B sees no screening');
do $$ begin
  perform public.request_screening(tests.var('lena')::uuid, array['credit']::screening_check[], 'applicant');
  raise exception 'CHECK FAILED: Org B screened Org A''s applicant';
exception when insufficient_privilege then null; end $$;
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.screening_requests) = 0, 'tenants see no screening');
@as anon
do $$ begin
  perform public.record_screening_event('certn', 'x', 'case-123', 'complete');
  raise exception 'CHECK FAILED: anon recorded a result';
exception when insufficient_privilege then null; end $$;
@as admin
select 'step 10 screening' as passed;
