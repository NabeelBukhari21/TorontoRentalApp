# Purrperty — Supabase backend

Everything the app talks to, and how to stand it up.

## 1. Create the project

1. Create a project at [supabase.com/dashboard](https://supabase.com/dashboard). Pick a region near your users (`ca-central-1` for Toronto).
2. Copy the **Project URL** and the **anon public** key from Project Settings → API.

> Take the **anon** key, not the `service_role` key. The service key bypasses every policy in `03_rls.sql`, and anything shipped in an app binary should be assumed public.

## 2. Run the migrations

In order. Either paste each file into the SQL Editor, or use the CLI:

```bash
supabase link --project-ref <your-ref>
supabase db push
```

| File | What it does |
|---|---|
| `20260724000100_extensions_and_enums.sql` | `pgcrypto`, `pg_trgm`, and every enum type |
| `20260724000200_tables.sql` | 19 tables, indexes, `updated_at` triggers |
| `20260724000300_rls.sql` | Identity helpers, org stamping, RLS policies |
| `20260724000400_functions_storage_views.sql` | Signup trigger, org RPCs, storage buckets, aggregate views |
| `20260724000500_trend_rpcs.sql` | Occupancy and revenue chart functions |
| …every later file, in date order | Write path, AI, realtime, search, notifications, NSF fee |
| `20261201000100_partners_and_public_links.sql` | Round 2 foundations: partner connections, share links |
| `20261202000100_home_guide.sql` | Home Guide entries and tenant questions (current tenants only) |
| `20261203000100_condition_reports.sql` | `inspections` table, tenant sign-off (findings frozen once signed), `inspections` storage bucket |
| `20261204000100_esignatures.sql` | Signing envelopes, signers in order, append-only history, `signatures` bucket, public signing page functions |
| `20261205000100_listings.sql` | Listings, listing feeds, `listing-photos` bucket, public listing page |
| `20261206000100_leads.sql` | Leads inbox, lawful pre-screen, inquiries from the listing page, listing phone numbers |
| `20261207000100_showings.sql` | Viewing times and bookings, RTA s.26(3) checks for occupied homes (Toronto time), booking from the listing page, reminders |
| `20261208000100_applications.sql` | Applications: each adult's own part and consent, lawful questions only, files in a private bucket, decisions with lawful reasons, apply from the listing page or invite a lead |
| `20261209000100_screening.sql` | Screening through the provider (consent and payment on its page), signed and de-duplicated results, report PDFs in a private bucket, the Premium document check, `org_has_premium()` |
| `20261210000100_accounting.sql` | Expenses on T776 lines (repairs flow in by trigger, capital kept apart), income as earned (`accounting_income` view), private receipts bucket |
| `20261211000100_pro_accounting.sql` | Premium: capital assets for CCA, loans, bank feeds (connections, accounts, transactions, rules); `current_org_has_premium()` guards writes; staff can't read Flinks login ids |
| `20261212000100_online_payments.sql` | Online rent (Stripe): payment settings and reminders, payout accounts (one per property on Premium), online payments, AutoPay mandates, reminder log; `tenant_rent_options()` works out what's owed on the server; `record_online_payment()` (server only) marks rent paid once. Also lets server jobs write payments, notifications and activities (their org triggers now trust the service role) |
| `20261213000100_rent_reporting.sql` | Rent reporting, positive only: tenant opt-in with a versioned consent (`start_rent_reporting`, `stop_rent_reporting`), one queued item per month paid in full by the due date (a late month can't be stored), server-only queue and send functions |
| `20261214000100_tenant_insurance.sql` | Tenant insurance: a lease can require it (with a minimum liability); tenants hand in proof to their own folder of the private `tenant-insurance` bucket (`submit_tenant_insurance`); managers accept or ask again with a reason; `insurance_compliance` view per current lease; expiry reminders 30 and 7 days before and when it lapses |
| `20261215000100_vendor_work.sql` | Maintenance, better: request videos in the private `maintenance-media` bucket (staff, the home's tenant and the assigned vendor); vendor portal invites (one-time codes, only a hash stored; `invite_vendor`, `claim_vendor_invite`); quotes from the assigned vendor, approved or declined by managers (approval sets the estimate); the vendor's final cost (`submit_repair_invoice`) becomes an expense on completion, and staff are told if it's more than 10% over the approved quote |
| `20261216000100_team.sql` | Team: property-scoped access (`member_property_scopes`, `set_member_scope`; RESTRICTIVE policies on every table with a `property_id` and on `properties`), seats by plan (2 Free, 10 Premium; `invite_member` refuses past the limit, `current_seats()`), guest inspector links (Premium, kind `inspection`, one use: `public_page_inspection`, `public_action_inspection_submit`) |
| `20261217000100_wrap_up_notifications.sql` | Staff notifications for a new lead, a viewing booked or cancelled, a signing finished or declined, and an application handed in |
| `20261218000100_review_fixes.sql` | Typed, atomic version-checked updates; property limits on search, documents and conversations; one rent payment attempt per lease and month; legal acceptances on the server; deleting your own account |
| `20261219000100_live_tenants_leases.sql` | Live tenants and leases: `tenant_directory` and `vacant_units` views; add a tenant, renew and move, each one transaction; fixes the lease-alert trigger (text priority) and skips the alert on a move |
| `20261220000100_live_rent_roll.sql` | Live rent roll: one rule for what's owed (`lease_month_owing`), counted from when a lease was added; arrears; `record_rent_payment` (the only way the app adds a payment row); reminders noted; the tenant ledger; tenant standing from the same rule |
| `20261221000100_live_maintenance.sql` | Live maintenance for staff, tenants and vendors: `maintenance_board`; one checked function per action (report, attach photos and video, status, assign, comment, reply sent, book a visit, vendor accept, decline and done); timeline; vendors act only through functions now; tenant and vendor writes no longer blocked by the org-stamp trigger |
| `20261222000100_live_messages_documents.sql` | Live messaging (one thread per tenant; `inbox()`, send, start a thread, mark read, each checked; tenants' messages no longer blocked by the org-stamp trigger; `landlord_name` for a tenant's own landlord) and the document library (`document_library` view, per-person favourites) |
| `20261223000100_live_portals.sql` | Live portals: `my_tenant_account` and `my_vendor_account` (linked by sign-in, with the thread to their landlord), `my_participant_role`, the vendor's thread; `resolved_at` on the repair board |

Enum values are copied from the `rawValue` of the Swift `Domain` enums. **If you change one, change both** — a mismatch decodes silently to `.unknown` rather than failing loudly.

## 3. Configure the app

Create `RentalApp/RentalApp/Supabase.xcconfig` (already gitignored):

```
SUPABASE_URL = https:/$()/your-project.supabase.co
SUPABASE_ANON_KEY = eyJhbGciOi...
```

The `/$()/` is not a typo — xcconfig treats `//` as a comment, and that empty variable breaks up the sequence.

Then:

1. Project → Info → Configurations → set **Supabase.xcconfig** for Debug and Release.
2. Target → Info → add two entries: `SUPABASE_URL` = `$(SUPABASE_URL)` and `SUPABASE_ANON_KEY` = `$(SUPABASE_ANON_KEY)`.
3. Target → Info → URL Types → add scheme `rentos` (also needed for deep links and the OAuth callback).

A missing value crashes at launch with instructions rather than failing as a confusing 401 later.

## 4. Auth settings

In Authentication → Providers / URL Configuration:

- **Email**: on. Turn *Confirm email* off for development, on for production — `SupabaseAuthService.signUp` handles both (it reports "check your email" when no session comes back).
- **Redirect URLs**: add `rentos://auth-callback` and `rentos://password-reset`.
- **Apple / Google**: optional; the app's social buttons call `signInWithOAuth`.
- **MFA**: enable TOTP to exercise the `.mfaRequired` branch.

## 5. Verify

Sign up in the app. You should see:

- a row in `auth.users`, and one in `public.users` created by the `on_auth_user_created` trigger, with role `viewer` and a null `organization_id`;
- the app route to the org-setup wizard (that null org is exactly what `AuthSession.needsOrganization` keys on);
- after finishing setup, your `users` row promoted to `owner` with the new `organization_id`.

Prove RLS works — as a signed-in user in the SQL editor:

```sql
-- Should return only your own organization's rows.
select count(*) from public.properties;

-- Should return 0, not an error: the policy hides other orgs rather
-- than admitting they exist.
select count(*) from public.properties
where organization_id <> public.current_org_id();
```

And confirm the org can't be forged — this insert succeeds but the trigger rewrites the id:

```sql
insert into public.properties (organization_id, name)
values ('00000000-0000-0000-0000-000000000000', 'Forged')
returning organization_id;   -- comes back as YOUR org, not the zero uuid
```

## 6. Round 2: partners and public pages

Round 2 (docs/FEATURES_PLAN.md) adds features for people without the app
(applicants, guest signers, inspectors) and outside providers.

**Edge Functions.** Shared helpers are in `functions/_shared/`.

```bash
supabase functions deploy public-pages --no-verify-jwt   # callers are anonymous; the link token is the credential
supabase functions deploy home-guide-answer              # tenants ask Purr; uses the AI keys set for ai-complete
supabase functions deploy seal-envelope                  # seals a signed document (pdf-lib), service role inside
supabase functions deploy signature-reminders --no-verify-jwt   # call on a schedule with x-cron-secret
supabase functions deploy listing-feed --no-verify-jwt   # rental sites read ?t=<feed token>
supabase functions deploy telephony-webhook --no-verify-jwt   # Twilio calls and texts; the Twilio signature is checked
supabase functions deploy showing-reminders --no-verify-jwt   # call on a schedule with x-cron-secret
supabase functions deploy screening-request                  # staff ask for screening; opens the provider's case
supabase functions deploy screening-webhook --no-verify-jwt   # the provider's signed updates (X-Signature)
supabase functions deploy document-check                     # Premium; refused unless org_has_premium()
supabase functions deploy bank-feed                          # Premium; Flinks connect, link, sync, disconnect
supabase functions deploy stripe-connect                     # managers connect a Stripe account (Premium: one per property)
supabase functions deploy rent-checkout                      # tenants pay a month's rent or set up AutoPay
supabase functions deploy stripe-webhook --no-verify-jwt      # Stripe's signed events (Stripe-Signature)
supabase functions deploy rent-autopay --no-verify-jwt        # daily, with x-cron-secret: charges AutoPay on the due date
supabase functions deploy rent-reminders --no-verify-jwt      # daily, with x-cron-secret: rent reminders
supabase functions deploy rent-reporting --no-verify-jwt     # managers connect FrontLobby; daily with x-cron-secret: send on-time months
supabase functions deploy insurance-reminders --no-verify-jwt # daily, with x-cron-secret: insurance ending or ended
```

Listing phone numbers (Premium) need `TWILIO_AUTH_TOKEN` and
`PUBLIC_WEBHOOK_URL` (the exact URL Twilio calls, used to check its
signature). Point each number's voice and messaging webhooks at
`telephony-webhook`. Unsigned or wrongly signed requests are refused.

E-signature reminders need `CRON_SECRET`, `RESEND_API_KEY`,
`PURRPERTY_EMAIL_FROM` and `PURRPERTY_PAGES_URL`. Without them nothing is
emailed and nothing is marked as reminded. Schedule it hourly with Supabase
Cron, sending the `x-cron-secret` header.

Viewing reminders (`showing-reminders`) use the same four secrets and the
same hourly schedule. Each run emails everyone booked 1 to 24 hours out,
once, with a link to see or cancel their booking.

Screening (default Certn) needs `CERTN_API_BASE`, `CERTN_API_KEY`,
`CERTN_WEBHOOK_SECRET` and `CERTN_CHECK_TYPES` (JSON mapping `credit`,
`criminal` and `tenant_records` to Certn's check names for the account).
In Certn's Client Portal, point the webhook at `screening-webhook`; Certn
checks it with a `challenge` request first, which the function answers.
The webhook follows Certn's published reference (an `X-Signature` HMAC of
the body, `event_id`, `case_status`). Before switching screening on, check
the case and report calls in `_shared/screening.ts` (paths under
`/api/public/cases/`, the request fields, and where the invite link and
results come back) against the API reference that comes with the Certn
account: Certn's public pages don't describe them, so they're read
defensively but not confirmed. Until the secrets are set, nothing is sent
and the app says screening isn't connected.

The document check has no provider by default (`DOCUMENT_CHECK_PROVIDER`
unset): add an adapter in `_shared/screening.ts` for the one chosen.

Bank feeds (Flinks) need `FLINKS_INSTANCE` (`toolbox` for the sandbox),
`FLINKS_CUSTOMER_ID`, `FLINKS_SECRET_KEY` (only for
`GenerateAuthorizeToken`), `FLINKS_API_KEY` (the `x-api-key` for data
calls), `FLINKS_REDIRECT_URL` (an https address Flinks has whitelisted; the
app catches the redirect, so the page itself is never shown) and
`FLINKS_DEMO=true` for Flinks Capital, the test bank. The calls follow
docs.flinks.com: `GenerateAuthorizeToken` → `Authorize` (cached) →
`GetAccountsDetail`, polling `GetAccountsDetailAsync` while it answers 202,
and `DeleteCard` on disconnect. Check the token field name in
`GenerateAuthorizeToken`'s answer against the account's API reference (it
isn't shown in the public docs; `_shared/flinks.ts` accepts the likely
names). Syncing is on demand; nightly refresh and Flinks webhooks (set up
through a Flinks support ticket) can be added later.

Online rent (Stripe) needs `STRIPE_SECRET_KEY` (`sk_test_…` to start),
`STRIPE_WEBHOOK_SECRET` and `STRIPE_CONNECT_WEBHOOK_SECRET`,
`PURRPERTY_PAGES_URL` (Stripe sends people back there; the pages show
"paid", "AutoPay is on" and so on), and optionally
`PURRPERTY_PLATFORM_FEE_BPS` (Purrperty's fee in basis points, taken from
the landlord's payout; 0 on Premium, never more than 10%). In the Stripe
Dashboard, turn on Connect and Canadian pre-authorized debits (ACSS), then
add two webhook endpoints pointing at `stripe-webhook`: one for the
platform account (`checkout.session.completed`,
`checkout.session.async_payment_succeeded`/`_failed`,
`payment_intent.succeeded`/`payment_failed`) and one for connected accounts
(`account.updated`). Landlords connect Express accounts; Stripe now
suggests its Accounts v2 API for new platforms, and `createAccount` in
`_shared/stripe.ts` is the one place to change. Charges are destination
charges, so rent goes to the landlord's account and Purrperty never holds
it.

**Tenants never pay a fee.** The amount is worked out on the server from
the lease, and nothing is added to it. Paying online is optional;
e-Transfer always stays. The Landlord and Tenant Board's guide says a
landlord can't require card or automatic payments, and the RTA (s.134)
limits extra charges. AutoPay for PAD uses the mandate saved at set-up.
Reminders (`rent-reminders`) use the push, email (Resend) and SMS (Twilio)
secrets already listed; each reminder is sent once and logged.

Rent reporting (default FrontLobby, which reports to Equifax, TransUnion
and Landlord Credit Bureau) needs `FRONTLOBBY_API_BASE`,
`FRONTLOBBY_API_KEY` and `CRON_SECRET`; schedule `rent-reporting` daily
with the `x-cron-secret` header. FrontLobby has no public API reference:
integrations are set up with FrontLobby, which gives the address, the key
and the fields. The request is kept in one function, `frontLobbyBody` in
`_shared/rent_reporting.ts`; match it to their spec before switching it on.
Purrperty's rules hold whatever the provider does: only the tenant can opt
in (in their portal, after reading what's shared) or out, only months paid
in full by the due date are queued and sent (checked in SQL and again in
the function), and stopping withdraws anything unsent. FrontLobby also asks
each tenant to verify their identity and confirm on its own page once.

Tenant insurance reminders (`insurance-reminders`) use `CRON_SECRET`, and
`RESEND_API_KEY` + `PURRPERTY_EMAIL_FROM` for email; schedule it daily. The
tenant's "Get a quote" button opens APOLLO's Ontario tenant insurance page;
put a partner referral link in the app target's Info as
`PURRPERTY_TENANT_INSURANCE_URL` to replace it. A landlord insurance quote
link shows only when `PURRPERTY_LANDLORD_INSURANCE_URL` is set (no partner
yet). Any insurer's proof is accepted.

`home-guide-answer` reads `PURRPERTY_AI_VENDOR` (`anthropic`, `openai` or
`gemini`; default `anthropic`). It never sends private guide entries to a
provider, and the landlord's AI budget applies.

Provider keys are function secrets (`supabase secrets set …`), never app
settings. Each step lists the ones it needs.

**Public pages.** Supabase serves HTML from functions on its own domain as
plain text, so the pages are static files in `web/pages/`:

1. Put your project URL and anon key in `web/pages/config.js`.
   The anon key is public by design.
2. Host the folder on any static host. GitHub Pages works.
3. Add `PURRPERTY_PAGES_URL` to the app target's Info, e.g.
   `https://<you>.github.io/purrperty-pages/`.

Until then the app shows share links as **Preview** only, never as links
that work for someone else.

Links look like `<pages URL>#<token>`. The part after `#` never reaches a
server, so tokens stay out of logs. Only a SHA-256 of each token is stored.

**Testing the SQL.** Every migration and its access rules were run in
PGlite (Postgres in WebAssembly) with stubbed `auth` and `storage` schemas
before commit. Run them for real once with `supabase db push`.

## Setting it all up, in order

A checklist for going live. Each item points to the section with the details.

1. **Project.** Create it and copy the URL and anon key (section 1).
2. **Migrations.** `supabase db push` runs every file in date order
   (section 2). Then run the SQL tests once against the real database
   (below).
3. **App.** Put the URL and anon key in `Supabase.xcconfig` (gitignored;
   section 3) and set the Auth settings (section 4).
4. **Secrets.** Set what each feature needs with
   `supabase secrets set NAME=value` (table below). Features whose
   secrets are missing say "not connected" in the app; nothing breaks.
5. **Edge Functions.** Deploy them all (section 6), including `delete-account` (in-app account deletion, which Apple requires). The webhook, cron and
   public-page functions use `--no-verify-jwt` and check their own
   signatures or secrets.
6. **Schedules.** In Supabase Cron, call each daily or hourly job with the
   `x-cron-secret` header: `signature-reminders` and `showing-reminders`
   (hourly); `rent-autopay`, `rent-reminders`, `rent-reporting` and
   `insurance-reminders` (daily, early morning Toronto time).
7. **Webhooks.** Stripe: two endpoints to `stripe-webhook` (platform and
   Connect). Certn: `screening-webhook`. Twilio: each listing number's
   voice and messaging webhooks to `telephony-webhook`.
8. **Public pages.** Host `web/pages/` and put its address in
   `PURRPERTY_PAGES_URL` (secret) and in the app's Info (section 6).
9. **Push.** APNs needs a paid Apple Developer team.
10. **Check.** Sign up, create a property, share a listing link, and open
    Settings ▸ Integrations to see what's connected.

| Secret | For | Needed by |
|---|---|---|
| `CRON_SECRET` | Scheduled jobs | every reminder and daily job |
| `PURRPERTY_PAGES_URL` | Links in emails and Stripe returns | reminders, `stripe-connect`, `rent-checkout` |
| `RESEND_API_KEY`, `PURRPERTY_EMAIL_FROM` | Email | reminders |
| `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN`, `TWILIO_FROM`, `PUBLIC_WEBHOOK_URL` | Texts and listing phone numbers | `rent-reminders`, `telephony-webhook` |
| `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY`, `APNS_BUNDLE_ID` | Push notifications | `send-push` |
| `ANTHROPIC_API_KEY` (or `OPENAI_API_KEY`, `GEMINI_API_KEY` with `PURRPERTY_AI_VENDOR`) | AI | `ai-complete`, `home-guide-answer` |
| `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `STRIPE_CONNECT_WEBHOOK_SECRET`, optional `PURRPERTY_PLATFORM_FEE_BPS` | Online rent | `stripe-connect`, `rent-checkout`, `stripe-webhook`, `rent-autopay` |
| `CERTN_API_BASE`, `CERTN_API_KEY`, `CERTN_WEBHOOK_SECRET`, `CERTN_CHECK_TYPES` | Screening | `screening-request`, `screening-webhook` |
| `DOCUMENT_CHECK_PROVIDER` | Document fraud check (Premium) | `document-check` |
| `FLINKS_INSTANCE`, `FLINKS_CUSTOMER_ID`, `FLINKS_SECRET_KEY`, `FLINKS_API_KEY`, `FLINKS_REDIRECT_URL` | Bank feeds (Premium) | `bank-feed` |
| `FRONTLOBBY_API_BASE`, `FRONTLOBBY_API_KEY` | Rent reporting | `rent-reporting` |

`SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` are set
by Supabase itself. Provider details still to confirm against each
provider's own API reference before switching on: Certn's case and report
fields, Flinks's token field, FrontLobby's integration fields, and
Stripe Express versus Accounts v2 (each noted in section 6).

**Testing the SQL locally.** `supabase/tests/run.ts` runs every migration
and test in PGlite (Postgres in WebAssembly) with stubbed `auth` and
`storage` schemas:

```bash
cd supabase/tests
deno run -A run.ts ../migrations fixture.sql t*.sql
deno test -A functions_test.ts
```

## Security model

- **The client is assumed hostile.** The anon key is public by design; every table is behind RLS and grants nothing on its own.
- **`organization_id` is never accepted from the client.** A `BEFORE INSERT` trigger overwrites it with `current_org_id()`, so a forged value is ignored rather than merely rejected.
- **Roles are server-side.** `users.role` is set by `create_organization()` and `set_member_role()`; the latter is owner-only and refuses to demote the last owner. Nothing in `raw_user_meta_data` influences authorization.
- **The app's `AppRole` is computed, not stored.** `current_app_role()` derives it from the rows that actually grant access, so the UI can't drift from what RLS will allow.
- **Storage is private.** All four buckets are non-public; access is by signed URL, and object paths must begin with the caller's organization id.
- **Internal maintenance notes** (`is_internal`) are filtered by policy, not by the client — a hand-written REST call can't read them either.
- **Notifications have no INSERT policy.** Only triggers and service-role functions create them, so one user can't spam another's feed.

## Status

| Domain | Backend |
|---|---|
| Authentication, MFA, biometrics | Supabase |
| Organization creation, membership, team access and seats | Supabase |
| Properties, Units | Supabase |
| Round 2: listings, leads, showings, applications, screening, e-signatures, condition reports, Home Guide, accounting, bank feeds, online rent, rent reporting, tenant insurance, vendor quotes and invites | Supabase repositories written; RLS and functions tested in PGlite |
| Tenants and leases | Supabase (`SupabaseTenantRepository`) |
| Rent roll, recorded payments, ledger | Supabase (`SupabasePaymentRepository`) |
| Maintenance (with photos and video in storage) | Supabase (`SupabaseMaintenanceRepository`) |
| Messaging and documents | Supabase (`SupabaseMessageRepository`, `SupabaseDocumentRepository`) |
| Tenant and vendor portals | Supabase (`SupabaseTenantPortalRepository`, `SupabaseVendorPortalRepository`) |
| Home and Copilot | Built from the live repositories (`LiveDashboardRepository`, `LiveCopilotRepository`) |
| Profile, preferences, billing (StoreKit) | still in-memory |

The remaining repositories are swapped one line at a time in `AppContainer.supabaseGraph()`. `AppContainer.live(backend: .inMemory)` still returns the full mock graph, and previews always use it.
