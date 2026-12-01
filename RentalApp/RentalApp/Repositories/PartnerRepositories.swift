//
//  PartnerRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — Partners and share links on the demo backend.
//
//  The demo never claims a partner is connected or that a link works for
//  someone else: nothing leaves the phone until Supabase and the provider
//  keys are in place.
//

import Foundation
import Observation

// MARK: - Partners

@MainActor
@Observable
final class InMemoryPartnerRepository: PartnerRepositoryProtocol {

    func connections() async throws -> [PartnerConnectionSummary] {
        try await SimulatedLatency.wait(.list)
        return PartnerCatalog.kinds.map { kind in
            PartnerConnectionSummary(
                kind: kind,
                provider: PartnerCatalog.defaultProvider(for: kind),
                status: .notConnected,
                connectedAt: nil,
                lastError: nil
            )
        }
    }
}

// MARK: - Public links

@MainActor
@Observable
final class InMemoryPublicLinkService: PublicLinkServiceProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "publicLinks.issued") private var issued: [Domain.PublicLink] = []

    func issue(_ kind: Domain.PublicLink.Kind, for subjectID: UUID, lasting ttl: TimeInterval?) async throws -> SharedLink {
        try await SimulatedLatency.wait(.write)
        let expires = ttl.map { Date.now.addingTimeInterval($0) }
        let link = Domain.PublicLink(
            id: .init(),
            organizationID: .init(stringLiteral: FakeBackend.workspace.organizationID),
            kind: kind,
            subjectID: subjectID,
            createdBy: nil,
            expiresAt: expires,
            revokedAt: nil,
            lastOpenedAt: nil,
            openCount: 0,
            createdAt: .now,
            updatedAt: .now
        )
        issued.append(link)
        return SharedLink(url: Self.previewURL(kind, subjectID), kind: kind, expiresAt: expires, isLive: false)
    }

    func links(_ kind: Domain.PublicLink.Kind, for subjectID: UUID) async throws -> [Domain.PublicLink] {
        try await SimulatedLatency.wait(.list)
        return issued
            .filter { $0.kind == kind && $0.subjectID == subjectID }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func revoke(_ linkID: Domain.Identifier<Domain.PublicLink>) async throws {
        try await SimulatedLatency.wait(.write)
        guard let index = issued.firstIndex(where: { $0.id == linkID }) else { return }
        let link = issued[index]
        issued[index] = Domain.PublicLink(
            id: link.id, organizationID: link.organizationID, kind: link.kind,
            subjectID: link.subjectID, createdBy: link.createdBy, expiresAt: link.expiresAt,
            revokedAt: link.revokedAt ?? .now, lastOpenedAt: link.lastOpenedAt,
            openCount: link.openCount, createdAt: link.createdAt, updatedAt: .now
        )
    }

    /// Opens the page inside the app (the same page the server renders).
    static func previewURL(_ kind: Domain.PublicLink.Kind, _ subjectID: UUID) -> URL {
        URL(string: "rentos://preview/\(kind.rawValue)/\(subjectID.uuidString)")!
    }
}
