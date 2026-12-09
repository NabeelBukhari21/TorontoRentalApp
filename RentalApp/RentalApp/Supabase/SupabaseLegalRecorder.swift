//
//  SupabaseLegalRecorder.swift
//  RentalApp (Purrperty)
//
//  Supabase — Legal acceptances kept on the server (`legal_acceptances`).
//  Insert-only for the user, timestamped by the server; accepting the same
//  version again is a no-op (`accept_legal_document`). The gate only opens
//  once this write succeeds, so an acceptance never exists on one phone
//  alone.
//

import Foundation
import Supabase

struct SupabaseLegalRecorder: LegalAcceptanceRecording {

    let client: SupabaseClient

    private struct Row: Decodable {
        let document: String
        let version: Int
        let acceptedAt: Date
        let appVersion: String?

        enum CodingKeys: String, CodingKey {
            case document, version
            case acceptedAt = "accepted_at"
            case appVersion = "app_version"
        }
    }

    func fetchAcceptances() async throws -> [LegalAcceptance] {
        do {
            let rows: [Row] = try await client.from("legal_acceptances")
                .select("document, version, accepted_at, app_version")
                .execute().value
            return rows.compactMap { row in
                guard let document = LegalDocument(rawValue: row.document) else { return nil }
                return LegalAcceptance(document: document, version: row.version,
                                       acceptedAt: row.acceptedAt, appVersion: row.appVersion ?? "")
            }
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func record(_ acceptance: LegalAcceptance) async throws {
        struct Params: Encodable {
            let p_document: String
            let p_version: Int
            let p_app_version: String
        }
        do {
            try await client.rpc("accept_legal_document", params: Params(
                p_document: acceptance.document.rawValue,
                p_version: acceptance.version,
                p_app_version: acceptance.appVersion
            )).execute()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}
