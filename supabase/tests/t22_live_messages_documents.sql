-- Live data, part 4: a staff member and a tenant talk; documents are filed.
-- Uses Org H from t21 (owner Hana, tenants Tess and Nell).
@as user cdcd0000-0000-0000-0000-000000000001
insert into tests.vars select 'conv', public.conversation_with_tenant('cdcd0000-0000-0000-0000-00000000c001')::text;
select tests.check(public.conversation_with_tenant('cdcd0000-0000-0000-0000-00000000c001')::text = tests.var('conv'), 'one thread per tenant');
select tests.check((select count(*) from public.inbox() where id = tests.var('conv')::uuid) = 0, 'an empty thread stays out of the inbox');
select public.send_message(tests.var('conv')::uuid, 'The plumber comes Thursday.');

@as user cdcd0000-0000-0000-0000-000000000002
select tests.check(public.my_landlord_conversation()::text = tests.var('conv'), 'the tenant finds the same thread');
select tests.check(name = 'Org H' and unread = 1 and last_message = 'The plumber comes Thursday.', 'tenant inbox: one unread from the landlord')
  from public.inbox() where id = tests.var('conv')::uuid;
select public.mark_conversation_read(tests.var('conv')::uuid);
select tests.check(unread = 0, 'read') from public.inbox() where id = tests.var('conv')::uuid;
select public.send_message(tests.var('conv')::uuid, 'Thanks! I''ll be home.');
do $$ begin
  perform public.send_message(tests.var('conv')::uuid, '   ');
  raise exception 'CHECK FAILED: sent an empty message';
exception when invalid_parameter_value then null; end $$;

@as user cdcd0000-0000-0000-0000-000000000004
select tests.check((select count(*) from public.inbox()) = 0, 'the neighbour sees no one else''s thread');
do $$ begin
  perform public.send_message(tests.var('conv')::uuid, 'Hi');
  raise exception 'CHECK FAILED: posted into someone else''s thread';
exception when insufficient_privilege then null; end $$;

@as user cdcd0000-0000-0000-0000-000000000001
select tests.check(name = 'Tess Tenant' and context like '%Cedar Court%' and unread = 1, 'staff inbox: tenant by name, one unread')
  from public.inbox() where id = tests.var('conv')::uuid;
select tests.check((select count(*) from public.messages where conversation_id = tests.var('conv')::uuid) = 2, 'two messages');

-- Documents: filed under the organization, starred per person.
insert into public.documents (id, name, category, file_storage_path, file_name, file_kind, file_byte_size, tags)
values ('cdcd0000-0000-0000-0000-00000000f001', 'Cedar Court insurance', 'insurance',
        'cdcd0000-0000-0000-0000-0000000000cd/docs/ins.pdf', 'ins.pdf', 'pdf', 120000, '{2026}');
select tests.check(organization_id = 'cdcd0000-0000-0000-0000-0000000000cd', 'stamped with the organization')
  from public.documents where id = 'cdcd0000-0000-0000-0000-00000000f001';
select tests.check(public.toggle_document_favorite('cdcd0000-0000-0000-0000-00000000f001'), 'starred');
select tests.check(is_favorite, 'shows starred') from public.document_library where id = 'cdcd0000-0000-0000-0000-00000000f001';
select tests.check(not public.toggle_document_favorite('cdcd0000-0000-0000-0000-00000000f001'), 'unstarred');
@as user cdcd0000-0000-0000-0000-000000000002
select tests.check((select count(*) from public.document_library where id = 'cdcd0000-0000-0000-0000-00000000f001') = 0, 'tenants don''t see the library');
@as user ffffffff-0000-0000-0000-000000000001
select tests.check((select count(*) from public.document_library where id = 'cdcd0000-0000-0000-0000-00000000f001') = 0, 'nor other orgs');

@as admin
select 'live data: messages and documents' as passed;
