-- Step 1: partners and public links.
@as user aaaaaaaa-0000-0000-0000-000000000001
do $$ begin
  perform public.issue_public_link('listing', gen_random_uuid());
  raise exception 'CHECK FAILED: issued a link for a kind with no table yet';
exception when insufficient_privilege then null; end $$;

-- Pretend every subject exists, to exercise the rest.
@as admin
create or replace function public.public_link_subject_in_org(p_kind public_link_kind, p_subject_id uuid, p_org uuid)
returns boolean language sql as $$ select true $$;

@as user aaaaaaaa-0000-0000-0000-000000000001
insert into tests.vars select 'tok', public.issue_public_link('listing', 'cccccccc-0000-0000-0000-000000000001');
select tests.check((select count(*) from public.public_links) = 1, 'A sees its link');
select tests.check(length(tests.var('tok')) = 64, 'token is 64 hex');
select tests.check((select token_hash from public.public_links) <> tests.var('tok'), 'token not stored');

-- A link can't outlive 180 days.
do $$ begin
  perform public.issue_public_link('listing', gen_random_uuid(), interval '1 year');
  raise exception 'CHECK FAILED: 1-year link';
exception when invalid_parameter_value then null; end $$;

-- B can't see or revoke A's link.
@as user bbbbbbbb-0000-0000-0000-000000000001
select tests.check((select count(*) from public.public_links) = 0, 'B sees none of A''s links');

-- Anyone with the token resolves it; garbage resolves to nothing.
@as anon
select tests.check((select organization_id from public.resolve_public_link(tests.var('tok'))) = 'aaaaaaaa-0000-0000-0000-0000000000aa', 'anon resolves the token');
select tests.check((select count(*) from public.resolve_public_link(repeat('0', 64))) = 0, 'unknown token');
select tests.check((select count(*) from public.resolve_public_link('nope')) = 0, 'malformed token');
select tests.check((select count(*) from public.public_links) = 0, 'anon reads no links');

@as user bbbbbbbb-0000-0000-0000-000000000001
select public.revoke_public_link((select id from public.public_links limit 1));
@as anon
select tests.check((select count(*) from public.resolve_public_link(tests.var('tok'))) = 1, 'B''s revoke did nothing');

@as user aaaaaaaa-0000-0000-0000-000000000001
select public.revoke_public_link((select id from public.public_links limit 1));
@as anon
select tests.check((select count(*) from public.resolve_public_link(tests.var('tok'))) = 0, 'revoked link is dead');

-- Expired links are dead.
@as user aaaaaaaa-0000-0000-0000-000000000001
insert into tests.vars select 'tok2', public.issue_public_link('listing', gen_random_uuid(), interval '1 minute');
@as admin
update public.public_links set expires_at = now() - interval '1 second' where revoked_at is null;
@as anon
select tests.check((select count(*) from public.resolve_public_link(tests.var('tok2'))) = 0, 'expired link is dead');

-- Nobody but the server writes partner rows.
@as user aaaaaaaa-0000-0000-0000-000000000001
do $$ begin
  insert into public.partner_connections (organization_id, kind, provider, status)
  values ('aaaaaaaa-0000-0000-0000-0000000000aa', 'payments', 'stripe', 'connected');
  raise exception 'CHECK FAILED: staff wrote a partner row';
exception when insufficient_privilege then null; end $$;
@as admin
insert into public.partner_connections (organization_id, kind, provider, status)
  values ('bbbbbbbb-0000-0000-0000-0000000000bb', 'payments', 'stripe', 'connected');
@as user aaaaaaaa-0000-0000-0000-000000000001
select tests.check((select count(*) from public.partner_connections) = 0, 'A doesn''t see B''s partner row');

-- Put the real subject check back.
@as admin
create or replace function public.public_link_subject_in_org(p_kind public_link_kind, p_subject_id uuid, p_org uuid)
returns boolean language plpgsql stable security definer set search_path = public as $$ begin return false; end $$;
select 'step 1 links and partners' as passed;
