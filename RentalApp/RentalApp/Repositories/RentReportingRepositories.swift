//
//  RentReportingRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Rent reporting on the demo backend. FrontLobby isn't
//  here, so the demo is honest about it: connecting is marked "(demo)",
//  and nothing is ever sent, so no month shows as reported.
//

import Foundation
import Observation

@MainActor
@Observable
final class InMemoryRentReportingRepository: RentReportingRepositoryProtocol {

    private struct Enrollment: Codable, Hashable {
        var tenantID: String
        var consentedAt: Date
    }

    @ObservationIgnored @WorkspaceLocal(saved: "rentReporting.account") private var account: String? = nil
    @ObservationIgnored @WorkspaceLocal(saved: "rentReporting.enrollment") private var enrollment: Enrollment? = nil

    // MARK: Landlord

    func overview() async throws -> RentReportingOverview {
        try await SimulatedLatency.wait(.list)
        guard let account else { return .off }
        let tenant = InMemoryTenantPortalRepository.demoTenant(in: FakeBackend.shared)
        let enrolled = enrollment.flatMap { row in
            tenant.map { RentReportingOverview.EnrolledTenant(id: row.tenantID, name: $0.fullName, since: row.consentedAt) }
        }
        return RentReportingOverview(isConnected: true, account: account, enrolled: enrolled.map { [$0] } ?? [], monthsSent: 0)
    }

    func connect(account: String) async throws {
        try await SimulatedLatency.wait(.write)
        let trimmed = account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { throw AppError.validation("Enter your FrontLobby account id or email.") }
        self.account = trimmed
    }

    func disconnect() async throws {
        try await SimulatedLatency.wait(.write)
        account = nil
    }

    // MARK: Tenant

    func myStatus() async throws -> TenantRentReporting? {
        try await SimulatedLatency.wait(.detail)
        return TenantRentReporting(
            provider: account == nil ? nil : "frontlobby",
            consentVersion: RentReportingConsent.version,
            enrollment: enrollment.map { .init(id: $0.tenantID, consentedAt: $0.consentedAt, provider: "frontlobby") },
            monthsSent: 0, lastMonthSent: nil)
    }

    func start(consentVersion: String) async throws {
        try await SimulatedLatency.wait(.write)
        guard account != nil else { throw AppError.validation("Your landlord doesn't offer rent reporting yet.") }
        guard consentVersion == RentReportingConsent.version else { throw AppError.validation("Please read the latest wording and try again.") }
        guard enrollment == nil else { return }
        guard let tenant = InMemoryTenantPortalRepository.demoTenant(in: FakeBackend.shared) else {
            throw AppError.validation("There's no current lease to report.")
        }
        enrollment = Enrollment(tenantID: tenant.id.description, consentedAt: .now)
    }

    func stop() async throws {
        try await SimulatedLatency.wait(.write)
        guard enrollment != nil else { throw AppError.validation("Rent reporting is already off.") }
        enrollment = nil
    }
}
