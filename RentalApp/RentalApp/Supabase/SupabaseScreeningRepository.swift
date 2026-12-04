//
//  SupabaseScreeningRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Screening. Asking goes through the screening-request Edge
//  Function (request_screening decides, as the caller; the function then
//  opens the case with the company). Results arrive by the company's signed
//  webhook; staff read them through RLS. Document checks go through
//  document-check, which enforces Premium on the server.
//

import Foundation
import Supabase

@MainActor
final class SupabaseScreeningRepository: ScreeningRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    func screenings(applicationID: String) async throws -> [Domain.ScreeningRequest] {
        do {
            return try await client.from(Domain.ScreeningRequest.tableName).select()
                .eq("application_id", value: applicationID).order("created_at", ascending: true).execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func request(personID: String, checks: [Domain.ScreeningRequest.Check],
                 payer: Domain.ScreeningRequest.Payer) async throws -> Domain.ScreeningRequest {
        struct Body: Encodable { let person_id: String; let checks: [String]; let payer: String }
        struct Answer: Decodable { let id: String }
        do {
            let answer: Answer = try await client.functions.invoke(
                "screening-request",
                options: FunctionInvokeOptions(body: Body(person_id: personID, checks: checks.map(\.rawValue), payer: payer.rawValue)))
            return try await client.from(Domain.ScreeningRequest.tableName).select()
                .eq("id", value: answer.id).single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func cancel(requestID: String) async throws {
        struct Params: Encodable { let p_request_id: String }
        do {
            try await client.rpc("cancel_screening", params: Params(p_request_id: requestID)).execute()
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func reportURL(_ request: Domain.ScreeningRequest) async throws -> URL {
        guard let path = request.reportPath else {
            throw AppError.validation("\(request.providerName) hasn't sent the report yet.")
        }
        do {
            let data = try await client.storage.from(Domain.ScreeningRequest.bucket).download(path: path)
            let folder = FileManager.default.temporaryDirectory.appending(path: "screening/\(request.id)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: "Screening report.pdf")
            try data.write(to: url, options: .completeFileProtection)
            return url
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func checkDocument(_ document: Domain.ApplicationDocument) async throws -> Domain.ApplicationDocument {
        struct Body: Encodable { let document_id: String }
        struct Answer: Decodable { let status: String }
        do {
            let _: Answer = try await client.functions.invoke(
                "document-check", options: FunctionInvokeOptions(body: Body(document_id: document.id.description)))
            return try await client.from(Domain.ApplicationDocument.tableName).select()
                .eq("id", value: document.id.description).single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }
}
