# Purrperty — project guide for Claude

Purrperty (formerly RentOS) is a native iOS property-management app for
Toronto landlords and property managers. Purr is the cat mascot, who lives
inside the name the way Duo lives inside Duolingo. The style is bright and
colourful, for students, on a white background.

## Role and standards
- Act as lead staff iOS engineer and principal product designer.
- Use clean architecture, MVVM, SOLID principles, reusable components and
  Apple's Human Interface Guidelines. No quick hacks or temporary fixes.
- For any new feature, think through the architecture first and explain
  the plan, then build production-quality code.
- Don't over-engineer, but keep the planned scope in mind: AI,
  properties, tenant portal, maintenance, messaging, payments,
  notifications, analytics and auth.

## Project facts
- Xcode project: `RentalApp/RentalApp.xcodeproj`. Sources:
  `RentalApp/RentalApp/`.
- The folder is a file-system-synchronised group, so new files join the
  target automatically. **Never edit `project.pbxproj` by hand** unless a
  build setting truly requires it.
- Schemes:
  - `RentalApp` launches normally (a restored session goes straight to
    Home).
  - `RentalApp (Onboarding)` passes `-PurrpertyStartAt onboarding`, so
    the app opens at onboarding. Also supported: `login` and
    `gettingStarted` (first property → notifications → paywall, using the
    stored session), `home` (demo owner), `tenant` (demo tenant portal),
    `vendor` (demo vendor portal) and `newOwner` (a fresh owner with an
    empty organization, for first-run states). This works in
    DEBUG builds only; see `Core/Diagnostics/DebugLaunchOverride.swift`.
- Deployment target: iOS 26.4. Default simulator: iPhone 17 Pro. Physical
  device: iPhone 15 Pro Max.
- Swift settings: `SWIFT_VERSION = 5.0`, Approachable Concurrency,
  `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`, and
  `MemberImportVisibility`. Every file must import the modules it uses:
  `OSLog` wherever `AppLog` is used, `Combine` for `.onReceive`
  publishers, `AVFoundation`, `UIKit` and so on.
- There is no test target yet.
- Bundle ID: `Seneca.Syed.RentalApp`.

## Architecture
- MVVM with `@Observable` `@MainActor` view models. Views never call
  repositories directly.
- DI goes through `AppContainer` (`Core/DI`), which has three graphs:
  `supabase`, `inMemory` and `preview`.
  - `live()` falls back to `inMemory` when Supabase isn't configured, so
    the app runs on mock data (`FakeBackend/`) until it is.
  - Previews use `.preview` automatically.
- `SessionViewModel` is the single owner of "where am I?"
  (`AuthState`: checking → onboarding → unauthenticated → MFA → org setup
  → authenticated).
- Folder layout:
  - `Features/<Feature>/`, each with a `Components/` subfolder
  - `Components/` for shared UI: Mascot, Brand, Media, Core
  - `DesignSystem/` for tokens
  - `Core/` for infrastructure
  - `Domain/`, `Models/`, `Repositories/`, `Services/`, `Supabase/`
- Release infrastructure:
  - consent-gated `AnalyticsService` (typed `AnalyticsEvent`)
  - `CrashReporter` (async-signal-safe)
  - `FeatureFlagStore`
  - `LegalGate`
  - `EntitlementStore` (StoreKit scaffold)
  - `KeychainSessionStore`
  - `AppLog` (OSLog categories)

## Design system: always use tokens, never hardcoded colours
- Glass goes through `dsGlass` / `dsFrost` (`DSGlass.swift`), never
  `.glassEffect` directly, so Reduce glass effects and Reduce
  Transparency turn it solid.
- Palette (from Classic Purr; values and measured ratios in `DSColors`):
  - bg #FFFFFF, surface cream #FFF6EC, ink #2B1712, secondary #765A52
  - primary cherry #CC2E2E (dark #D63535); red text uses `brandInk`,
    gradient ends under white text use `brandDeep`, white-on-red danger
    uses `dangerFill`
  - gold #F2B83A, blush #F07870, mint #2ED8A3, sky #4DA8FF
- Use `DS.Colors`, `DS.Gradients`, `DS.Spacing` (radii 10/14/20/26/32),
  `DS.Shadows`, `DS.Motion` and `DS.Icons`.
- Accents have `.fill` and `.ink` pairs. Use the **ink** variant for text
  on light backgrounds; all text must pass WCAG AA.
- `textOnBrand` is adaptive.
- The theme is light by default and dark mode is supported. Respect
  Reduce Motion everywhere.
- Brand: `PurrpertyLogoMark`, `PurrpertyLogoTile` and `PurrpertyWordmark`
  in `Components/Brand/PurrpertyLogo.swift`. Their fixed palette is
  `PurrpertyBrand`.

## Manga look (the app-wide style)
- Every screen is drawn as a manga page (`Components/Manga`): paper
  panels with an ink edge and a hard shadow (`inkPanel(lift:)`: soft,
  hot for what needs you, ink for heroes), `InkBannerCard`, `InkChip`,
  `HPGauge`, `ChargeGauge`, `SFXText` lettering, `Screentone`,
  `FocusLines`. Tokens in `DS.Ink`. `DSCard` and `dsSurface` already
  draw ink panels; backgrounds are plain white.
- Lists and forms: `inkList()` on the List, `inkRow(lift:)` /
  `InkLinkRow` for card rows, `inkFormRows()` on system Form sections.
  Navigation bar: `BrandNavigationBar`. Maps links: `MapsLink`; imported
  files: `DocumentFiles`. Nothing loops while idle (no forever pulses
  or floats).
- Main tabs use `MangaTabPage`: Purr big on stage with a bubble
  (`SayBubble`, `ShoutBubble` for urgent, `ThinkBubble` for Purr's
  guesses, `NarrationBox` for time) and an `EmotionMark`. His stage is
  `PurrPlayStage`: he walks, hops and does skits, and you toss him a
  `PurrGame` toy to catch. It stops off screen and under Reduce Motion;
  it's the one thing that may move while idle. Moves that leave his frame
  (rockets, sprints) don't go on it.
- One big Purr per page. A page with nothing on it yet is a
  `PurrBarePage` (or `isRoomy`), never a small Purr over grey text; show
  it only once something has loaded (`hasLoaded`), not while loading.
- Say less: a page shows what's needed now; the rest waits behind a tap or
  an "i" (`InkLabel(info:)`, `InkField(help:)`, `SakugaHint(glyph: "i")`).
  Prefer a choice to typing: `InkTile` / `InkTileGrid` (big pictures),
  `InkPick` (short choices), `InkConsent`, then `InkField`. Progress is
  an `InkStepTrack`. Consent and legal wording stays in full view.
- Tenant portal: tabs Repairs, Rent, Home (the paw), Guide, Messages.
  Badges (`TenantRewards`, from records, no perks) unlock costumes
  (`TenantCloset`); the lease and papers live in `TenantMyHomeView`.
  Both portals get their bar from `.pawBar(...)`. Medals turn only in the
  trophy room (`isLively`). Signing anywhere is `HoldToSignButton`.
- Header buttons are ink: `InkToolbarItem` with `InkIconButton` or an
  `InkIcon`-labelled Menu, never the system's glass bubble. Pushed pages take
  `.inkBackButton()` on the navigation destination (it keeps swipe-back). Short tasks
  open in a `PurrSheet` with `InkField`s. `PawBar` draws any odd number
  of tabs (staff and tenant five, vendor three).
- Effects: `ChargeHoldButton` (hold to fire), `shakeOnce` (an arrival),
  `leaveEffect` (claw-slash archive, paper-tear delete), `PowerCounter`
  ("CHING!"), `PaidInFullFrame` (once a month), pencil-sketch
  skeletons, zoom into detail (`Navigation/ZoomTransition`). All respect
  Reduce Motion. Mockups and direction: the canvas in memory.

## Mascot (Purr)
- Purr is a Rive rig with 4 looks and 249 moods. `PurrMascot(mood:size:)`
  is the only mascot view screens use; pick the `PurrMood` that fits the
  moment. It follows the chosen look (Settings ▸ Appearance), holds still
  under Reduce Motion and reacts to taps (`surprisesOnTap` plays a random
  signature move).
- `MascotGuide` (Purr + speech bubble), `DSEmptyState` / `DSErrorView`
  (`mood:`), `PurrLabel` (icon for `ContentUnavailableView`), `PurrNote`
  (a list row) and toasts (`mood:`) all build on it.
- `PurrRig.swift` is the only file that imports RiveRuntime (its `Image`,
  `Color` and `File` clash with SwiftUI's). `PurrMood.swift` is generated
  in `/Users/admin/Projects/Rive/rentos-mascot`; don't edit it here.
- Stills for art come from the app: `tools/mascot/README.md`.
- Motion is designed in Remotion (`tools/motion`), then rebuilt with
  `Components/Motion/LiquidMotion.swift`. Clips that ship as video (the
  intro fly-over) are rendered there and played with `VideoClipPlayer`.

## Sound and haptics
- `FeedbackPlayer` (`Core/Feedback`, via `\.feedback`) plays a
  `FeedbackCue`: its haptic and its sound together. Don't add
  `sensoryFeedback` where a cue fires. Sounds are synthesized by
  `tools/sound/make_sounds.py` and follow the silent switch; both are
  switchable in Settings ▸ Appearance.
- Press styles and button motion: `Components/Motion/ButtonMotion.swift`.
- Onboarding text is all Fredoka: `DS.Typography.brand(_ style:)`.

## Sakuga effects
- `Components/Sakuga`: anime-style controls and effects, ported from Sakuga
  VFX (MIT; licence bundled and shown in Settings ▸ Appearance). A screen
  or sheet gets its layer from `.sakugaScreen()`; `\.sakuga` plays on it.
  `SakugaButton(impact: .full)` only for moments that matter. Toggle art:
  `tools/mascot/sakuga_toggle.py`.

## Rules
- After every change: build, fix all errors **and warnings**, and run on
  the simulator to check UI work. Use screenshots for UI.
- Commit after each coherent piece of work, with a descriptive message
  (this is a portfolio repo). Author: `NabeelBukhari21
  <nabeelbukhari21@gmail.com>`. Push to `origin main` after every
  commit so the GitHub history builds up as you go.
- Security:
  - Never commit `Supabase.xcconfig`; it is gitignored.
  - Use the anon key only, never `service_role`.
  - No AI provider keys in the app binary. AI calls go through the
    `supabase/functions/ai-complete` edge function.
  - Never trust the client; RLS enforces access.
- Don't rename the stable identifiers: the bundle ID, the `rentos://`
  deep-link scheme, the `ca.rentos.*` background-task IDs and the
  keychain service. Changing them breaks sessions and links.
- Mascot copy may only promise features that actually exist.
- Onboarding, permissions and paywall work must follow
  `docs/ONBOARDING_PLAYBOOK.md`.

## Current status and next steps
- Done:
  - bright retheme
  - mascot system and new poses
  - logo redesign and app icon
  - Purrperty rebrand
  - debug launch override
  - onboarding redesign per `docs/ONBOARDING_PLAYBOOK.md`: quiz →
    make it yours → building → unlocked → sign-up pitch, then (staff,
    after org setup) getting started → first property → aha + founder
    note → notification priming → 3-step trial paywall
  - onboarding round 1 (liquid morph, picked from the Remotion studies):
    launch sequence (`Features/Splash/LaunchSequenceView`, Drip & pop →
    six-dot loader → logo; brief pop for returning users), welcome
    (feature-card marquees, paw button, terms chip, sleepy-Purr sign-in)
    and the Dollhouse fly-over (`PurrIntroFlyover.mp4`). Brand font:
    Fredoka (`DS.Typography.brand`, bundled, OFL). 
  - onboarding round 2, screens 1.3–1.11, as one continuous scene
    (`OnboardingScene`): Purr, the progress tube and the main button
    persist; the next colour spreads as a liquid drop. Staging per step
    (picked from three studies): counter (1.3, 1.4, 1.9–1.11), giant Purr
    (1.5, 1.8), orbiting bubbles (1.6, 1.7). Plain scrolling page at
    accessibility text sizes and in landscape. `LivingPurr` (never resize
    the Rive canvas while animating), `Clay`, `SceneDepth`,
    `LiquidBackdrop`. Record it with `-PurrpertyStartAt onboarding
    -PurrpertyAutopilot YES` (see `OnboardingAutopilot`).
  - live 3D fly-over of Toronto (`Features/Onboarding/Flyover`, three
    camera paths A/B/C, MapKit imagery; film when offline, in the simulator
    and for Reduce Motion). `tools/flyover` previews a path on a Mac
    (`-PurrpertyFlyoverFrames`): run ONE renderer at a time. Street
    lookup and check: `Services/Address/AddressSearch`. Tap-away keyboard:
    `Core/Keyboard`
  - one progress bar from the quiz to the first property
    (`SetupJourney`); units are asked once, in the quiz; the welcome's paw
    is held for a second (`PawHoldButton`)
  - Rive Purr in four looks, red and gold palette
  - "Peek-a-roof" logo: layered Liquid Glass `AppIcon.icon` plus the
    in-app mark, tile and wordmark, all from `tools/mascot/logo_icon.py`
  - onboarding's look past sign-up: `PurrStage` (`Components/Stage`)
    carries workspace setup, first property and the paywall
  - Home (`Features/Dashboard`): Toronto in 3D with a pin per property
    (`HomeMap`; a tap on the see-through top reaches the nearest pin, since
    MapReader can't convert on 3D imagery). Over the map: a search for
    homes, tenants and units (`HomeSearchField`), and the paw's toes as a
    gauge rail (`HomeToeRail`); a picked gauge lights its homes with lens
    badges (`HomeLens`). The day scrolls up over it in glass (`homeGlass`):
    week strip, Purr's brief, quick actions, day plan, compact paw
    (`PawGauge`). "Explore map" clears the day away. A pin opens
    `PropertyPopup`; the popup opens the property.
  - Performance: nothing animates while idle. The tab bar's drop, the paw's
    liquid and the ambient background rest when still; Purr draws at 30 fps.
    Check idle CPU per screen before adding anything that moves forever.
  - `RentJarView` after a recorded payment, `SlideToFinish` + `PawStamp`
    on a repair, `RentStreak` (from the rent roll only), `purrRefreshable`,
    `HomeScene` (Toronto sky; Open-Meteo weather, no user data sent, free
    tier is non-commercial), `PurrOutfit` wardrobe (the rig's own
    costumes; always-on hats need the Rive CLI updated), fly-over score
  - paw tab bar (`Navigation/TabBar`): glass cradle, liquid highlight,
    Properties in the middle; `TabBarModel` also drives scroll haptics
    (own switch in Settings ▸ Appearance). System bar at accessibility
    text sizes, sidebar on iPad
- Missing features, built step by step per `docs/FEATURES_PLAN.md`:
  1. New maintenance request form — done
  2. Lease renewal and move to another unit (Ontario rules in
     `OntarioTenancyRules`) — done
  3. Rent collection and payments — done (records received rent; no
     money movement; Ontario: no late fees, $20 NSF cap, N4 guidance)
  4. Tenant portal — done (`Features/TenantPortal`; tenants never see
     the staff shell; `-PurrpertyStartAt tenant` signs in the demo tenant)
  5. Vendor experience — done (`Features/VendorPortal`; accept → book
     visit (Ontario entry-notice check) → mark done; `-PurrpertyStartAt
     vendor`)
  6. System surfaces — done: Siri & Shortcuts (`Core/Intents`); Rent and
     Repairs widgets plus the repair-visit Live Activity (target
     `PurrpertyWidgets`; shared code in `Shared/`, Target Membership on
     both targets; App Group `group.Seneca.Syed.RentalApp`); local visit
     reminders (`Core/SystemSurfaces`). Remote push is blocked until the
     project has a paid Apple Developer team (Personal Team can't add
     APNs).
- Round 2 (TurboTenant-style features, `docs/FEATURES_PLAN.md` steps
  1–19) — done, all ready for Supabase (each step: migration + PGlite
  test in `supabase/tests`, Edge Functions with `functions_test.ts`,
  in-memory and Supabase repositories in `LifecycleServices`):
  - Listings with a public page and feeds, leads, showings (RTA s.26(3)),
    applications and Certn screening, e-signatures, condition reports,
    Home Guide, public pages in `web/pages/`.
  - Money: accounting on T776 lines, CCA and loans, Flinks bank feeds
    (Premium), online rent through Stripe (tenants never pay a fee;
    Premium waives Purrperty's platform fee), AutoPay, rent reminders,
    e-Transfer matching.
  - Rent reporting through FrontLobby: tenant opt-in, positive only.
  - Tenant insurance (proof, review, expiry reminders; APOLLO quote link,
    `InsurancePartners`).
  - Maintenance: request video, "Try this first" from the Home Guide,
    vendor directory and portal invite codes, quotes, final cost into
    expenses.
  - Team: property-scoped access (RESTRICTIVE RLS), seats (2 Free,
    10 Premium), activity log, guest inspector links (Premium).
  - Tenant rewards (badges from the ledger; no perks).
  - Wrap-up: Copilot reads the new records (`RecordsAwareCopilot`), a To
    do widget, staff notifications for leads, viewings, signings and
    applications, Settings ▸ Integrations shows real states.
  - Going live: the checklist in `supabase/README.md` ("Setting it all
    up, in order"): migrations, secrets, deploys, cron, webhooks.
- Earlier plan, step by step:
  1. Fix the loading screen.
  2. Fix the Home UI.
  3. Build new features.
- Open items:
  - AI tasks aren't wired to any screens beyond Copilot's questions,
    which `CopilotAnswers` answers from the records until a model-backed
    repository uses `PortfolioCopilotTask`.
  - Paywall uses placeholder mock prices; `subscriptionsEnabled` is on in
    DEBUG only. Needs real StoreKit products before release.
  - Mock mode: each organization has its own workspace (seeded demo or
    empty). Sign-ups, invites (`MockDirectory`, salted password hashes)
    and portfolio, tenant, lease and payment edits
    (`@WorkspaceLocal(saved:)`) are kept on the phone
    (`WorkspaceArchive`); repairs, messages, documents and notifications
    still reset on relaunch. `-PurrpertyResetMockData YES` starts fresh.
    An invited email that signs up joins that organization.
  - Supabase isn't configured. With it, the live graph reads Supabase for
    properties, tenants and leases, the rent roll and ledger, maintenance
    (photos and video in storage), messages, documents and both portals;
    Home (`LiveDashboardRepository`) and Copilot (`LiveCopilotRepository`,
    `CopilotFacts`) are built from those repositories. Profile,
    preferences and billing are still in-memory. Writes go through
    checked SQL functions (`supabase/migrations/2026121*`–`20261223*`), each
    with a PGlite test.
  - Provider details to confirm before switching on: Certn's case
    fields, Flinks's token field, FrontLobby's integration fields, Stripe
    Express vs Accounts v2.
  - The GitHub About description needs updating.
