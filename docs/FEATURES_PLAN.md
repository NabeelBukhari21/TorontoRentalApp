# Missing features — build plan

The six features the app is missing, in build order. Each step builds on the one
before it, ships on its own and is committed separately.

The same architecture applies throughout: a `Draft` struct and repository
methods in `Core/Protocols`, the in-memory implementation over `FakeBackend`, an
`@Observable @MainActor` view model and native SwiftUI screens (Form/List,
system toolbars). Server tables for leases, payments and maintenance already
exist in `supabase/migrations`, so Supabase repositories can be added later
without changing any caller.

Local writes publish on `SyncEngine.publishLocalChange(_:)`. The server's echo
of a device's own write is suppressed, so this is what lets other screens on
the same device (inbox, Home) refresh after a sheet saves.

## 1. New maintenance request form
- `MaintenanceRequestDraft`: property, unit, title, details, category,
  priority, photos, permission to enter and preferred time.
- `MaintenanceRepositoryProtocol.create(_:)` returns the new ticket.
- `MaintenanceTicket.ai` becomes optional. A new request has no AI analysis
  until the AI layer runs, and the UI doesn't pretend otherwise.
- Form: property and unit pickers (the tenant is filled in from the unit),
  category, priority, up to 6 photos (PhotosPicker) and access. The footer
  notes the Ontario RTA 24-hour entry notice.

## 2. Lease renewal and move
- `LeaseRenewalDraft`: new end date, new rent and term kind (fixed or
  month-to-month).
  - Shows the Ontario rent-increase guideline (2.5% for 2024 and 2025,
    2.1% for 2026) and warns when the increase exceeds it. For a year the
    table doesn't cover, it says so instead of guessing.
  - The guideline applies to units first occupied before 15 Nov 2018; newer
    units are exempt, so this is a warning, never a block.
- `UnitTransferDraft`: target unit, move date and rent.
- Both go in `TenantRepositoryProtocol`, and both are reachable from tenant
  detail.
- Renewal creates a new lease row and links the old one through
  `renewedIntoLeaseID`, as the domain already models it.

## 3. Rent collection and payments
- `PaymentRepositoryProtocol`:
  - rent roll for the month (due, paid, partial, overdue)
  - ledger per tenant
  - record a payment (e-Transfer, cheque, cash, PAD or card, with a
    reference)
  - send a reminder
  - summary (expected, collected, outstanding)
- A "Rent" screen opens from Home's Collect action, and from the toolbar
  menu.
- Also: rent still owing from earlier months on the roll; tenant
  ledger with running balance and shareable receipts (RTA s. 109); share
  sheet for reminders when there's no message thread; Home's "Rent
  Collected" reads the same roll. Late fees replaced with the Ontario
  NSF charge (max $20) — see `20261019000100_nsf_fee.sql`.
- Recording a payment is manual reconciliation. Real money movement needs a
  payment processor and a server, which is out of scope. The UI never claims
  money was moved.

## 4. Tenant portal
- A tenant session gets its own shell, `TenantRootView`, with these tabs:
  - **Home**: rent due, lease summary and open requests
  - **Requests**: reuses the step 1 form, locked to their unit
  - **Payments**: their ledger from step 3, plus how to pay
  - **Messages**: their conversation with the manager
- `SessionViewModel` routes by role. The staff UI is never shown to tenants.

## 5. Vendor experience
- A vendor session gets `VendorRootView` with two tabs:
  - **Jobs**: assigned work orders. A vendor can accept a job, schedule it,
    mark it done and add notes or photos.
  - **Messages**
- It reuses the maintenance repository with vendor-scoped queries.

## 6. System surfaces (redesign Phase 4)
These need targets and capabilities added in Xcode. The click-by-click steps
are given when we get there, because `project.pbxproj` is never edited by hand.
- Push: APNs capability, a registration hook into
  `NotificationRepository.registerDevice`, and notification actions.
- Widgets: rent collected, open requests and urgent count.
- Live Activity: a maintenance visit in progress.
- Siri and Shortcuts: App Intents for "New maintenance request",
  "Rent status" and "Record payment".

Status:
- Siri and Shortcuts — done (`Core/Intents`).
- Widgets — done. `PurrpertyWidgets` target: Rent and Repairs widgets
  (Home Screen small/medium, Lock Screen accessories). The app writes a
  `PortfolioSnapshot` to the App Group (`Core/SystemSurfaces/
  WidgetSnapshotPublisher`) for staff only and clears it on sign-out or
  when a tenant/vendor signs in. Code shared by both targets lives in
  `Shared/PurrpertyShared.swift`.
- Live Activity — done. `RepairVisitAttributes`; a booked visit can be
  shown on the Lock Screen and in the Dynamic Island from the staff,
  tenant and vendor request screens. It updates when the time changes
  and shows "Fixed" when the job is marked done.
- Visit reminders — done, as local notifications one hour before a
  booked visit (`RepairVisitTracker`), opening the request when tapped.
- Remote push — blocked: the APNs capability needs a paid Apple
  Developer Program team. The free Personal Team can't add it. The
  client side (`PushService`) is already in place for when it can.

---

# Round 2 — Everything TurboTenant does, built for Ontario

Goal: every feature in TurboTenant's list, done better, in Purrperty's
manga style, and ready for Supabase. Supabase is switched on at the end;
until then every feature runs on the in-memory graph, as today.

Decisions (2026-11-30):
- **Pricing:** core is free; pro is Premium (see "Gating" below).
- **Partners:** each outside company sits behind a provider protocol. The
  app ships a working mock; a Supabase Edge Function is written for a
  named default provider. Nothing is sent anywhere until keys are added.
- **Autopilot** (TurboTenant's staff managing the unit): not built.
- **Onboarding is untouched**, as always.

## What "ready for Supabase" means, for every step
1. **Domain model** in `Domain/` whose `CodingKeys` match the columns,
   so PostgREST rows decode with no mapping layer (existing rule).
2. **Migration** in `supabase/migrations/` (one file per step, dated):
   tables with `organization_id`, the `force_org_id()` trigger,
   soft-delete, `version` for optimistic writes, indexes, and **RLS**
   using the existing helpers (`current_org_id()`, `is_staff()`,
   `can_manage_portfolio()`, `current_tenant_id()`,
   `current_vendor_id()`). Realtime publication where a screen listens.
   Storage buckets with their own policies for files.
3. **Protocol** in `Core/Protocols/Repositories`, an **InMemory**
   implementation over `FakeBackend` (seeded Toronto demo data, edits kept
   per workspace with `@WorkspaceLocal(saved:)`), and a **Supabase**
   implementation wired into `AppContainer.supabaseGraph`.
4. **Edge Functions** for anything secret or trusted: partner calls,
   webhooks (signature-verified), anything that moves money or decides
   access. The app holds the anon key only; functions read their secrets
   from `supabase secrets`.
5. **Public web pages** (applicants, guest signers and inspectors don't
   have the app): one Edge Function, `public-pages`, renders the listing
   page, application form, showing booking, signing page and guest
   inspection from the database via short-lived share tokens and
   `security definer` RPCs. No second web app to host.

Checks per step:
- build with no new warnings
- screenshots on the simulator
- `deno check` on every function
- the SQL can't be run here (no Postgres); it gets read through against
  the existing migrations, and run for real when Supabase is added

## Gating (Premium)
`Entitlement` gains the pro cases; screens use one `premiumGate(_:)`
modifier that opens the paywall. `paywallEnforced` stays off in DEBUG.
- **Free:** listings and listing page, leads, pre-screen, showings,
  applications, screening (the applicant pays), lease builder,
  e-signatures, condition reports, Home Guide, rent tracking and
  reminders, maintenance, messages, team (2 seats).
- **Premium:** accounting reports and the T776 packet, CCA and loans,
  bank feeds, payout accounts, document fraud checks, listing phone
  numbers, guest inspectors, AI writing (listing text, replies), more
  seats, tenants pay with no fee.

## Default providers (swappable)
| Need | Default | Notes |
|---|---|---|
| Card and pre-authorized debit (PAD) payments | Stripe (Canadian PAD) | Payments confirmed by webhook only |
| Interac e-Transfer | Manual, auto-matched by reference | Partner later (VoPay/Zum Rails) |
| Screening (credit, criminal) | Certn | Applicant pays the provider |
| Document fraud check | Interface + mock | Provider picked at sign-up |
| Listing feeds | Purrperty feed endpoint | Rentals.ca, Zumper and others that take feeds; a posting kit for Kijiji and Facebook |
| Phone numbers, SMS | Twilio | |
| Email | Resend | |
| Bank feeds | Flinks | |
| Rent reporting | FrontLobby | Positive-only, tenant opt-in |
| Tenant insurance | Proof upload; partner referral link | |

## Ontario rules applied throughout
These are what make it better than TurboTenant here:
- **No late fees.** The only extra charge is NSF, max $20.
- **Rent deposit only** (last month's), plus a refundable key deposit.
  No damage or pet deposits.
- **"No pets" clauses are void** (RTA s.14).
- **No required post-dated cheques** (s.108).
- **Ontario Standard Lease (Form 2229E)** for most residential
  tenancies, plus additional terms that are checked.
- **Entry:** 24h written notice, 8 am to 8 pm (s.27); showings to new
  tenants after notice of termination (s.26).
- **Human Rights Code:**
  - no screening on family status, receipt of public assistance and
    the other protected grounds
  - income is used together with credit, history and references, not
    a rent-to-income cut-off alone (O. Reg. 290/98)
- **Tax:** CRA T776 lines and capital cost allowance (CCA), not
  Schedule E.

## Steps (each ships on its own, committed and pushed)

1. **Foundations**
   - `ProviderRegistry` and the provider protocol pattern
   - `premiumGate`
   - the `public-pages` Edge Function skeleton with share tokens
   - migration conventions doc
   - a `partner_connections` table
   - a shared webhook verifier

2. **Home Guide**
   - Per-unit guide in sections:
     - Wi-Fi, appliances, trash and recycling days, utilities, parking,
       building rules
     - emergency contacts, and who to call for what
   - Templates fill from the property.
   - Sensitive entries (Wi-Fi, door codes) are stored apart and readable
     only by that unit's tenant (RLS) and staff.
   - Tenant portal tab. Purr answers questions from the guide first
     (`HomeGuideAnswerTask`, through `ai-complete`), and shows where the
     answer came from.
   - Unanswered questions become a message to the landlord, and a
     "add this to the guide?" suggestion.

3. **Condition reports**
   - Move-in and move-out, room by room: items, condition (ok, minor,
     major, hazard, using the existing enum), notes and photos.
   - Tenant and landlord both sign.
   - At move-out, photos sit side by side with move-in.
   - The report is saved to Documents as a PDF.
   - Reuses the `inspections` domain.

4. **E-signatures**
   - A general signing engine: envelope, signers, fields, order,
     reminders.
   - Audit trail: document SHA-256, IP and time per event (server).
   - Signing happens in the app (tenant portal) or on the public signing
     page.
   - The signed PDF is sealed with a certificate page.
   - The Electronic Commerce Act (Ontario) allows it.

5. **Ontario lease builder**
   - Fills the official Standard Lease 2229E (needs the government PDF:
     I'll ask before downloading).
   - Pre-filled from the unit, tenant and rent.
   - The additional-terms checker flags void clauses: pets, deposits,
     late fees, post-dated cheques, entry.
   - Optional appendices: house rules, Home Guide link.
   - Month-to-month and room-rental terms.
   - Sent for signature through step 4.

6. **Listings**
   - Listing from a vacant unit: photos, features, rent, availability.
   - AI writes the description (Premium).
   - The Human Rights Code checker flags phrases ("adults only",
     "perfect for a professional", "no kids", "no ODSP") in any text,
     AI-written or typed.
   - Public listing page.
   - Syndication: a standard feed URL for sites that take feeds, plus a
     posting kit (copy, photos, checklist) for sites that don't.
   - Listing status and days on market.

7. **Leads and pre-screen**
   - One inbox for every inquiry (listing page, feeds, calls/SMS).
   - The landlord sets criteria once; every lead gets the same lawful
     pre-screen (move-in date, occupants, pets, smoking, income range,
     no protected grounds), with a record kept.
   - Purr summarises; it never ranks on protected grounds.
   - Listing phone number via Twilio (Premium).

8. **Showings**
   - Availability windows and a booking link; group or one-on-one.
   - For an occupied unit, the entry notice to the current tenant is
     drafted automatically (s.26/27).
   - Reminders, a Live Activity for today's showing, check-in, and
     no-show tracking.

9. **Applications**
   - The web application form, pre-filled from the lead: household,
     rental history, employment, references, custom questions.
   - Co-applicants, document upload, consent capture.
   - In-app review against the landlord's own criteria, the same for
     everyone. Decline reasons are lawful and recorded.
   - Approve leads into the lease builder.

10. **Screening**
    - Through the provider (Certn): credit, criminal, eviction-style
      records where available.
    - The applicant pays and consents.
    - The report is shown next to the criteria; Purrperty never says
      "approved".
    - Fraud check on pay stubs and bank statements (Premium, provider
      interface).

11. **Accounting**
    - Income from the rent roll; expenses with receipt capture (VisionKit
      scanner, on-device text recognition).
    - Vendor invoices from repairs flow in.
    - Categories mapped to T776 lines.
    - Profit and loss by property and month; CSV export.
    - The T776 summary is Premium.

12. **Pro accounting** (Premium)
    - Capital cost allowance (CCA) classes and schedules.
    - Mortgages and loans: interest is deductible, principal isn't.
    - Bank feeds (Flinks) with rules that auto-categorize.
    - Multiple payout accounts per property or company.
    - A tax packet for an owner or partnership (T776/T5013 notes).

13. **Online rent payments**
    - Stripe: card and pre-authorized debit, with AutoPay.
    - The tenant pays in the portal.
    - Payments are written by the webhook only, never by the phone.
    - E-Transfer stays manual, with automatic matching.
    - Reminders by push, SMS or email on a schedule the landlord sets.
      Never a late fee; N4 guidance stays.
    - Premium waives the tenant's fee.

14. **Rent reporting**
    - Tenant opt-in in the portal, positive-only, through FrontLobby.
    - The tenant can stop at any time.

15. **Insurance**
    - The tenant uploads proof (or buys through a partner link).
    - The expiry is tracked, with reminders.
    - The lease can require it as an additional term (checked).
    - A landlord insurance quote link.

16. **Maintenance, better**
    - Video in requests.
    - AI troubleshooting before a ticket, using the Home Guide.
    - Quotes from vendors, approve in the app, invoice to accounting.
    - Vendor directory and invites.

17. **Team and guests**
    - Roles scoped to properties.
    - An activity log screen (the `activities` table).
    - Guest inspector (Premium): a one-time link, like the vendor portal,
      that completes a condition report.
    - Seat limits by plan.

18. **Tenant rewards**
    - Built on the rent streak: badges and milestones in the tenant
      portal.
    - Partner perks only when a real partner exists (Purr never promises
      perks that aren't there).

19. **Wrap-up**
    - Copilot reads the new data.
    - Widgets and notifications for leads, showings, signatures and
      expiring insurance.
    - Settings ▸ Integrations shows real connection states.
    - `supabase/README.md` gets the order to run migrations and set
      secrets.
    - CLAUDE.md and the README are updated.
