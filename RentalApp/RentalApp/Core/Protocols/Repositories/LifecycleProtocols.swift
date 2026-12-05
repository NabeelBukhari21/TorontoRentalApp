//
//  LifecycleProtocols.swift
//  RentalApp (Purrperty)
//
//  Core — Interfaces for the rental lifecycle: from finding a tenant to
//  tax time (docs/FEATURES_PLAN.md, round 2). Same contract as
//  RepositoryProtocols.swift: async throws, server-side filtering,
//  failures as `AppError`. Each step of the round adds its protocol here.
//

import Foundation

// MARK: - Partners

/// The outside companies an organization uses, as the server reports them.
/// Read-only: a connection only exists once the provider confirms it.
@MainActor
protocol PartnerRepositoryProtocol: AnyObject {
    /// One entry per capability, including ones with no row yet
    /// (reported as `.notConnected` with the default provider).
    func connections() async throws -> [PartnerConnectionSummary]
}

/// A capability and the provider behind it, ready for the Integrations page.
struct PartnerConnectionSummary: Identifiable, Hashable, Sendable {
    let kind: Domain.PartnerConnection.Kind
    let provider: PartnerProvider
    let status: Domain.PartnerConnection.Status
    let connectedAt: Date?
    let lastError: String?

    var id: Domain.PartnerConnection.Kind { kind }
    var isConnected: Bool { status == .connected }
}

// MARK: - Public links

/// Share links for people without the app. Issued by the server; the token
/// is returned once and never stored.
@MainActor
protocol PublicLinkServiceProtocol: AnyObject {
    /// A new link to `subjectID`. Fails if the subject isn't in the
    /// caller's organization.
    func issue(_ kind: Domain.PublicLink.Kind, for subjectID: UUID, lasting ttl: TimeInterval?) async throws -> SharedLink
    /// The links issued for one subject, newest first.
    func links(_ kind: Domain.PublicLink.Kind, for subjectID: UUID) async throws -> [Domain.PublicLink]
    func revoke(_ linkID: Domain.Identifier<Domain.PublicLink>) async throws
}

/// What sharing returns.
struct SharedLink: Hashable, Sendable {
    let url: URL
    let kind: Domain.PublicLink.Kind
    let expiresAt: Date?
    /// False on the demo backend: the page only exists inside the app, so
    /// the UI offers "Preview" instead of "Share" and never pretends the
    /// link works for someone else.
    let isLive: Bool
}

// MARK: - Home Guide

/// The guide for a building and its units, and the questions tenants ask.
@MainActor
protocol HomeGuideRepositoryProtocol: AnyObject {
    /// The building's shared entries, plus one unit's when `unitID` is set.
    func guide(propertyID: String, unitID: String?) async throws -> HomeGuide
    /// Creates or updates an entry (staff).
    func save(_ draft: HomeGuideEntryDraft) async throws -> Domain.HomeGuideEntry
    func deleteEntry(id: String) async throws
    /// Questions the guide couldn't answer, newest first (staff). All
    /// properties when `propertyID` is nil.
    func openQuestions(propertyID: String?) async throws -> [Domain.HomeGuideQuestion]
    func setStatus(_ status: Domain.HomeGuideQuestion.Status, forQuestion id: String) async throws
    /// Records a question about the unit the tenant lives in now.
    func ask(_ question: String, unitID: String, answeredBy entryID: String?) async throws
}

/// The server's answer to a question the phone couldn't answer from the
/// guide. Only on the live backend: the demo has no AI to ask.
@MainActor
protocol HomeGuideRemoteAnswering: AnyObject {
    /// The server records the question itself.
    func answer(_ question: String, unitID: String) async throws -> HomeGuideRemoteAnswer
}

struct HomeGuideRemoteAnswer: Sendable, Decodable {
    let found: Bool
    let answer: String?
    let entryID: String?

    enum CodingKeys: String, CodingKey {
        case found, answer
        case entryID = "entry_id"
    }
}

/// A building's guide, with one unit's entries when asked for a unit.
struct HomeGuide: Sendable {
    let propertyID: String
    let unitID: String?
    let entries: [Domain.HomeGuideEntry]

    var isEmpty: Bool { entries.isEmpty }

    /// Sections in reading order, each with its entries.
    var sections: [(section: Domain.HomeGuideEntry.Section, entries: [Domain.HomeGuideEntry])] {
        Domain.HomeGuideEntry.Section.ordered.compactMap { section in
            let inSection = entries
                .filter { $0.section == section || (section == .other && $0.section == .unknown) }
                .sorted { ($0.isShared ? 0 : 1, $0.position, $0.title) < ($1.isShared ? 0 : 1, $1.position, $1.title) }
            return inSection.isEmpty ? nil : (section, inSection)
        }
    }

    func entry(id: String) -> Domain.HomeGuideEntry? {
        entries.first { $0.id.description == id }
    }
}

/// What a landlord writes for one entry.
struct HomeGuideEntryDraft: Sendable, Equatable {
    var id: String?
    let propertyID: String
    /// Nil: the whole building.
    var unitID: String?
    var section: Domain.HomeGuideEntry.Section = .other
    var title: String = ""
    var body: String = ""
    var isPrivate: Bool = false

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedBody: String { body.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Plain-language problem, or nil when it can be saved.
    var problem: String? {
        if trimmedTitle.isEmpty { return "Give it a title." }
        if trimmedTitle.count > 120 { return "Keep the title under 120 characters." }
        if trimmedBody.count > 4_000 { return "Keep it under 4,000 characters." }
        return nil
    }

    init(propertyID: String, unitID: String?) {
        self.propertyID = propertyID
        self.unitID = unitID
    }

    init(editing entry: Domain.HomeGuideEntry) {
        id = entry.id.description
        propertyID = entry.propertyID.description
        unitID = entry.unitID?.description
        section = entry.section == .unknown ? .other : entry.section
        title = entry.title
        body = entry.body
        isPrivate = entry.isPrivate
    }
}

// MARK: - Condition reports

/// Move-in and move-out reports: room by room, signed by both sides.
@MainActor
protocol ConditionReportRepositoryProtocol: AnyObject {
    /// A unit's move-in and move-out reports, newest first (staff).
    func reports(unitID: String) async throws -> [Domain.Inspection]
    func report(id: String) async throws -> Domain.Inspection
    /// Starts a report from the unit's layout. A move-out report is
    /// compared with the lease's latest move-in report, if there is one.
    func start(_ kind: Domain.Inspection.Kind, unitID: String) async throws -> Domain.Inspection
    /// Saves the findings (refused once the tenant has signed).
    func save(findings: [Domain.Inspection.Finding], summary: String?, reportID: String) async throws -> Domain.Inspection
    func addPhoto(_ jpeg: Data, findingID: UUID, reportID: String) async throws -> Domain.Attachment
    /// Somewhere a stored file can be shown from: a local file, or a
    /// short-lived signed URL.
    func fileURL(path: String) async throws -> URL
    /// Ready for the tenant: they can see it and sign.
    func sendToTenant(reportID: String) async throws -> Domain.Inspection
    func signAsStaff(reportID: String, name: String, signaturePNG: Data) async throws -> Domain.Inspection
    /// Reports on the signed-in tenant's leases (`tenantID` is for the demo;
    /// the server uses the session).
    func tenantReports(tenantID: String) async throws -> [Domain.Inspection]
    func signAsTenant(reportID: String, name: String, comments: String?, signaturePNG: Data) async throws -> Domain.Inspection
}

// MARK: - E-signatures

/// Sending documents to sign, signing them, and their history.
@MainActor
protocol SignatureRepositoryProtocol: AnyObject {
    /// Staff: envelopes, newest first; only one subject's when given.
    func envelopes(subjectKind: String?, subjectID: UUID?) async throws -> [EnvelopeDetail]
    func envelope(id: String) async throws -> EnvelopeDetail
    /// Creates the envelope, uploads the PDF, adds the signers and sends it.
    func send(_ draft: EnvelopeDraft) async throws -> EnvelopeDetail
    func void(envelopeID: String, reason: String) async throws -> EnvelopeDetail
    /// A file to show: the sealed copy once there is one, else the original.
    func documentURL(for envelope: Domain.SignatureEnvelope) async throws -> URL
    /// Envelopes waiting on the signed-in person (`tenantID` / `userID` are
    /// for the demo; the server uses the session).
    func waitingForMe(tenantID: String?, userID: String?) async throws -> [EnvelopeDetail]
    func markViewed(signerID: String) async
    /// Signs, and seals the document if this was the last signature.
    func sign(signerID: String, typedName: String, signaturePNG: Data) async throws -> EnvelopeDetail
    func decline(signerID: String, reason: String?) async throws -> EnvelopeDetail
}

/// An envelope with its signers in order and its history.
struct EnvelopeDetail: Identifiable, Hashable, Sendable {
    let envelope: Domain.SignatureEnvelope
    let signers: [Domain.SignatureSigner]
    let events: [Domain.SignatureEvent]

    var id: Domain.Identifier<Domain.SignatureEnvelope> { envelope.id }

    /// Whose turn it is: the first signer who hasn't signed.
    var currentSigner: Domain.SignatureSigner? {
        guard envelope.status == .sent else { return nil }
        return signers.first { $0.status != .signed }
    }

    var signedCount: Int { signers.filter { $0.status == .signed }.count }

    func isTurn(of signer: Domain.SignatureSigner) -> Bool {
        currentSigner?.id == signer.id
    }
}

/// What staff fill in to send something for signature.
struct EnvelopeDraft: Sendable {
    var title: String
    var message: String = ""
    var pdf: Data
    var signers: [SignerDraft]
    var reminderEveryDays: Int = 3
    var subjectKind: String?
    var subjectID: UUID?

    /// Plain-language problem, or nil when it can be sent.
    var problem: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Give it a title." }
        if pdf.isEmpty { return "Add the PDF to sign." }
        if !pdf.starts(with: Data("%PDF".utf8)) { return "That file isn't a PDF." }
        if pdf.count > 25 * 1024 * 1024 { return "Keep the PDF under 25 MB." }
        if signers.isEmpty { return "Add at least one signer." }
        if let bad = signers.first(where: { $0.problem != nil }) { return bad.problem }
        return nil
    }
}

struct SignerDraft: Identifiable, Sendable, Hashable {
    var id = UUID()
    var name: String
    var email: String = ""
    var role: Domain.SignatureSigner.Role
    /// Signs in the tenant portal.
    var tenantID: String?
    /// Signs in the app as staff.
    var userID: String?

    var problem: String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Every signer needs a name." }
        let email = email.trimmingCharacters(in: .whitespaces)
        if !email.isEmpty, email.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) == nil {
            return "\(name)'s email doesn't look right."
        }
        if tenantID == nil && userID == nil && email.isEmpty {
            return "\(name) needs an email, so they can get the link."
        }
        return nil
    }
}

// MARK: - Listings

/// Advertising vacant units.
@MainActor
protocol ListingRepositoryProtocol: AnyObject {
    /// Every listing, newest first (staff).
    func listings() async throws -> [Domain.Listing]
    /// The unit's open listing, if any.
    func openListing(unitID: String) async throws -> Domain.Listing?
    /// A new draft from the unit's details.
    func startListing(unitID: String) async throws -> Domain.Listing
    func save(_ listing: Domain.Listing) async throws -> Domain.Listing
    func setStatus(_ status: Domain.Listing.Status, listingID: String) async throws -> Domain.Listing
    func addPhoto(_ jpeg: Data, listingID: String) async throws -> Domain.Listing.Photo
    func photoURL(_ photo: Domain.Listing.Photo) async throws -> URL
    /// A new feed address for rental sites (retires the old one). Nil on
    /// the demo backend, which has no server to serve it.
    func newFeedURL() async throws -> URL?
}

/// Writes a listing's words from the unit's facts.
@MainActor
protocol ListingWriting: AnyObject {
    /// True when an AI writes it (a Premium feature).
    var usesAI: Bool { get }
    func write(_ facts: ListingFacts) async throws -> ListingCopy
}

/// What the writer may use: the listing's own facts, nothing about tenants.
struct ListingFacts: Sendable, Equatable {
    var propertyName: String
    var neighbourhood: String
    var city: String
    var bedrooms: Int
    var bathrooms: Decimal
    var squareFeet: Int?
    var rent: Decimal
    var availableOn: Date?
    var features: [String]
    var utilitiesIncluded: [String]
    var parking: String?
    var petsNote: String?
}

struct ListingCopy: Sendable, Equatable, Decodable {
    let title: String
    let description: String
}

// MARK: - Leads

/// Everyone who asked about a listing.
@MainActor
protocol LeadRepositoryProtocol: AnyObject {
    /// Newest first; one listing's when given.
    func leads(listingID: String?) async throws -> [Domain.Lead]
    func setStatus(_ status: Domain.Lead.Status, note: String?, leadID: String) async throws -> Domain.Lead
    /// Someone who called or walked in.
    func addLead(name: String, email: String?, phone: String?, listingID: String?) async throws -> Domain.Lead
}

// MARK: - Showings

/// Viewing times for listings, and who's coming.
@MainActor
protocol ShowingRepositoryProtocol: AnyObject {
    /// Soonest first; one listing's when given. Includes the past week.
    func slots(listingID: String?) async throws -> [Domain.ShowingSlot]
    func bookings(slotIDs: [String]) async throws -> [Domain.ShowingBooking]
    /// Who lives in the listing's unit now, if anyone.
    func occupancy(listingID: String) async throws -> ShowingOccupancy?
    func addSlot(_ slot: NewShowingSlot) async throws -> Domain.ShowingSlot
    /// Cancels the time and everyone's seat at it.
    func cancelSlot(id: String) async throws -> Domain.ShowingSlot
    /// Records that the current tenant was told about these times.
    func markTenantInformed(slotIDs: [String]) async throws
    /// Books someone in by hand (a lead who called, a walk-in).
    func book(slotID: String, leadID: String?, name: String, email: String?, phone: String?) async throws -> Domain.ShowingBooking
    /// Check-in, no-show, or cancel.
    func setBookingStatus(_ status: Domain.ShowingBooking.Status, bookingID: String) async throws -> Domain.ShowingBooking
    /// For a tenant: upcoming times people will view the home they live in.
    func viewingsInMyHome() async throws -> [Domain.ShowingSlot]
}

// MARK: - Applications

/// Rental applications: filled in by applicants on their links, reviewed and
/// decided here. Staff never change what an applicant wrote.
@MainActor
protocol ApplicationRepositoryProtocol: AnyObject {
    /// Newest first, with everyone on each; one listing's when given.
    func applications(listingID: String?) async throws -> [ApplicationDetail]
    func application(id: String) async throws -> ApplicationDetail
    /// Starts an application for a lead, pre-filled from their answers, or
    /// reopens the one in progress, and returns the link to send them.
    func invite(leadID: String) async throws -> ApplicationInvite
    /// Approves, declines (with a lawful reason) or reopens a decision.
    func decide(_ status: Domain.Application.Status, reason: Domain.Application.DeclineReason?,
                note: String?, applicationID: String) async throws -> Domain.Application
    /// The landlord's private note. Never shown to the applicant.
    func setStaffNote(_ note: String?, applicationID: String) async throws -> Domain.Application
    /// A local copy of one file, to view in the app.
    func documentURL(_ document: Domain.ApplicationDocument) async throws -> URL
    /// Deletes every file on an application once it's decided (privacy).
    func deleteDocuments(applicationID: String) async throws
}

/// What inviting someone to apply returns.
struct ApplicationInvite: Hashable, Sendable {
    let applicationID: String
    let personID: String
    let link: SharedLink
}

// MARK: - Screening

/// Credit, criminal-record and tenant-record checks through the screening
/// company, and the Premium check for edited documents.
@MainActor
protocol ScreeningRepositoryProtocol: AnyObject {
    /// Every request on one application, oldest first.
    func screenings(applicationID: String) async throws -> [Domain.ScreeningRequest]
    /// Asks the company to screen one person. They're emailed to consent.
    func request(personID: String, checks: [Domain.ScreeningRequest.Check],
                 payer: Domain.ScreeningRequest.Payer) async throws -> Domain.ScreeningRequest
    func cancel(requestID: String) async throws
    /// A local copy of the company's report, to read in the app.
    func reportURL(_ request: Domain.ScreeningRequest) async throws -> URL
    /// Asks the document-check company whether a file looks edited (Premium).
    func checkDocument(_ document: Domain.ApplicationDocument) async throws -> Domain.ApplicationDocument
}

// MARK: - Accounting

/// Income as earned and expenses, for the profit and loss and the T776.
@MainActor
protocol AccountingRepositoryProtocol: AnyObject {
    /// Rent and other charges earned in `year`, dated by when they were due.
    func income(year: Int) async throws -> [IncomeEntry]
    /// Expenses dated in `year`, newest first.
    func expenses(year: Int) async throws -> [Domain.Expense]
    /// Adds or updates one. A repair's cost follows the repair.
    func save(_ draft: ExpenseDraft) async throws -> Domain.Expense
    func delete(expenseID: String) async throws
    /// A local copy of the receipt, to view.
    func receiptURL(_ expense: Domain.Expense) async throws -> URL
}

// MARK: - Pro accounting (Premium)

/// Capital assets for CCA, loans, and bank feeds. The server refuses writes
/// without Premium.
@MainActor
protocol ProAccountingRepositoryProtocol: AnyObject {
    func assets() async throws -> [Domain.CapitalAsset]
    func save(_ asset: Domain.CapitalAsset) async throws -> Domain.CapitalAsset
    func deleteAsset(id: String) async throws

    func loans() async throws -> [Domain.Loan]
    func save(_ loan: Domain.Loan) async throws -> Domain.Loan
    func deleteLoan(id: String) async throws

    func bankConnections() async throws -> [Domain.BankConnection]
    func bankAccounts() async throws -> [Domain.BankAccount]
    /// Newest first.
    func bankTransactions() async throws -> [Domain.BankTransaction]
    func bankRules() async throws -> [Domain.BankRule]
    func save(_ rule: Domain.BankRule) async throws -> Domain.BankRule
    func deleteRule(id: String) async throws
    /// Makes it an expense, ignores it, or puts it back in the inbox.
    func sort(_ transaction: Domain.BankTransaction, as status: Domain.BankTransaction.Status,
              category: ExpenseCategory?, propertyID: String?) async throws
    /// Flinks' page to choose a bank and sign in. Nil on the demo, which
    /// links a sample bank straight away.
    func connectURL() async throws -> URL?
    /// After the bank sign-in: pulls accounts and a year of transactions.
    func link(loginID: String?, institution: String?) async throws
    func sync(connectionID: String) async throws
    func disconnect(connectionID: String) async throws
}

// MARK: - Online rent payments

/// Rent paid online through Stripe. Payments themselves are written only by
/// the server's Stripe webhook; nothing here records one.
@MainActor
protocol OnlinePaymentRepositoryProtocol: AnyObject {
    // Landlord
    func settings() async throws -> Domain.RentPaymentSettings
    func save(_ settings: Domain.RentPaymentSettings) async throws
    func payoutAccounts() async throws -> [Domain.PayoutAccount]
    /// Stripe's onboarding page for the company, or (Premium) one property.
    /// Nil on the demo, which marks the account ready.
    func onboardingURL(propertyID: String?) async throws -> URL?
    func refreshPayoutAccounts() async throws
    /// Newest first.
    func recentPayments() async throws -> [Domain.OnlinePayment]

    // Tenant
    func rentOptions() async throws -> TenantRentOptions?
    /// Stripe's checkout for what's owed. Nil on the demo.
    func payURL() async throws -> URL?
    func autopayURL() async throws -> URL?
    func cancelAutopay(id: String) async throws
    func myPayments() async throws -> [Domain.OnlinePayment]
    /// The demo's stand-in for Stripe: pays or turns on AutoPay at once.
    func demoPay(method: Domain.OnlinePayment.Method, autopay: Bool) async throws
}

// MARK: - Rent reporting (step 14)

/// Positive-only rent reporting. Only the tenant can turn it on or off;
/// the landlord only offers it. The server decides what's sent.
@MainActor
protocol RentReportingRepositoryProtocol: AnyObject {
    // Landlord
    func overview() async throws -> RentReportingOverview
    func connect(account: String) async throws
    func disconnect() async throws
    // Tenant
    func myStatus() async throws -> TenantRentReporting?
    func start(consentVersion: String) async throws
    func stop() async throws
}

// MARK: - Tenant insurance (step 15)

/// Proof of tenant insurance. The tenant hands it in; the landlord sets the
/// lease's requirement and accepts or asks again. The server decides who
/// sees what.
@MainActor
protocol InsuranceRepositoryProtocol: AnyObject {
    // Landlord
    func compliance() async throws -> [InsuranceComplianceRow]
    func setRequirement(leaseID: String, required: Bool, minLiability: Decimal?) async throws
    func review(policyID: String, accept: Bool, note: String?) async throws
    // Both: a local copy of the proof to preview.
    func file(for policy: Domain.TenantInsurancePolicy) async throws -> URL
    // Tenant
    func myStatus() async throws -> TenantInsuranceStatus?
    func submit(_ draft: TenantInsuranceDraft) async throws
}

// MARK: - Vendor work (step 16)

/// The vendor directory, portal invites, quotes and the final cost. Staff
/// add vendors, invite them and decide quotes; the assigned vendor quotes
/// and invoices. The server checks who may do what.
@MainActor
protocol VendorWorkRepositoryProtocol: AnyObject {
    // Staff
    func addVendor(_ draft: VendorDraft) async throws -> Vendor
    /// A one-time code the vendor enters after signing in.
    func inviteCode(vendorID: String) async throws -> String
    func decide(quoteID: String, approve: Bool, note: String?) async throws
    // Both
    func quotes(requestID: String) async throws -> [Domain.RepairQuote]
    // Vendor
    func submitQuote(requestID: String, amount: Decimal, details: String) async throws
    func submitInvoice(requestID: String, amount: Decimal) async throws
    /// Links the signed-in account to the vendor the code was made for.
    func claim(code: String) async throws
}

// MARK: - Team (step 17)

/// The team, their property access, seats and the activity log. Owners
/// and admins change things; the server enforces scopes with RLS.
@MainActor
protocol TeamRepositoryProtocol: AnyObject {
    func members() async throws -> [TeamMemberAccess]
    func seats() async throws -> SeatUsage
    /// Fails when the plan's seats are full.
    func invite(email: String, role: Domain.User.Role) async throws
    /// Empty means every property.
    func setAccess(memberID: String, propertyIDs: [String]) async throws
    func activity(limit: Int) async throws -> [ActivityEntry]
    /// A one-time link for a guest inspector (Premium).
    func guestInspectionLink(reportID: String) async throws -> SharedLink
}
