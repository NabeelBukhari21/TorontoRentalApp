//
//  OnlinePaymentRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Online rent payments on the demo backend. Stripe isn't
//  here, so the demo stands in for it honestly: connecting payouts marks
//  the account ready, a card payment is paid at once, and a bank debit
//  (PAD) shows "on its way" for a few seconds before it lands (it takes
//  about five business days for real). A paid payment is recorded on the
//  rent roll the way the server's webhook does, as the month's rent.
//

import Foundation
import Observation

@MainActor
@Observable
final class InMemoryOnlinePaymentRepository: OnlinePaymentRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "online.settings") private var savedSettings = Domain.RentPaymentSettings()
    @ObservationIgnored @WorkspaceLocal(saved: "online.accounts") private var accounts: [Domain.PayoutAccount] = []
    @ObservationIgnored @WorkspaceLocal(saved: "online.payments") private var payments: [Domain.OnlinePayment] = []
    @ObservationIgnored @WorkspaceLocal(saved: "online.autopay") private var autopay: TenantRentOptions.Autopay? = nil
    private let rent: PaymentRepositoryProtocol

    /// How long the demo's bank debit takes to land.
    static let demoSettlement: TimeInterval = 8

    init(payments: PaymentRepositoryProtocol) {
        rent = payments
    }

    // MARK: Landlord

    func settings() async throws -> Domain.RentPaymentSettings { savedSettings }

    func save(_ settings: Domain.RentPaymentSettings) async throws {
        try await SimulatedLatency.wait(.write)
        guard settings.allowCard || settings.allowPAD else { throw AppError.validation("Keep at least one way to pay.") }
        savedSettings = settings
    }

    func payoutAccounts() async throws -> [Domain.PayoutAccount] { accounts }

    func onboardingURL(propertyID: String?) async throws -> URL? {
        try await SimulatedLatency.wait(.write)
        if !accounts.contains(where: { $0.propertyID == propertyID }) {
            accounts.append(.init(id: .init(), propertyID: propertyID, label: propertyID == nil ? "Company account (demo)" : "Property account (demo)",
                                  detailsSubmitted: true, chargesEnabled: true, payoutsEnabled: true))
        }
        return nil
    }

    func refreshPayoutAccounts() async throws {}

    func recentPayments() async throws -> [Domain.OnlinePayment] {
        try await settle()
        return payments.sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: Tenant

    private func demoRow() async throws -> RentRollRow? {
        guard let tenant = InMemoryTenantPortalRepository.demoTenant(in: FakeBackend.shared) else { return nil }
        return try await rent.rentRoll(for: .now, forceRefresh: true).rows.first { $0.tenantID == tenant.id.description }
    }

    func rentOptions() async throws -> TenantRentOptions? {
        try await settle()
        guard let row = try await demoRow() else { return nil }
        let inFlight = payments.filter { $0.status == .processing && $0.leaseID == row.id }.reduce(Decimal(0)) { $0 + $1.amount }
        return TenantRentOptions(
            leaseID: row.id, rent: Decimal(row.amountDue), dueOn: row.dueOn,
            owing: max(0, Decimal(row.outstanding) - inFlight),
            acceptsOnline: savedSettings.acceptsOnline && accounts.contains { $0.chargesEnabled },
            allowCard: savedSettings.allowCard, allowPAD: savedSettings.allowPAD, allowAutopay: savedSettings.allowAutopay,
            autopay: autopay)
    }

    func payURL() async throws -> URL? { nil }
    func autopayURL() async throws -> URL? { nil }

    func cancelAutopay(id: String) async throws {
        try await SimulatedLatency.wait(.write)
        autopay = nil
    }

    func myPayments() async throws -> [Domain.OnlinePayment] {
        try await settle()
        return payments.sorted { $0.createdAt > $1.createdAt }
    }

    func demoPay(method: Domain.OnlinePayment.Method, autopay turnOn: Bool) async throws {
        try await SimulatedLatency.wait(.write)
        if turnOn {
            autopay = .init(id: UUID().uuidString, method: method,
                            description: method == .card ? "Visa ••4242 (demo)" : "RBC ••6789 (demo)")
            return
        }
        guard let row = try await demoRow(), let options = try await rentOptions(), options.owing > 0 else {
            throw AppError.validation("Nothing is owed right now.")
        }
        let payment = Domain.OnlinePayment(
            id: .init(), leaseID: row.id, tenantID: row.tenantID, propertyID: "", rentMonth: row.dueOn.startOfMonth,
            amount: options.owing, platformFee: 0, method: method, status: method == .card ? .succeeded : .processing,
            autopay: false, failureReason: nil, createdAt: .now, updatedAt: .now)
        payments.append(payment)
        if method == .card { try await record(payment, row: row) }
    }

    // MARK: The webhook's part

    /// A demo bank debit lands after a few seconds.
    private func settle() async throws {
        for index in payments.indices where payments[index].status == .processing
            && Date.now.timeIntervalSince(payments[index].createdAt) >= Self.demoSettlement {
            payments[index].status = .succeeded
            payments[index].updatedAt = .now
            if let row = try await demoRow() { try await record(payments[index], row: row) }
        }
    }

    private func record(_ payment: Domain.OnlinePayment, row: RentRollRow) async throws {
        try await rent.record(PaymentDraft(
            tenantID: row.tenantID, month: payment.rentMonth, amount: NSDecimalNumber(decimal: payment.amount).intValue,
            method: payment.method == .acssDebit ? .preAuthorizedDebit : .card,
            reference: "Paid online", note: "Through Stripe (demo)"))
    }
}
