-- Step 3: condition reports.
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into public.inspections (id, organization_id, property_id, unit_id, lease_id, kind, status, findings) values
  ('55555555-0000-0000-0000-000000000001', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b001',
   '33333333-0000-0000-0000-000000000001', 'move_in', 'in_progress', '[{"id":"f1","area":"Kitchen · Floors","severity":"ok"}]'),
  ('55555555-0000-0000-0000-000000000002', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b002',
   '33333333-0000-0000-0000-000000000002', 'move_out', 'in_progress', '[]'),
  ('55555555-0000-0000-0000-000000000003', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b001',
   null, 'routine', 'completed', '[]'),
  ('55555555-0000-0000-0000-000000000004', gen_random_uuid(), 'aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b001',
   '33333333-0000-0000-0000-000000000001', 'move_in', 'scheduled', '[]');
select tests.check((select count(*) from public.inspections) = 4, 'staff see all four');
do $$ begin
  insert into public.inspections (property_id, unit_id, lease_id, kind) values
    ('aaaaaaaa-0000-0000-0000-00000000a001', 'aaaaaaaa-0000-0000-0000-00000000b001', '33333333-0000-0000-0000-000000000003', 'move_in');
  raise exception 'CHECK FAILED: lease from another building accepted';
exception when check_violation then null; end $$;

@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.inspections) = 0, 'Org B sees none');

@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from public.inspections) = 1, 'T1 sees only the in-progress move-in on their lease (not routine, not scheduled)');
update public.inspections set findings = '[]' where id = '55555555-0000-0000-0000-000000000001';
select tests.check((select jsonb_array_length(findings) from public.inspections where id = '55555555-0000-0000-0000-000000000001') = 1, 'tenant can''t edit findings');
do $$ begin
  perform public.sign_inspection_as_tenant('55555555-0000-0000-0000-000000000001', 'Tara One', null,
    'bbbbbbbb-0000-0000-0000-0000000000bb/55555555-0000-0000-0000-000000000001/tenant-signature-x.png');
  raise exception 'CHECK FAILED: signature path from another org accepted';
exception when insufficient_privilege then null; end $$;
select tests.check(public.sign_inspection_as_tenant('55555555-0000-0000-0000-000000000001', 'Tara One', 'Small scratch by the door was already there.',
  'aaaaaaaa-0000-0000-0000-0000000000aa/55555555-0000-0000-0000-000000000001/tenant-signature-x.png') is not null, 'T1 signs');
do $$ begin
  perform public.sign_inspection_as_tenant('55555555-0000-0000-0000-000000000001', 'Tara One');
  raise exception 'CHECK FAILED: signed twice';
exception when raise_exception then null; end $$;
do $$ begin
  perform public.sign_inspection_as_tenant('55555555-0000-0000-0000-000000000002', 'Tara One');
  raise exception 'CHECK FAILED: signed someone else''s report';
exception when insufficient_privilege then null; end $$;

@as user 11111111-0000-0000-0000-000000000003
select tests.check((select count(*) from public.inspections) = 1, 'past tenant T3 still sees their move-out report');
select tests.check(public.sign_inspection_as_tenant('55555555-0000-0000-0000-000000000002', 'Pat Past') is not null, 'past tenant signs move-out');

-- Signed findings are frozen, even for staff; staff can still counter-sign.
@as user aaaaaaaa-0000-0000-0000-000000000001
do $$ begin
  update public.inspections set findings = '[]' where id = '55555555-0000-0000-0000-000000000001';
  raise exception 'CHECK FAILED: staff changed signed findings';
exception when raise_exception then null; end $$;
update public.inspections set staff_signed_at = now(), staff_signer_name = 'Owner A', status = 'completed', completed_at = now()
  where id = '55555555-0000-0000-0000-000000000001';
select tests.check((select status from public.inspections where id = '55555555-0000-0000-0000-000000000001') = 'completed', 'staff counter-sign completes it');
select tests.check((select signed_findings_hash from public.inspections where id = '55555555-0000-0000-0000-000000000001') ~ '^[0-9a-f]{64}$', 'signed hash kept');

-- Storage: who may read and write report files.
@as admin
insert into storage.objects (bucket_id, name) values
  ('inspections', 'aaaaaaaa-0000-0000-0000-0000000000aa/55555555-0000-0000-0000-000000000001/kitchen.jpg'),
  ('inspections', 'aaaaaaaa-0000-0000-0000-0000000000aa/55555555-0000-0000-0000-000000000003/routine.jpg');
@as user 11111111-0000-0000-0000-000000000001
select tests.check((select count(*) from storage.objects where bucket_id = 'inspections') = 1, 'T1 reads only their report''s file');
do $$ begin
  insert into storage.objects (bucket_id, name) values
    ('inspections', 'aaaaaaaa-0000-0000-0000-0000000000aa/55555555-0000-0000-0000-000000000004/photo.jpg');
  raise exception 'CHECK FAILED: tenant uploaded a photo';
exception when insufficient_privilege then null; end $$;
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from storage.objects where bucket_id = 'inspections') = 0, 'Org B reads no files');
@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select count(*) from storage.objects where bucket_id = 'inspections') = 2, 'staff read both');
@as admin
select 'step 3 condition reports' as passed;
