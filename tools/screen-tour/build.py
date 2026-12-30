"""Builds docs/screen-tour/index.html, the Purrperty super document.

    python3 tools/screen-tour/build.py

Parts: overview, design language (the "Purrperty Manga Redesign" boards),
design kit (the shared components, drawn by the app's debug Design kit
page), user flows, every screen, and the findings tracker.
Screen notes live in screens.py; fix status lives in FINDINGS below.
"""
import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from screens import sections  # noqa: E402

# Screenshots saved after this (10 Dec 2026, 17:00) show the fixed app.
REFRESHED_AFTER = 1796947000
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", "docs", "screen-tour"))
esc = html.escape

sections.append(("More bug evidence", "", [
    ("99b-bug-purr-look-tiles", "Purr's look tiles (intermittent)",
     "Original, Mochi and Puff drew as thin vertical lines the first time Appearance opened; fine on a later visit."),
]))
for title, _, shots in sections:
    if title == "Bug evidence":
        shots.extend([])

# ---------------------------------------------------------------- findings
# status: "open" | "fixed" | "wontfix"; note says what changed.
FINDINGS = [
    # id, area, kind, text, evidence, status, note
    ("B1", "Home", "bug", "Home greets the owner by the demo tenant's name ('Good morning, Amara') instead of the signed-in user.", "20-home-top", "fixed", "Demo accounts take their name from the workspace; Home says 'Good afternoon, Olivia' (checked)."),
    ("B2", "Settings", "bug", "The organisation has two names: one in Settings, 'Harbourfront Residential' on Delete Account and in the Ontario lease.", "101-delete-account", "fixed", "Session company comes from the workspace; Delete Account names the same one (checked)."),
    ("B3", "Home map", "bug", "Empty-unit counts disagree: Properties and Search say 41; the map's Rented lens says '37 of 78 rented. 37 empty'.", "26-home-map-lens", "fixed", "Map counts not-rented units like Properties and Search."),
    ("B4", "Maintenance", "bug", "Repair status disagrees: the list says Triaged, the detail stepper says New, the history says a vendor is assigned.", "31-maintenance-detail", "fixed", "Triaged reads as New everywhere; triaged demo repairs have no vendor yet."),
    ("B5", "Navigation", "bug", "Going back after a link changed screens leads to a blank page.", "99-bug-blank-page-after-back", "fixed", "The listing no longer raises an alert while leaving, which left the stack half-popped."),
    ("B6", "Listings", "bug", "Opening 'Advertise this unit' silently creates an Untitled listing; leaving it shows 'Something went wrong'.", "48b-listing-error-untitled", "fixed", "Autosave is quiet about unfinished drafts; leaving saves only real edits; unwritten drafts are named by size."),
    ("B7", "Documents", "bug", "Document preview opens blank.", "85a-document-preview-blank", "wontfix", "Not a bug: the system viewer (QuickLook) shows a blank page for a few seconds while it loads, then the document. Every document renders (checked)."),
    ("B8", "Maintenance", "bug", "Repair photo tiles don't open.", "31e-maintenance-detail-vendors", "fixed", "Real photos open full screen (PhotoViewer); demo placeholders are labelled SAMPLE."),
    ("B9", "Vendor portal", "bug", "A job is listed as both Booked and To Book; an update says 'tomorrow 2–4 PM' while the visit is Mon 10 AM.", "130-vendor-jobs", "fixed", "Vendor note no longer names a time; the same open repair no longer repeats in one unit."),
    ("B10", "Tenants", "bug", "The tenant timeline isn't sorted by date, and October rent is listed twice.", "51b-tenant-timeline", "fixed", "Timeline sorted newest first; the deposit is named as a deposit."),
    ("B11", "Settings", "bug", "Integrations row says 'Coming soon' though the page shows real states.", "100a-settings-hub-bottom", "fixed", "Row says 'Not set up' (checked)."),
    ("B12", "Billing", "bug", "Billing shows $49/mo; the paywall shows CA$49.99/mo.", "10x-settings-billing", "fixed", "Billing shows CA$49.99/mo and reads units and quota from the workspace."),
    ("B13", "Insurance", "bug", "A lease with 'requires insurance' off is counted under 'leases that require it'.", "75a-insurance-detail", "wontfix", "Intended: a tenant sent proof voluntarily, so it still needs a review."),
    ("B14", "Design kit", "bug", "DSProgressRing shows 56% for 0.57 (truncates instead of rounding).", "kit:k03", "fixed", "Ring rounds the percentage."),
    ("B15", "Appearance", "bug", "Purr's look tiles sometimes draw as thin lines on first open.", "99b-bug-purr-look-tiles", "wontfix", "Not a bug: Purr's Appearance pose turns around, and the screenshot caught all four mid-turn. Normal a few seconds later (checked)."),
    ("B16", "Loading", "bug", "Loading shows zeros instead of placeholders (Home briefly 'Add your first home / $0'; property analytics CA$0, then CA$10.1K).", "43e-property-analytics-tab", "fixed", "Property Analytics sketches the rent card until six months of rent load, instead of CA$0 (checked). Home already sketches while loading."),
    ("E1", "Empty account", "bug", "Empty Home says 'Everyone has paid' and '0% of rent in'.", "140-new-owner-home", "fixed", "'No rent due yet' on the rent card and the strip (checked)."),
    ("E2", "Empty account", "bug", "Empty Properties shows an 'all full' badge for 0 units.", "141-new-owner-properties", "fixed", "'no units yet' badge (checked)."),
    ("E3", "Empty account", "bug", "Empty Tenants says 'Try a different search or filter' with no search.", "145-new-owner-tenants", "fixed", "'No tenants yet' unless a search or filter is on (checked)."),
    ("E4", "Empty account", "ux", "Rent has no empty state; the Documents empty text is cut by the tab bar and still says '5 folders'.", "144-new-owner-rent", "fixed", "Rent and Documents show a compact 'nothing yet' state with an action; empty filters, the CA$0 summary and '5 folders' are hidden until there's something (checked)."),
    ("E5", "Empty account", "ux", "Copilot offers actions (renewal letter, weekly summary) on an empty account.", "148-new-owner-copilot", "fixed", "Copilot hides quick actions, health and insights until there's a portfolio (checked)."),
    ("U1", "Maintenance", "ux", "Floating bars cover content: 'Slide to finish' hides the Vendor section and shows on new requests with no vendor; 'Mark Done' covers 'Send a quote'.", "31c-maintenance-detail-urgent-new", "fixed", "'Slide to finish' only once work has started (In progress or Scheduled). The vendor's action bar sits on paper with an ink rule, so rows no longer show through (checked)."),
    ("U2", "Portals", "ux", "Tenant and vendor portals are mostly plain iOS lists, so they look like a different app.", "120-tenant-home", "fixed", "Tenant Home, Requests and Payments and the vendor's Jobs open with Purr on stage and a bubble, and every section is an ink panel (PurrStageSection)."),
    ("U3", "Portals", "ux", "Tenants and vendors can't edit their contact details, notifications or appearance.", "128-tenant-account-menu", "fixed", "Account menu > Settings: who's signed in, alerts worded for the role, Appearance, Sign out and Delete account. Name and contact stay on the lease or vendor record."),
    ("U4", "Search", "ux", "With the keyboard up, Purr's hero leaves room for almost no results.", "90a-search-typing", "fixed", "Purr's stage folds away while you type a search; results start under the field (checked)."),
    ("U5", "Home map", "ux", "Pins take seconds to appear with no hint; 'Back to my day' covers pins.", "27-home-property-popup", "fixed", "'Back to my day' hides while a home's card is open (the card has its own close). Pins arriving late is MapKit's 3D imagery loading; not changed."),
    ("U6", "Everywhere", "ux", "Page headers vary: big manga titles on some screens, small centred titles on others.", "49-listings", "fixed", "Rule: section pages (lists, hubs) use the big manga title; pages for one record keep the compact title with its name."),
    ("U7", "Properties", "ux", "Property detail content scrolls under the status bar with no background.", "42b-property-detail-scroll", "fixed", "A strip of paper sits behind the status bar on Property detail (checked)."),
    ("U8", "Maintenance", "ux", "Maintenance cards are tall (about 4 per screen), each with a full-width 'Move to In Progress' button.", "30a-maintenance-inbox-scroll", "fixed", "Move actions are a slim link row (about five cards per screen, was four) and a long-press menu on each card (checked)."),
    ("U9", "Messages", "ux", "Starting a repair from a chat doesn't fill in the tenant's property.", "34a-new-request-from-chat", "fixed", "The form picks the tenant's property and unit from the chat (checked). Former tenants' threads now say 'Moved out', and demo chats use the tenant's current home."),
    ("U10", "Sign up", "ux", "Sign-up pre-fills the last account's email.", "13-sign-up", "fixed", "Sign-up starts blank; sign-in still offers the last email. What you type is kept."),
    ("U11", "Rent", "ux", "'Offer rent reporting' looks like a text field.", "64-rent-reporting", "fixed", "'Offer rent reporting' is a full-width button below the field, dimmed until an account is typed (checked)."),
    ("U12", "Paywall", "ux", "A decorative paw sticker overlaps the plan's feature list.", "17b-paywall-3-plans", "wontfix", "Not a sticker: the paw puff from tapping Continue on the step before, caught while it faded."),
    ("U13", "Navigation", "ux", "Listings, Money and taxes, Insurance and Vendors are only reachable from the Properties ••• menu.", "40a-properties-menu", "fixed", "Shortcut tiles under the rented card on Properties: Tenants, Listings, Money, Insurance, Vendors."),
    ("U14", "Demo data", "ux", "Demo data looks fake in places: the same repair at 4+ buildings, a 2:00 AM showing, bedrooms in commercial bays.", "30a-maintenance-inbox-scroll", "fixed", "At most three of a kind open; never twice in one unit."),
    ("R1", "Release", "bug", "The release build crashed at launch: it assumed production and required SUPABASE_URL, so every TestFlight tester would have crashed.", "10c-sign-in-release", "fixed", "Info.plist reads the environment and settings from build settings; Release is staging until Supabase is set up (checked on a fresh install)."),
    ("R3", "Maintenance", "bug", "Slide to finish never shows the paw stamp: the status jumps to Done and the rating appears, but the DONE stamp on the header card doesn't land (seen twice, with the header on screen).", "31-maintenance-detail", "fixed", "The stamp waited for every other screen to refresh first, so it came late or not at all. It now lands the moment the repair is Done. Video: repair-slide."),
    ("R4", "Settings", "bug", "Purr's look tiles: tapping Purr's picture (most of the tile) does nothing but make the Purrs spin; only the name underneath selects the look. Video: purr-looks.", "10x-settings-appearance", "fixed", "The whole tile picks the look: a Purr inside a button passes the tap on. All four face you."),
    ("R5", "Loading", "ux", "While data loads, screens show the empty-account state instead of a loading state: Home says 'Add your first home… $0' for about 8 seconds, Properties says 'Add your first home… 0%', and Messages says 'You've read every message'. Video: home-loading-flash, tab-bar.", "20-home-top", "fixed", "Nothing says it's empty until it has loaded, and a Home left mid-load no longer looks like a new account."),
    ("R2", "Demo data", "ux", "The demo landlord was the app owner's real name, and the seeded profile used a real personal email.", "100-settings-hub", "fixed", "The demo landlord is now Olivia Hart of Hart Properties, on a reserved .example address. A phone that ran an older build may keep the old name on one saved signature request until the app is reinstalled."),
    ("U15", "Design kit", "ux", "Seven shared components are built but unused: SakugaCheckbox, SakugaInput, SakugaToast, SakugaTooltip, DSChip, DSProgressRing, MascotSpeechBubble (direct).", "kit:k04", "wontfix", "Kept on purpose: shown on the debug Design kit page, ready for future screens."),
]

# ---------------------------------------------------------------- design
DESIGN = [
    ("Main", "The rules", "Five rules, materials, colour meaning, one typeface, motion that answers actions, and what goes away."),
    ("Marks", "Purr's marks and bubbles", "Emotion marks (sweat, anger, sparkles, !, zzz, ?, scribble) and the four bubble shapes with their meaning."),
    ("Effects", "Gestures and effects", "Hold-to-fire, shake on arrival, claw-slash archive, paper-tear delete, power counter, panel cut."),
    ("TabBar", "Paw tab bar", "The shared tab bar: ink outline, notched cradle, paw for Properties in the middle."),
    ("Home", "Home", "Purr on stage, rent banner with PAID stamp, today's strip, quick actions, map."),
    ("Properties", "Properties", ""),
    ("PropertyDetail", "Property detail", ""),
    ("Maintenance", "Maintenance", ""),
    ("RepairDetail", "Repair detail", "The repair told as comic panels, ending in the DONE stamp."),
    ("Messages", "Messages", ""),
    ("Chat", "Chat thread", ""),
    ("Search", "Search", ""),
    ("Loading", "Sketch-to-ink loading", "Pencil sketches that ink in as data lands."),
    ("PaidInFull", "Paid in full", "Once a month, when every rent is in."),
]

# ---------------------------------------------------------------- kit
KIT_PAGES = [f"k{i:02d}" for i in range(1, 11)]
KIT_GROUPS = [
    ("Panels and surfaces", [
        ("inkPanel(lift:)", "Paper panel with ink edge and hard shadow. Lifts: soft (normal), hot (needs you, cherry shadow), ink (heroes), flat."),
        ("InkBannerCard", "Hero card with an ink title banner: one big number per screen."),
        ("inkList() / inkRow() / InkLinkRow / InkLinkCard", "Lists and rows drawn as panels."),
        ("Screentone · FocusLines", "Manga dot tone and speed lines behind Purr's stage."),
        ("MangaTabPage · PurrHostStage", "Main-tab layout: Purr big on stage with a bubble; shrinks into the header on scroll."),
    ]),
    ("Purr and bubbles", [
        ("PurrMascot(mood:size:)", "The only mascot view (Rive rig, 249 moods, 4 looks)."),
        ("SayBubble · ShoutBubble · ThinkBubble · NarrationBox", "Fact, urgent, Purr's guess, context/time."),
        ("EmotionMarkView", "Sweat, anger, sparkles, !, zzz, ?, scribble next to Purr."),
        ("MascotGuide · MascotSpeechBubble", "Older Purr + bubble, used in forms and guides."),
        ("DSEmptyState · DSErrorView", "Empty and error states with a Purr mood."),
    ]),
    ("Gauges, numbers and lettering", [
        ("HPGauge", "Segmented gold gauge (rent collected, rates)."),
        ("ChargeGauge", "Block gauge (occupancy: one block per unit)."),
        ("SakugaProgress · DSProgressBar · DSProgressRing", "Progress with sakuga words; plain bar; ring (unused)."),
        ("PowerCounter · SFXText · PawStamp", "'CHING!' money counter, sound-effect lettering, DONE stamp."),
    ]),
    ("Controls", [
        ("SakugaTabs", "Cat-eared filter tabs, used for every filter row."),
        ("SakugaToggle", "Paw toggle, used by every switch (via the toggle style)."),
        ("SakugaSlider", "Slider with speed words (AI proactiveness)."),
        ("SakugaRating", "Five paws (rate a repair)."),
        ("SakugaRadio · SakugaCheckbox · SakugaInput · SakugaTooltip · SakugaToast", "Built; only Radio is used in the app."),
    ]),
    ("Buttons", [
        ("SakugaButton", "Primary, dark, plain; full or light impact (full only for moments that matter)."),
        ("DSButton · DSIconButton", "Primary, secondary, soft, ghost, destructive."),
        ("StageButton · StageLink", "Onboarding and setup buttons."),
        ("InkIconButton · ChargeHoldButton", "Round header buttons; hold-to-fire."),
        ("SlideToFinish · PawHoldButton", "Slide to close a repair; hold the paw to start."),
    ]),
    ("Chips, badges, people, icons, fields", [
        ("InkChip", "Plain, hot, gold, mint chips."),
        ("DSBadge · DSStatusLabel", "Status by kind: success, warning, danger, info, neutral."),
        ("DSAvatar · IconTile", "Initials avatars with status dot; flat ink icon tiles in 5 accents."),
        ("DSSearchBar · DSTextField · DSFormField · DSDropdown", "Inputs, with inline error."),
    ]),
    ("Feedback and loading", [
        ("DSToastView", "Toasts with Purr's face, undo and retry."),
        ("DSSkeletonCard · DSListSkeleton", "Pencil-sketch placeholders."),
        ("DSStatCard", "Small stat tile."),
    ]),
    ("Navigation", [
        ("PawTabBar", "The paw tab bar shared by every staff tab; collapses on scroll; system bar at accessibility sizes."),
        ("BrandNavigationBar · ZoomTransition", "Branded nav bar; zoom from card into detail."),
    ]),
]

# ---------------------------------------------------------------- flows
FLOWS = [
    ("First launch: a new owner", "From opening the app to the first Home.", [
        ("02-launch-purr-pop", "Launch"), ("03-welcome", "Welcome: hold the paw"), ("03a-intro-flyover-1", "Fly-over"),
        ("04-onb-who-are-you", "Who are you?"), ("05-onb-how-many-units", "Units"), ("06-onb-biggest-headache", "Headaches"),
        ("07-onb-goal", "Goal"), ("08-onb-make-it-yours-light", "Theme"), ("09-onb-building", "Building"),
        ("09b-onb-unlocked", "Unlocked"), ("09c-onb-create-account", "Create account"), (None, "Workspace setup"),
        ("15-getting-started", "First property"), ("16-notification-priming", "Notifications"),
        ("17-paywall-1", "Trial offer"), ("17a-paywall-2", "How the trial works"), ("17b-paywall-3-plans", "Plans"),
        ("140-new-owner-home", "Home (empty)"),
    ]),
    ("Returning and signing in", "A stored session goes straight to Home; otherwise sign in.", [
        ("01-launch-returning-user", "Short launch"), ("20-home-top", "Home"),
        ("10-sign-in", "Sign in (signed out)"), ("10b-sign-in-error", "Wrong password"), ("11-forgot-password", "Forgot password"),
        (None, "Two-factor code"), ("12-role-selection", "New? Pick a role"), ("13-sign-up", "Create account"),
    ]),
    ("A repair, end to end", "Tenant reports → owner triages → vendor fixes → owner closes → tenant rates.", [
        ("122-tenant-new-request", "Tenant reports"), ("121b-tenant-requests-after-send", "Sent"),
        ("30-maintenance-inbox", "Owner inbox"), ("31c-maintenance-detail-urgent-new", "Request + AI triage"),
        ("31d-maintenance-detail-urgent-scroll", "Assign vendor"), ("131-vendor-job-new", "Vendor accepts"),
        ("134-vendor-book-visit", "Books a visit"), ("132-vendor-job-booked", "Visit booked"),
        ("135-vendor-mark-done", "Marks done"), ("31-maintenance-detail", "Owner: slide to finish"),
        ("121a-tenant-request-detail", "Tenant sees Fixed, rates"),
    ]),
    ("Rent", "Owner records rent; tenant sees it.", [
        ("20-home-top", "Home rent panel"), ("60-rent-roll", "Rent roll"), ("61-tenant-ledger", "Tenant ledger"),
        ("62-record-payment", "Record payment"), (None, "Rent jar celebration"), ("124-tenant-payments", "Tenant payments"),
        ("63-online-payments", "Online payments setup"), ("64-rent-reporting", "Rent reporting"),
    ]),
    ("Filling a vacant unit", "Vacant unit → listing → inquiries → viewings → application → lease → signature.", [
        ("46-unit-detail-vacant", "Vacant unit"), ("48-listing-editor-draft", "Write listing"), ("49a-listing-live", "Live listing"),
        ("49b-inquiries", "Inquiries"), ("49c-inquiry-detail", "Inquiry"), ("47b-new-showing", "Add viewing times"),
        ("47a-showing-detail", "Showing"), ("49d-applications", "Applications"), ("49e-application-detail", "Review"),
        ("49g-screening-request", "Screening"), ("52-new-tenant", "Add tenant"), ("55-standard-lease-builder", "Ontario lease"),
        ("86b-new-envelope", "Send to sign"), ("129-tenant-sign-document", "Tenant signs"), ("86a-envelope-detail", "Signed"),
    ]),
    ("A lease ends", "", [
        ("51-tenant-detail", "Tenant"), ("51f-tenant-lease-menu", "Lease menu"), ("53-renew-lease", "Renew"), ("54-move-tenant", "Or move units"),
    ]),
    ("Messages", "", [
        ("80-messages-inbox", "Inbox"), ("81-chat-thread", "Chat"), ("34a-new-request-from-chat", "Start a repair from it"),
    ]),
    ("Money and taxes", "", [
        ("70-accounting", "Overview"), ("70c-expense-editor", "Add expense"), ("71-t776-summary", "T776"),
        ("72-capital-cost-allowance", "CCA"), ("73-mortgages-loans", "Loans"), ("74-bank-feed", "Bank feed"),
    ]),
]

NAV_TREE = """
<div class="tree">
<div class="node root">Paw tab bar (staff)</div>
<div class="branches">
 <div class="br"><div class="node">Home</div><ul>
  <li>+ menu → New property, New request, Ask Copilot, Wardrobe, Rent, Tenants, Documents</li>
  <li>Bell → Notifications</li><li>Profile → Settings (8 sections, Sign out, Delete account)</li>
  <li>Rent panel → Rent roll → Tenant ledger → Record payment</li><li>Copilot</li>
  <li>Open map → gauge lenses → Property popup → Property</li></ul></div>
 <div class="br"><div class="node">Maintenance</div><ul>
  <li>Urgent carousel, status tabs</li><li>Request → assign vendor, comments, AI reply, Slide to finish</li><li>+ New request</li></ul></div>
 <div class="br"><div class="node hot">Properties (paw)</div><ul>
  <li>Property → Overview, Units, Tenants, Maintenance, Documents, Analytics</li>
  <li>Unit → Edit, Home Guide, Advertise (Listing), Condition reports</li>
  <li>••• → All Tenants, Listings (Inquiries, Showings, Applications), Money and taxes, Tenant insurance, Vendors, Archived</li></ul></div>
 <div class="br"><div class="node">Messages</div><ul><li>Filters, people row</li><li>Chat → attach, start a repair</li></ul></div>
 <div class="br"><div class="node">Search</div><ul><li>Jump-to tiles</li><li>Results by type</li></ul></div>
</div>
<div class="node root" style="margin-top:18px">Tenant portal tabs</div>
<div class="branches"><div class="br"><div class="node">Home</div><ul><li>Rent, rewards, insurance, to sign, lease, landlord</li></ul></div>
<div class="br"><div class="node">Requests</div><ul><li>Report a problem</li></ul></div><div class="br"><div class="node">Guide</div><ul><li>Ask Purr</li></ul></div>
<div class="br"><div class="node">Payments</div></div><div class="br"><div class="node">Messages</div></div></div>
<div class="node root" style="margin-top:18px">Vendor portal tabs</div>
<div class="branches"><div class="br"><div class="node">Jobs</div><ul><li>Accept/decline → book visit → quote → mark done</li></ul></div><div class="br"><div class="node">Messages</div></div></div>
</div>"""


def img(src, alt, cls=""):
    return f'<img loading="lazy" class="{cls}" src="{src}" alt="{esc(alt)}">'


def shot_src(ref):
    return f"kit/{ref[4:]}.jpg" if ref.startswith("kit:") else f"screens/{ref}.jpg"


def build():
    usage = {}
    for line in open(os.path.join(HERE, "usage.txt")):
        name, file, files, _ = line.strip().split("|")
        usage[name] = (file, int(files))

    total = sum(len(s[2]) for s in sections)
    open_count = sum(1 for f in FINDINGS if f[5] == "open")
    fixed_count = sum(1 for f in FINDINGS if f[5] == "fixed")
    parts = [("overview", "Overview"), ("design", "Design language"), ("kit", "Design kit"),
             ("flows", "User flows"), ("screens", "Every screen"), ("findings", "Findings and fixes")]
    o = []
    o.append(f"""<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Purrperty super document</title>
<style>
:root{{--ink:#2B1712;--sub:#765A52;--red:#CC2E2E;--cream:#FFF6EC;--paper:#FFFDF8;--gold:#F2B83A;--mint:#1F9E77}}
*{{box-sizing:border-box}} html{{scroll-behavior:smooth}} body{{margin:0;font:15px/1.55 -apple-system,system-ui,sans-serif;color:var(--ink);background:#fff}}
header{{padding:36px 0 18px;background:var(--cream);border-bottom:3px solid var(--ink);position:sticky;top:0;z-index:5}}
header h1{{margin:0;font-size:28px}} .wrap{{max-width:1320px;margin:0 auto;padding:0 32px}}
nav.top{{display:flex;flex-wrap:wrap;gap:8px;margin-top:12px}} nav.top a{{font-weight:600;font-size:14px;padding:6px 14px;border:2.5px solid var(--ink);border-radius:999px;color:var(--ink);text-decoration:none;background:#fff;box-shadow:3px 3px 0 var(--ink)}}
nav.sub{{display:flex;flex-wrap:wrap;gap:6px;margin:10px 0}} nav.sub a{{font-size:12px;padding:3px 9px;border:1.5px solid var(--ink);border-radius:999px;color:var(--ink);text-decoration:none}}
h2.part{{font-size:30px;margin:64px 0 6px;padding-top:110px;margin-top:-50px}} h3{{font-size:21px;margin:36px 0 4px;border-bottom:3px solid var(--ink);padding-bottom:4px}}
.lede{{color:var(--sub);margin:0 0 8px;max-width:900px}}
.grid{{display:grid;grid-template-columns:repeat(auto-fill,minmax(210px,1fr));gap:22px;margin-top:14px}}
figure{{margin:0;background:var(--cream);border:2px solid var(--ink);border-radius:18px;padding:10px;box-shadow:4px 4px 0 var(--ink)}}
figure img{{width:100%;border-radius:10px;display:block;cursor:zoom-in;background:#eee}}
figcaption b{{display:block;margin-top:8px;font-size:14px}} figcaption span{{display:block;color:var(--sub);font-size:13px}} figcaption code{{font-size:11px;color:#9a8079}}
.panel{{background:var(--paper);border:2.5px solid var(--ink);border-radius:18px;padding:16px 20px;box-shadow:4px 5px 0 #FFB3A6;margin-top:14px}}
.wide img{{width:100%;border-radius:12px;border:2px solid var(--ink);cursor:zoom-in}}
.phones{{display:flex;gap:18px;overflow-x:auto;padding:8px 4px 18px}} .phones figure{{flex:0 0 230px}}
.kitpages{{display:flex;gap:14px;overflow-x:auto;padding:8px 4px 18px}} .kitpages img{{height:560px;border-radius:14px;border:2px solid var(--ink);cursor:zoom-in}}
table{{border-collapse:collapse;width:100%;font-size:13.5px}} th,td{{text-align:left;padding:7px 10px;border-bottom:1.5px solid #eadfd8;vertical-align:top}} th{{background:var(--cream)}}
td code{{font-size:12.5px}} .muted{{color:#9a8079}}
.flow{{display:flex;align-items:center;gap:0;overflow-x:auto;padding:10px 4px 20px}}
.step{{flex:0 0 150px;text-align:center;font-size:12.5px;font-weight:600}} .step img{{width:140px;border-radius:12px;border:2px solid var(--ink);box-shadow:3px 3px 0 var(--ink);cursor:zoom-in;display:block;margin:0 auto 6px}}
.step .gap{{width:140px;height:304px;border:2px dashed #c9b3ab;border-radius:12px;margin:0 auto 6px;display:grid;place-items:center;color:#9a8079;font-size:12px;padding:8px}}
.arrow{{flex:0 0 26px;text-align:center;font-size:22px;color:var(--red);margin-top:-30px}}
.tree .node{{display:inline-block;font-weight:700;padding:5px 12px;border:2.5px solid var(--ink);border-radius:12px;background:var(--paper);box-shadow:3px 3px 0 var(--ink)}}
.tree .node.root{{background:var(--ink);color:#fff}} .tree .node.hot{{background:var(--red);color:#fff}}
.tree .branches{{display:grid;grid-template-columns:repeat(auto-fill,minmax(230px,1fr));gap:14px;margin:12px 0 0 18px;border-left:3px solid var(--ink);padding-left:16px}}
.tree ul{{margin:8px 0 0;padding-left:18px;font-size:13px;color:var(--sub)}}
.badge{{display:inline-block;font-size:11px;font-weight:700;padding:2px 8px;border-radius:999px;border:1.5px solid var(--ink)}}
.open{{background:#FFE3DE}} .fixed{{background:#D6F5E9}} .wontfix{{background:#eee}} .bug{{background:#fff}} .ux{{background:#FFF1CC}}
.stats{{display:flex;gap:14px;flex-wrap:wrap;margin-top:12px}} .stat{{border:2.5px solid var(--ink);border-radius:16px;padding:10px 16px;background:var(--paper);box-shadow:3px 3px 0 var(--ink)}} .stat b{{display:block;font-size:28px}}
#lb{{position:fixed;inset:0;background:rgba(20,10,8,.88);display:none;align-items:center;justify-content:center;z-index:9;cursor:zoom-out}} #lb img{{max-height:94vh;max-width:94vw;border-radius:16px;background:#fff}}
</style></head><body>
<header><div class="wrap"><h1>Purrperty super document</h1>
<nav class="top">{''.join(f'<a href="#{a}">{t}</a>' for a, t in parts)}</nav></div></header><div class="wrap">""")

    # Overview
    o.append(f"""<h2 class="part" id="overview">Overview</h2>
<p class="lede">Everything needed to review Purrperty's UI and UX in one place: the design language it's meant to follow, the shared components every screen is built from, how people move through the app, every screen as it looks today (debug build, iPhone 18 Pro simulator, iOS 26.4, demo data, 10 Dec 2026), and a tracker of what's wrong and what's been fixed.</p>
<div class="stats"><div class="stat"><b>{total}</b>screenshots</div><div class="stat"><b>{len(DESIGN)}</b>design boards</div>
<div class="stat"><b>{sum(len(g[1]) for g in KIT_GROUPS)}</b>component families</div><div class="stat"><b>{len(FLOWS)}</b>user flows</div>
<div class="stat"><b>{open_count}</b>open findings</div><div class="stat"><b>{fixed_count}</b>fixed</div></div>
<div class="panel"><b>How to use it.</b> Click any image to enlarge. Each finding links to its evidence. The page rebuilds from
<code>tools/screen-tour/build.py</code>; screen notes are in <code>screens.py</code>; the live component sheet is the app's debug
<i>Settings ▸ Appearance ▸ Design kit</i> page.</div>""")

    # Design language
    o.append("""<h2 class="part" id="design">Design language: Purrperty Manga Redesign</h2>
<p class="lede">The mockup boards from the "Purrperty Manga Redesign" canvas, the source of truth for the look. Rendered from the canvas files; Purr's pictures are stand-ins from the app's own stills, since the canvas's images can't be exported.</p>""")
    for stem, title, note in DESIGN[:4]:
        o.append(f'<h3>{esc(title)}</h3>' + (f'<p class="lede">{esc(note)}</p>' if note else '') + f'<div class="wide" style="{"max-width:460px" if stem == "TabBar" else ""}">{img("design/" + stem + ".jpg", title)}</div>')
    o.append('<h3>Screens as designed</h3><div class="phones">')
    for stem, title, note in DESIGN[4:]:
        o.append(f'<figure>{img("design/" + stem + ".jpg", title)}<figcaption><b>{esc(title)}</b>' + (f'<span>{esc(note)}</span>' if note else '') + '</figcaption></figure>')
    o.append('</div>')

    # Kit
    o.append("""<h2 class="part" id="kit">Design kit: the shared components</h2>
<p class="lede">Every reusable building block, drawn by the real components on the app's debug Design kit page. Scroll the strip sideways; the table says where each lives and how many feature files use it.</p><div class="kitpages">""")
    o.append("".join(img(f"kit/{k}.jpg", "Design kit page") for k in KIT_PAGES) + "</div>")
    for group, items in KIT_GROUPS:
        o.append(f'<h3>{esc(group)}</h3><table><tr><th style="width:32%">Component</th><th>Purpose</th><th style="width:26%">File · used in</th></tr>')
        for name, what in items:
            first = name.split(" ")[0].split("(")[0]
            file, n = usage.get(first, ("", None))
            where = (f'<code>{esc(file)}</code><br>' if file else '') + (f'{n} feature files' if n else ('<span class="muted">not used yet</span>' if n == 0 else ''))
            o.append(f'<tr><td><code>{esc(name)}</code></td><td>{esc(what)}</td><td>{where}</td></tr>')
        o.append('</table>')

    # Flows
    o.append('<h2 class="part" id="flows">User flows</h2><p class="lede">How people move through the app. Dashed boxes are steps that exist but weren\'t captured.</p><h3>Navigation map</h3>' + NAV_TREE)
    for title, note, steps in FLOWS:
        o.append(f'<h3>{esc(title)}</h3>' + (f'<p class="lede">{esc(note)}</p>' if note else '') + '<div class="flow">')
        for i, (ref, label) in enumerate(steps):
            if i:
                o.append('<div class="arrow">→</div>')
            body = img(f"screens/{ref}.jpg", label) if ref else f'<div class="gap">{esc(label)}<br>(not captured)</div>'
            o.append(f'<div class="step">{body}{esc(label)}</div>')
        o.append('</div>')

    # Screens
    o.append('<h2 class="part" id="screens">Every screen</h2><nav class="sub">' + "".join(f'<a href="#s{i}">{esc(s[0])}</a>' for i, s in enumerate(sections)) + '</nav>')
    for i, (title, lede, shots) in enumerate(sections):
        o.append(f'<h3 id="s{i}">{esc(title)}</h3>' + (f'<p class="lede">{esc(lede)}</p>' if lede else '') + '<div class="grid">')
        for f, t, n in shots:
            path = os.path.join(ROOT, "screens", f + ".jpg")
            assert os.path.exists(path), f
            # A note that describes a fix, on a picture taken before it.
            if os.path.getmtime(path) < REFRESHED_AFTER and any(k in n for k in ("(fixed", "now ", "Now ", "(new", "new)")) \
                    and not n.startswith("Old "):
                n += " (Screenshot taken before this change.)"
            o.append(f'<figure id="{f}">{img("screens/" + f + ".jpg", t)}<figcaption><b>{esc(t)}</b>' + (f'<span>{esc(n)}</span>' if n else '') + f'<code>{f}</code></figcaption></figure>')
        o.append('</div>')

    # Findings
    o.append(f'<h2 class="part" id="findings">Findings and fixes</h2><p class="lede">{open_count} open · {fixed_count} fixed. Bugs first, then empty-account issues, then UX.</p>')
    o.append('<table><tr><th>ID</th><th>Area</th><th>Type</th><th>Finding</th><th>Evidence</th><th>Status</th></tr>')
    for fid, area, kind, text, ev, status, note in FINDINGS:
        evid = f'<a href="#{ev}">{esc(ev)}</a>' if not ev.startswith("kit:") else f'<a href="#kit">Design kit</a>'
        o.append(f'<tr><td><b>{fid}</b></td><td>{esc(area)}</td><td><span class="badge {kind}">{kind}</span></td><td>{esc(text)}' + (f'<br><span class="muted">Fix: {esc(note)}</span>' if note else '') + f'</td><td>{evid}</td><td><span class="badge {status}">{status}</span></td></tr>')
    o.append('</table>')
    o.append('<h3>What works well</h3><ul><li>The manga look is consistent and distinctive on the staff side.</li><li>Forms speak plainly, with Ontario rules built in.</li><li>Copilot answers from real records.</li><li>Delete Account, the trial timeline and the sign-in error are honest and clear.</li></ul>')
    o.append('</div><div id="lb" onclick="this.style.display=\'none\'"><img></div><script>document.querySelectorAll("main img, .wrap img").forEach(i=>i.onclick=()=>{const l=document.getElementById("lb");l.querySelector("img").src=i.src;l.style.display="flex"})</script></body></html>')
    open(os.path.join(ROOT, "index.html"), "w").write("\n".join(o))
    print(f"{total} screens, {len(FINDINGS)} findings ({open_count} open)")


if __name__ == "__main__":
    build()
