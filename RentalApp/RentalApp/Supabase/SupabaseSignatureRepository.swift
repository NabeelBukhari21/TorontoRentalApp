//
//  SupabaseSignatureRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — E-signatures.
//
//  Staff build a draft (envelope row, PDF upload, signer rows), then
//  send_envelope() freezes it with the PDF's SHA-256. Signing goes through
//  sign_envelope(), which checks order and turn and records the IP the
//  server sees. The last signature triggers the seal-envelope function.
//  Nobody can edit history: signature_events has no write policy.
//

import Foundation
import Supabase
import CryptoKit

@MainActor
final class SupabaseSignatureRepository: SignatureRepositoryProtocol {

    private let client: SupabaseClient
    private static let bucket = "signatures"

    init(client: SupabaseClient) {
        self.client = client
    }

    // MARK: Reads

    func envelopes(subjectKind: String?, subjectID: UUID?) async throws -> [EnvelopeDetail] {
        do {
            var query = client.from(Domain.SignatureEnvelope.tableName).select()
            if let subjectKind { query = query.eq("subject_kind", value: subjectKind) }
            if let subjectID { query = query.eq("subject_id", value: subjectID) }
            let rows: [Domain.SignatureEnvelope] = try await query.order("created_at", ascending: false).limit(100).execute().value
            return try await details(rows)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func envelope(id: String) async throws -> EnvelopeDetail {
        do {
            let row: Domain.SignatureEnvelope = try await client.from(Domain.SignatureEnvelope.tableName)
                .select().eq("id", value: id).single().execute().value
            guard let detail = try await details([row]).first else { throw AppError.notFound("Document") }
            return detail
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func waitingForMe(tenantID: String?, userID: String?) async throws -> [EnvelopeDetail] {
        // RLS shows a signer only envelopes they're on; staff see all, so
        // narrow to rows where they're the signer.
        do {
            var query = client.from(Domain.SignatureSigner.tableName).select("envelope_id")
            if let userID { query = query.eq("user_id", value: userID) }
            struct Row: Decodable { let envelope_id: String }
            let ids: [Row] = try await query.execute().value
            guard !ids.isEmpty else { return [] }
            let rows: [Domain.SignatureEnvelope] = try await client.from(Domain.SignatureEnvelope.tableName)
                .select().in("id", values: ids.map(\.envelope_id)).neq("status", value: "draft")
                .order("created_at", ascending: false).execute().value
            return try await details(rows)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    private func details(_ rows: [Domain.SignatureEnvelope]) async throws -> [EnvelopeDetail] {
        guard !rows.isEmpty else { return [] }
        let ids = rows.map(\.id.description)
        let signers: [Domain.SignatureSigner] = try await client.from(Domain.SignatureSigner.tableName)
            .select(Domain.SignatureSigner.columns).in("envelope_id", values: ids).order("position").execute().value
        let events: [Domain.SignatureEvent] = try await client.from(Domain.SignatureEvent.tableName)
            .select("id, envelope_id, signer_id, kind, at, actor_name, ip, detail")
            .in("envelope_id", values: ids).order("at").execute().value
        return rows.map { envelope in
            EnvelopeDetail(envelope: envelope,
                           signers: signers.filter { $0.envelopeID == envelope.id },
                           events: events.filter { $0.envelopeID == envelope.id })
        }
    }

    func documentURL(for envelope: Domain.SignatureEnvelope) async throws -> URL {
        guard let path = envelope.sealedPath ?? envelope.documentPath else { throw AppError.notFound("Document") }
        do {
            // Quick Look needs a local file.
            let data = try await client.storage.from(Self.bucket).download(path: path)
            let url = FileManager.default.temporaryDirectory
                .appending(path: "\(envelope.title.replacingOccurrences(of: "/", with: "-"))\(envelope.sealedPath == nil ? "" : " (signed)").pdf")
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    // MARK: Sending

    private struct NewEnvelope: Encodable {
        let title: String
        let message: String?
        let reminder_every_days: Int
        let subject_kind: String?
        let subject_id: UUID?
    }

    private struct NewSigner: Encodable {
        let envelope_id: String
        let position: Int
        let name: String
        let email: String?
        let role: String
        let tenant_id: String?
        let user_id: String?
    }

    private struct SendParams: Encodable {
        let p_envelope_id: String
        let p_document_sha256: String
    }

    func send(_ draft: EnvelopeDraft) async throws -> EnvelopeDetail {
        if let problem = draft.problem { throw AppError.validation(problem) }
        let created: Domain.SignatureEnvelope
        do {
            created = try await client.from(Domain.SignatureEnvelope.tableName)
                .insert(NewEnvelope(
                    title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
                    message: draft.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : draft.message,
                    reminder_every_days: draft.reminderEveryDays,
                    subject_kind: draft.subjectKind, subject_id: draft.subjectID))
                .select().single().execute().value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }

        let id = created.id.description.lowercased()
        do {
            let path = "\(created.organizationID.description.lowercased())/\(id)/original.pdf"
            try await client.storage.from(Self.bucket).upload(path, data: draft.pdf, options: FileOptions(contentType: "application/pdf"))
            _ = try await client.from(Domain.SignatureEnvelope.tableName)
                .update(["document_path": path]).eq("id", value: id).execute()
            let rows = draft.signers.enumerated().map { index, signer in
                NewSigner(envelope_id: id, position: index + 1,
                          name: signer.name.trimmingCharacters(in: .whitespacesAndNewlines),
                          email: signer.email.trimmingCharacters(in: .whitespaces).isEmpty ? nil : signer.email,
                          role: signer.role.rawValue, tenant_id: signer.tenantID, user_id: signer.userID)
            }
            _ = try await client.from(Domain.SignatureSigner.tableName).insert(rows).execute()
            let sha = SHA256.hash(data: draft.pdf).map { String(format: "%02x", $0) }.joined()
            _ = try await client.rpc("send_envelope", params: SendParams(p_envelope_id: id, p_document_sha256: sha)).execute()
            return try await envelope(id: id)
        } catch {
            // Don't leave a half-made draft behind.
            _ = try? await client.from(Domain.SignatureEnvelope.tableName).delete().eq("id", value: id).execute()
            throw SupabaseErrorMapper.map(error)
        }
    }

    func void(envelopeID: String, reason: String) async throws -> EnvelopeDetail {
        do {
            _ = try await client.rpc("void_envelope", params: ["p_envelope_id": envelopeID, "p_reason": reason]).execute()
            return try await envelope(id: envelopeID)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    // MARK: Signing

    func markViewed(signerID: String) async {
        _ = try? await client.rpc("view_envelope", params: ["p_signer_id": signerID]).execute()
    }

    private struct SignParams: Encodable {
        let p_signer_id: String
        let p_typed_name: String
        let p_signature_png_base64: String
        let p_consent: Bool
    }

    private struct SignResult: Decodable {
        let envelope_id: String
        let all_signed: Bool
    }

    func sign(signerID: String, typedName: String, signaturePNG: Data) async throws -> EnvelopeDetail {
        do {
            // The consent checkbox is required before this can be called.
            let result: SignResult = try await client.rpc("sign_envelope", params: SignParams(
                p_signer_id: signerID, p_typed_name: typedName,
                p_signature_png_base64: signaturePNG.base64EncodedString(), p_consent: true
            )).execute().value
            if result.all_signed {
                // Best effort: if it fails, the envelope stays "signed" and
                // can be sealed again from its page.
                _ = try? await client.functions.invoke("seal-envelope",
                                                       options: FunctionInvokeOptions(body: ["envelope_id": result.envelope_id]))
            }
            return try await envelope(id: result.envelope_id)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func decline(signerID: String, reason: String?) async throws -> EnvelopeDetail {
        do {
            _ = try await client.rpc("decline_envelope", params: ["p_signer_id": signerID, "p_reason": reason ?? ""]).execute()
            struct Row: Decodable { let envelope_id: String }
            let row: Row = try await client.from(Domain.SignatureSigner.tableName)
                .select("envelope_id").eq("id", value: signerID).single().execute().value
            return try await envelope(id: row.envelope_id)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}
