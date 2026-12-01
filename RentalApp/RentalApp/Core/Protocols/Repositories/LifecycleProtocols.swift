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
