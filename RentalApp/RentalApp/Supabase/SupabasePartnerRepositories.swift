//
//  SupabasePartnerRepositories.swift
//  RentalApp (Purrperty)
//
//  Supabase — Partners and share links.
//
//  Read-only on partner_connections: rows are written by Edge Functions
//  once a provider confirms. Links go through the issue/revoke functions;
//  the token comes back once and only its hash is stored. No
//  organization id is sent anywhere: the server derives it.
//

import Foundation
import Supabase

// MARK: - Partners

@MainActor
final class SupabasePartnerRepository: PartnerRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func connections() async throws -> [PartnerConnectionSummary] {
        do {
            let rows: [Domain.PartnerConnection] = try await client
                .from(Domain.PartnerConnection.tableName)
                .select()
                .execute()
                .value
            return PartnerCatalog.kinds.map { kind in
                guard let row = rows.first(where: { $0.kind == kind }) else {
                    return PartnerConnectionSummary(
                        kind: kind, provider: PartnerCatalog.defaultProvider(for: kind),
                        status: .notConnected, connectedAt: nil, lastError: nil
                    )
                }
                return PartnerConnectionSummary(
                    kind: kind, provider: PartnerCatalog.provider(id: row.provider, kind: kind),
                    status: row.status, connectedAt: row.connectedAt, lastError: row.lastError
                )
            }
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}

// MARK: - Public links

@MainActor
final class SupabasePublicLinkService: PublicLinkServiceProtocol {

    private let client: SupabaseClient
    /// Where `web/pages/` is hosted (Info.plist `PURRPERTY_PAGES_URL`).
    /// Nil until it's set up: links are then preview-only.
    private let pagesURL: URL?

    init(client: SupabaseClient, pagesURL: URL?) {
        self.client = client
        self.pagesURL = pagesURL
    }

    /// The pages URL from Info.plist, if it's a valid https address.
    /// A page address for a token the server issued. The token goes after
    /// "#": browsers never send that part to a server, so it stays out of
    /// logs and Referer headers. Without a pages address the link isn't
    /// live and says so.
    static func link(token: String, kind: Domain.PublicLink.Kind, subjectID: UUID,
                     expiresAt: Date?, pagesURL: URL?) -> SharedLink {
        guard let pagesURL, var parts = URLComponents(url: pagesURL, resolvingAgainstBaseURL: false) else {
            return SharedLink(url: InMemoryPublicLinkService.previewURL(kind, subjectID),
                              kind: kind, expiresAt: expiresAt, isLive: false)
        }
        parts.fragment = token
        return SharedLink(url: parts.url ?? pagesURL, kind: kind, expiresAt: expiresAt, isLive: parts.url != nil)
    }

    static func configuredPagesURL(_ bundle: Bundle = .main) -> URL? {
        guard let raw = bundle.object(forInfoDictionaryKey: "PURRPERTY_PAGES_URL") as? String,
              let url = URL(string: raw.trimmingCharacters(in: .whitespaces)),
              url.scheme == "https", url.host() != nil
        else { return nil }
        return url
    }

    private struct IssueParams: Encodable {
        let p_kind: String
        let p_subject_id: UUID
        /// A Postgres interval, e.g. "2592000 seconds". Nil means no expiry.
        let p_ttl: String?
    }

    func issue(_ kind: Domain.PublicLink.Kind, for subjectID: UUID, lasting ttl: TimeInterval?) async throws -> SharedLink {
        do {
            let token: String = try await client
                .rpc("issue_public_link", params: IssueParams(
                    p_kind: kind.rawValue,
                    p_subject_id: subjectID,
                    p_ttl: ttl.map { "\(Int($0)) seconds" }
                ))
                .execute()
                .value
            return Self.link(token: token, kind: kind, subjectID: subjectID,
                             expiresAt: ttl.map { Date.now.addingTimeInterval($0) }, pagesURL: pagesURL)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func links(_ kind: Domain.PublicLink.Kind, for subjectID: UUID) async throws -> [Domain.PublicLink] {
        do {
            return try await client
                .from(Domain.PublicLink.tableName)
                .select()
                .eq("kind", value: kind.rawValue)
                .eq("subject_id", value: subjectID)
                .order("created_at", ascending: false)
                .execute()
                .value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func revoke(_ linkID: Domain.Identifier<Domain.PublicLink>) async throws {
        do {
            _ = try await client
                .rpc("revoke_public_link", params: ["p_link_id": linkID.rawValue])
                .execute()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}
