# Backend tests

Run before `supabase db push`. They need only [Deno](https://deno.com).

**SQL.** Every migration runs in PGlite (Postgres in WebAssembly), with
Supabase's `auth` and `storage` schemas stubbed. Then each `t*.sql` file
checks the access rules as real roles: two organizations, staff,
tenants, anonymous visitors.

```bash
cd supabase/tests
deno run -A run.ts ../migrations fixture.sql t*.sql
```

- `@as user <uuid>`, `@as anon` and `@as admin` lines switch who is
  asking.
- `tests.check(condition, 'what')` fails the run with that message.
- PGlite has no `unaccent`; a pass-through stands in for it, so search
  tests cover structure, not accent folding.

**Edge Functions.**

```bash
deno test -A functions_test.ts
```
