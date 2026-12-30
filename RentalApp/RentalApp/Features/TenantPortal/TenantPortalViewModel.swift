//
//  TenantPortalViewModel.swift
//  RentalApp (Purrperty)
//
//  Tenant Portal — Everything a tenant sees about their own tenancy:
//  lease, rent account, requests for their unit, and their landlord.
//
//  One model for the whole portal, so the four tabs always agree. It
//  reads through the same repositories the staff app uses, scoped to
//  this tenant; on the server, RLS is what enforces that scope.
//

import SwiftUI
import Observation
import OSLog

@MainActor
@Observable
final class TenantPortalViewModel {

    enum Phase: Equatable {
        case loading
        /// Signed in, but no landlord has linked this account to a lease.
        case notLinked
        case ready
        case failed(String)
    }

    // MARK: Dependencies

    private let portal: TenantPortalRepositoryProtocol
    private let tenants: TenantRepositoryProtocol
    private let payments: PaymentRepositoryProtocol
    private let maintenance: MaintenanceRepositoryProtocol
    private let conditionReportsRepo: ConditionReportRepositoryProtocol?
    private let signaturesRepo: SignatureRepositoryProtocol?
    private let showingsRepo: ShowingRepositoryProtocol?
    let visitTracker: RepairVisitTracker
    let session: AuthSession

    // MARK: State

    private(set) var phase: Phase = .loading
    private(set) var account: PortalAccount?
    private(set) var lease: LeaseSummary?
    private(set) var ledger: TenantLedger?
    private(set) var requests: [MaintenanceTicket] = []
    /// Move-in and move-out reports on their leases, to read and sign.
    private(set) var conditionReports: [Domain.Inspection] = []
    /// Documents sent to them to sign (and ones they've signed).
    private(set) var envelopes: [EnvelopeDetail] = []
    /// Viewings booked in their home while the tenancy is ending
    /// (RTA s.26(3)), so they know when people are coming. Never who.
    private(set) var viewings: [Domain.ShowingSlot] = []

    init(
        session: AuthSession,
        portal: TenantPortalRepositoryProtocol,
        tenants: TenantRepositoryProtocol,
        payments: PaymentRepositoryProtocol,
        maintenance: MaintenanceRepositoryProtocol,
        conditionReports: ConditionReportRepositoryProtocol? = nil,
        signatures: SignatureRepositoryProtocol? = nil,
        showings: ShowingRepositoryProtocol? = nil,
        visitTracker: RepairVisitTracker
    ) {
        self.showingsRepo = showings
        self.signaturesRepo = signatures
        self.conditionReportsRepo = conditionReports
        self.visitTracker = visitTracker
        self.session = session
        self.portal = portal
        self.tenants = tenants
        self.payments = payments
        self.maintenance = maintenance
    }

    // MARK: Loading

    func load() async {
        do {
            guard let account = try await portal.account(for: session) else {
                phase = .notLinked
                return
            }
            self.account = account
            async let lease = tenants.lease(forTenantID: account.tenantID)
            async let ledger = payments.ledger(forTenantID: account.tenantID)
            let loadedLease = try await lease
            self.lease = loadedLease
            self.ledger = try await ledger
            // Only what was reported since they moved in: earlier requests
            // belong to whoever lived there before.
            self.requests = try await loadRequests(unitID: loadedLease.unitID)
                .filter { $0.createdAt.map { $0 >= loadedLease.start } ?? true }
            await loadConditionReports()
            await loadEnvelopes()
            viewings = (try? await showingsRepo?.viewingsInMyHome()) ?? viewings
            phase = .ready
            for request in requests { await visitTracker.jobChanged(request) }
            await visitTracker.refresh()
        } catch is CancellationError {
            // The view went away mid-load; the next appearance tries again.
        } catch {
            AppLog.sync.failure("Tenant portal load failed", error: error)
            if phase != .ready {
                phase = .failed((error as? AppError ?? .unknown).errorDescription ?? "")
            }
        }
    }

    func loadEnvelopes() async {
        guard let repo = signaturesRepo, let account else { return }
        envelopes = (try? await repo.waitingForMe(tenantID: account.tenantID, userID: nil)) ?? envelopes
    }

    /// Separate so a signed report can refresh just this.
    func loadConditionReports() async {
        guard let repo = conditionReportsRepo, let account else { return }
        conditionReports = (try? await repo.tenantReports(tenantID: account.tenantID)) ?? conditionReports
    }

    private func loadRequests(unitID: String) async throws -> [MaintenanceTicket] {
        let query = MaintenanceQuery(
            filter: MaintenanceFilter(unitID: unitID),
            sort: SortOrder(.createdAt, .descending),
            page: PageRequest(page: 0, size: 100)
        )
        return try await maintenance.tickets(matching: query, forceRefresh: false).items
    }

    // MARK: Derived

    var firstName: String {
        let name = account?.tenantName ?? session.fullName
        return name.split(separator: " ").first.map(String.init) ?? name
    }

    var openRequests: [MaintenanceTicket] { requests.filter { $0.status != .done } }
    var closedRequests: [MaintenanceTicket] { requests.filter { $0.status == .done } }

    // MARK: Paperwork

    /// Documents waiting on this tenant's signature.
    var envelopesToSign: [EnvelopeDetail] {
        guard let me = signerID else { return [] }
        return envelopes.filter { $0.currentSigner?.tenantID?.rawValue == me }
    }

    var reportsToSign: [Domain.Inspection] { conditionReports.filter { $0.tenantSignedAt == nil } }

    /// Everything they've signed in the app.
    var documentsSigned: Int {
        let mine = signerID.map { me in
            envelopes.count { $0.signers.contains { $0.tenantID?.rawValue == me && $0.status == .signed } }
        } ?? 0
        return mine + conditionReports.count { $0.tenantSignedAt != nil }
    }

    private var signerID: UUID? { account.map { SignerIdentity.uuid(for: $0.tenantID) } }

    /// The next date rent falls due, on the lease's usual day.
    var nextRentDue: Date? {
        guard let lease else { return nil }
        let calendar = Calendar.current
        let day = calendar.component(.day, from: lease.start)
        let today = calendar.startOfDay(for: .now)
        for offset in 0...2 {
            guard let month = calendar.date(byAdding: .month, value: offset, to: today.startOfMonth),
                  let due = calendar.date(byAdding: .day, value: day - 1, to: month) else { continue }
            if due > today { return due }
        }
        return nil
    }

    var isRenewalDue: Bool {
        guard let end = lease?.end else { return false }
        let days = Calendar.current.dateComponents([.day], from: .now, to: end).day ?? .max
        return days <= 60 && days >= 0
    }

    /// Where a new request is reported: this tenant's home, fixed.
    var requestLocation: RequestLocation? {
        guard let lease, let account else { return nil }
        return RequestLocation(
            propertyID: lease.propertyID,
            propertyName: lease.propertyName,
            unitID: lease.unitID,
            unitName: lease.unitName,
            tenantName: account.tenantName
        )
    }
}
