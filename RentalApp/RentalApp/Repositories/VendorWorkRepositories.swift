//
//  VendorWorkRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Working with vendors on the demo backend. Vendors added
//  in the app join the seeded directory (and the assign list); quotes are
//  kept on the phone; a final cost becomes a repairs expense the way the
//  server's repair trigger makes one. The demo vendor portal's account is
//  already linked, so an invite code is checked but links nothing new.
//

import Foundation
import Observation

/// Vendors added in the app, shared with the maintenance repository so
/// they can be assigned.
@MainActor
final class DemoVendorDirectory {
    static let shared = DemoVendorDirectory()

    struct Record: Codable, Hashable {
        var id: String
        var company: String
        var contactName: String
        var trade: String
        var email: String?
        var phone: String?
    }

    @WorkspaceLocal(saved: "vendors.added") var records: [Record] = []

    var vendors: [Vendor] {
        records.map {
            Vendor(id: $0.id, name: $0.contactName.isEmpty ? $0.company : $0.contactName, company: $0.company,
                   specialty: TicketCategory(rawValue: $0.trade) ?? .general, rating: 0, completedJobs: 0, responseTime: "New")
        }
    }
}

@MainActor
@Observable
final class InMemoryVendorWorkRepository: VendorWorkRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "vendors.quotes") private var savedQuotes: [Domain.RepairQuote] = []
    @ObservationIgnored @WorkspaceLocal(saved: "vendors.inviteCodes") private var inviteCodes: [String: String] = [:]
    private let accounting: InMemoryAccountingRepository

    init(accounting: InMemoryAccountingRepository) {
        self.accounting = accounting
    }

    private var demoVendor: (id: String, name: String)? {
        InMemoryVendorPortalRepository.demoVendor(in: FakeBackend.shared).map { ($0.id.description, $0.companyName) }
    }

    // MARK: Staff

    func addVendor(_ draft: VendorDraft) async throws -> Vendor {
        try await SimulatedLatency.wait(.write)
        if let problem = draft.problem { throw AppError.validation(problem) }
        let record = DemoVendorDirectory.Record(
            id: "vendor-\(UUID().uuidString.lowercased())", company: draft.company.trimmingCharacters(in: .whitespaces),
            contactName: draft.contactName.trimmingCharacters(in: .whitespaces), trade: draft.trade.rawValue,
            email: draft.email.isEmpty ? nil : draft.email, phone: draft.phone.isEmpty ? nil : draft.phone)
        DemoVendorDirectory.shared.records.append(record)
        return DemoVendorDirectory.shared.vendors.last!
    }

    func inviteCode(vendorID: String) async throws -> String {
        try await SimulatedLatency.wait(.write)
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code = String((0..<8).map { _ in alphabet.randomElement()! })
        inviteCodes = inviteCodes.filter { $0.value != vendorID }
        inviteCodes[code] = vendorID
        return code
    }

    func decide(quoteID: String, approve: Bool, note: String?) async throws {
        try await SimulatedLatency.wait(.write)
        var all = savedQuotes
        guard let index = all.firstIndex(where: { $0.id == quoteID }) else { throw AppError.notFound("Quote") }
        guard all[index].status == .pending else { throw AppError.validation("That quote was already decided.") }
        all[index].status = approve ? .approved : .declined
        all[index].decisionNote = note?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        savedQuotes = all
    }

    // MARK: Both

    func quotes(requestID: String) async throws -> [Domain.RepairQuote] {
        try await SimulatedLatency.wait(.detail)
        return savedQuotes.filter { $0.requestID == requestID && $0.status != .withdrawn }.sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: Vendor

    func submitQuote(requestID: String, amount: Decimal, details: String) async throws {
        try await SimulatedLatency.wait(.write)
        guard amount > 0, amount < 1_000_000 else { throw AppError.validation("Enter the amount.") }
        guard let vendor = demoVendor else { throw AppError.validation("Only the vendor on this job can quote it.") }
        var all = savedQuotes
        for index in all.indices where all[index].requestID == requestID && all[index].vendorID == vendor.id && all[index].status == .pending {
            all[index].status = .withdrawn
        }
        all.append(.init(id: UUID().uuidString, requestID: requestID, vendorID: vendor.id, vendorName: vendor.name,
                         amount: amount.rounded(2), details: details.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                         status: .pending, decisionNote: nil, createdAt: .now))
        savedQuotes = all
    }

    func submitInvoice(requestID: String, amount: Decimal) async throws {
        try await SimulatedLatency.wait(.write)
        guard amount > 0, amount < 1_000_000 else { throw AppError.validation("Enter the final cost.") }
        let title = FakeBackend.shared.requests.first { $0.id.description == requestID }?.title ?? "Repair"
        accounting.addRepairInvoice(requestID: requestID, title: title, vendor: demoVendor?.name, amount: amount.rounded(2))
    }

    func claim(code: String) async throws {
        try await SimulatedLatency.wait(.write)
        let cleaned = code.uppercased().filter { $0.isLetter || $0.isNumber }
        guard inviteCodes.removeValue(forKey: cleaned) != nil else {
            throw AppError.validation("That code didn't work. Ask for a new one.")
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
