-- Step 2: Home Guide.
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into public.home_guide_entries (id, organization_id, property_id, unit_id, section, title, body, is_private) values
  ('44444444-0000-0000-0000-000000000001', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', null, 'garbage', 'Garbage day', 'Tuesday night, bins by the side door.', false),
  ('44444444-0000-0000-0000-000000000002', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', null, 'rules', 'Front door code', '4821#', true),
  ('44444444-0000-0000-0000-000000000003', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b001', 'internet', 'Wi-Fi', 'MapleCourt-101 / purr-purr-42', true),
  ('44444444-0000-0000-0000-000000000004', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b002', 'appliances', 'Dishwasher', 'Rinse aid on the left.', false);
select tests.check((select count(*) from public.home_guide_entries where organization_id = 'aaaaaaaa-0000-0000-0000-0000000000aa') = 4, 'org stamped from the session, not the client');
do $$ begin
  insert into public.home_guide_entries (property_id, unit_id, title) values
    ('aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b003', 'Wrong building');
  raise exception 'CHECK FAILED: unit from another property accepted';
exception when check_violation then null; end $$;

@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.home_guide_entries) = 0, 'Org B sees none of A''s guide');

@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.home_guide_entries) = 3, 'T1 sees building + own unit (3)');
select tests.check(not exists (select 1 from public.home_guide_entries where unit_id = 'aaaaaaaa-0000-0000-0000-00000000b002'), 'T1 can''t see unit 102');
update public.home_guide_entries set body = 'hacked' where id = '44444444-0000-0000-0000-000000000001';
select tests.check((select body from public.home_guide_entries where id = '44444444-0000-0000-0000-000000000001') <> 'hacked', 'tenant can''t edit the guide');

@as user 11111111-0000-0000-0000-000000000002
select tests.check((select count(*) from public.home_guide_entries) = 3, 'roommate T2 sees the same 3');

@as user 11111111-0000-0000-0000-000000000003
select tests.check((select count(*) from public.home_guide_entries) = 0, 'past tenant T3 sees nothing, not even the door code');

@as user 11111111-0000-0000-0000-000000000004
select tests.check((select count(*) from public.home_guide_entries) = 0, 'Birch House tenant sees nothing of Maple Court');

-- Asking.
@as user 11111111-0000-0000-0000-000000000001
select tests.check(public.ask_home_guide('aaaaaaaa-0000-0000-0000-00000000b001', 'When is garbage day?', '44444444-0000-0000-0000-000000000001') is not null, 'T1 asks');
select public.ask_home_guide('aaaaaaaa-0000-0000-0000-00000000b001', 'Can I paint my bedroom?');
-- An entry from another unit can't be claimed as the answer.
select public.ask_home_guide('aaaaaaaa-0000-0000-0000-00000000b001', 'How does the dishwasher work?', '44444444-0000-0000-0000-000000000004');
select tests.check((select count(*) from public.home_guide_questions where status = 'forwarded') = 2, 'unanswered and foreign-answer questions are forwarded');
do $$ begin
  perform public.ask_home_guide('aaaaaaaa-0000-0000-0000-00000000b002', 'Is this mine?');
  raise exception 'CHECK FAILED: asked about someone else''s unit';
exception when insufficient_privilege then null; end $$;
do $$ begin
  insert into public.home_guide_questions (property_id, question) values ('aaaaaaaa-0000-0000-0000-00000000a001', 'direct insert');
  raise exception 'CHECK FAILED: tenant inserted a question directly';
exception when insufficient_privilege then null; end $$;

-- AI context: never private entries.
select tests.check((select count(*) from public.home_guide_ai_context('aaaaaaaa-0000-0000-0000-00000000b001')) = 1, 'AI context holds only the non-private entry');
select tests.check(not exists (select 1 from public.home_guide_ai_context('aaaaaaaa-0000-0000-0000-00000000b001') where body like '%purr-purr%' or body like '%4821%'), 'no passwords or codes in AI context');

@as user 11111111-0000-0000-0000-000000000003
do $$ begin
  perform public.ask_home_guide('aaaaaaaa-0000-0000-0000-00000000b002', 'Still here?');
  raise exception 'CHECK FAILED: past tenant asked';
exception when insufficient_privilege then null; end $$;
select tests.check((select count(*) from public.home_guide_ai_context('aaaaaaaa-0000-0000-0000-00000000b002')) = 0, 'past tenant gets no AI context');

@as user 11111111-0000-0000-0000-000000000002
select tests.check((select count(*) from public.home_guide_questions) = 0, 'roommate doesn''t see T1''s questions');

@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.home_guide_questions) = 0, 'Org B sees no questions');
select tests.check((select count(*) from public.home_guide_ai_context('aaaaaaaa-0000-0000-0000-00000000b001')) = 0, 'staff of another org get no AI context');

@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select count(*) from public.home_guide_questions) = 3, 'staff see all three questions');
update public.home_guide_questions set status = 'added_to_guide' where question = 'Can I paint my bedroom?';
select tests.check(exists (select 1 from public.home_guide_questions where status = 'added_to_guide'), 'staff triage a question');

-- Soft delete hides an entry from tenants only.
update public.home_guide_entries set deleted_at = now() where id = '44444444-0000-0000-0000-000000000001';
select tests.check((select count(*) from public.home_guide_entries) = 4, 'staff still see deleted rows');
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.home_guide_entries) = 2, 'deleted entry gone for the tenant');
@as admin
select 'step 2 home guide' as passed;
