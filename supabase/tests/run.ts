// Runs Purrperty's Supabase migrations in PGlite with Supabase stubs.
// Usage: deno run -A run.ts <migrations dir> [extra test .sql files...]
import { PGlite } from "npm:@electric-sql/pglite@0.2.17";
import { pg_trgm } from "npm:@electric-sql/pglite@0.2.17/contrib/pg_trgm";

const [dir, ...tests] = Deno.args;
const db = new PGlite({ extensions: { pg_trgm } });

const stubs = `
create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
grant usage on schema public to anon, authenticated, service_role;
create schema auth; create schema storage; create schema extensions; create schema realtime;
grant usage on schema auth, storage to anon, authenticated, service_role;
create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}'::jsonb, created_at timestamptz default now());
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create function auth.role() returns text language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'anon') $$;
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
create table storage.buckets (id text primary key, name text, public boolean default false, file_size_limit bigint, allowed_mime_types text[], owner uuid, created_at timestamptz default now());
create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text references storage.buckets(id), name text, owner uuid, metadata jsonb, created_at timestamptz default now());
alter table storage.objects enable row level security;
grant all on storage.objects, storage.buckets to anon, authenticated, service_role;
create function storage.foldername(name text) returns text[] language sql immutable as $$ select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'),1)-1] $$;
create publication supabase_realtime;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
`;
await db.exec(stubs);

const files = [...Deno.readDirSync(dir)].filter(f => f.name.endsWith(".sql")).map(f => f.name).sort();
for (const f of files) {
  const sql = Deno.readTextFileSync(`${dir}/${f}`)
    // Extensions PGlite loads up front, or Supabase-only ones.
    .replace(/create extension if not exists\s+"?unaccent"?[^;]*;/gi,
      () => "create or replace function public.unaccent(text) returns text language sql immutable as $$ select $1 $$; -- (stub)")
    .replace(/create extension if not exists\s+"?(pgcrypto|vector|pg_net|pg_cron|uuid-ossp)"?[^;]*;/gi, "-- (stub) extension $1;");
  try { await db.exec(sql); console.log("ok   ", f); }
  catch (e) { console.log("FAIL ", f, "\n     ", (e as Error).message); Deno.exit(1); }
}
for (const t of tests) {
  const expanded = Deno.readTextFileSync(t).replace(/^@as (user|anon|admin)\s*([0-9a-f-]*)\s*$/gm, (_m, who, id) =>
    who === "admin" ? "reset role; select set_config('request.jwt.claim.sub', '', false);"
    : who === "anon" ? "reset role; select set_config('request.jwt.claim.sub', '', false); select set_config('request.jwt.claim.role', 'anon', false); set role anon;"
    : `reset role; select set_config('request.jwt.claim.sub', '${id}', false); select set_config('request.jwt.claim.role', 'authenticated', false); set role authenticated;`);
  try { const r = await db.exec(expanded); console.log("test ", t.split("/").pop(), "passed");
        for (const x of r) for (const row of x.rows ?? []) if ("passed" in (row as object)) console.log("      ", JSON.stringify(row)); }
  catch (e) { console.log("TEST FAIL", t.split("/").pop(), "\n     ", (e as Error).message); Deno.exit(1); }
}
