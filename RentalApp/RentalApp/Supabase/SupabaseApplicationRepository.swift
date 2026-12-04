//
//  SupabaseApplicationRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — Applications. Staff read through RLS and decide; the
//  applications_guard trigger refuses any change to what an applicant
//  wrote, an approval before everyone has sent their part, and a decline
//  without a reason. Applicants write only through their links
//  (public-pages). Files are read with short-lived signed URLs.
//

import Foundation
import Supabase

@MainActor
final class SupabaseApplicationRepository: ApplicationRepositoryProtocol {

    private let client: SupabaseClient
    private let pagesURL: URL?

    init(client: SupabaseClient, pagesURL: URL?) {
        self.client = client
        self.pagesURL = pagesURL
    }

    func applications(listingID: String?) async throws -> [ApplicationDetail] {
        do {
            var query = client.from(Domain.Application.tableName).select().is("deleted_at", value: nil)
            if let listingID { query = query.eq("listing_id", value: listingID) }
            let applications: [Domain.Application] = try await query.order("created_at", ascending: false)
                .limit(200).execute().value
            return try await details(applications)
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func application(id: String) async throws -> ApplicationDetail {
        do {
            let application: Domain.Application = try await client.from(Domain.Application.tableName).select()
                .eq("id", value: id).single().execute().value
            guard let detail = try await details([application]).first else { throw AppError.notFound("Application") }
            return detail
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func invite(leadID: String) async throws -> ApplicationInvite {
        struct Params: Encodable { let p_lead_id: String }
        struct Result: Decodable { let application_id: String; let person_id: String; let token: String }
        do {
            let result: Result = try await client.rpc("invite_application", params: Params(p_lead_id: leadID)).execute().value
            let personID = UUID(uuidString: result.person_id) ?? UUID()
            let link = SupabasePublicLinkService.link(token: result.token, kind: .application, subjectID: personID,
                                                      expiresAt: .now.addingTimeInterval(30 * 86_400), pagesURL: pagesURL)
            return ApplicationInvite(applicationID: result.application_id, personID: result.person_id, link: link)
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func decide(_ status: Domain.Application.Status, reason: Domain.Application.DeclineReason?,
                note: String?, applicationID: String) async throws -> Domain.Application {
        struct Patch: Encodable { let status: String; let decline_reason: String?; let decline_note: String? }
        let declined = status == .declined
        do {
            return try await client.from(Domain.Application.tableName)
                .update(Patch(status: status.rawValue, decline_reason: declined ? reason?.rawValue : nil,
                              decline_note: declined ? note?.trimmingCharacters(in: .whitespacesAndNewlines) : nil))
                .eq("id", value: applicationID).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func setStaffNote(_ note: String?, applicationID: String) async throws -> Domain.Application {
        struct Patch: Encodable { let staff_note: String? }
        let note = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            return try await client.from(Domain.Application.tableName)
                .update(Patch(staff_note: note?.isEmpty == true ? nil : note))
                .eq("id", value: applicationID).select().single().execute().value
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    /// Downloaded through RLS (staff of the organization only) and kept
    /// in temporary storage for Quick Look, which can't open web addresses.
    func documentURL(_ document: Domain.ApplicationDocument) async throws -> URL {
        do {
            let data = try await client.storage.from(Domain.ApplicationDocument.bucket).download(path: document.path)
            return try document.localCopy(of: data)
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func deleteDocuments(applicationID: String) async throws {
        do {
            let files: [Domain.ApplicationDocument] = try await client.from(Domain.ApplicationDocument.tableName).select()
                .eq("application_id", value: applicationID).execute().value
            guard !files.isEmpty else { return }
            _ = try await client.storage.from(Domain.ApplicationDocument.bucket).remove(paths: files.map(\.path))
            try await client.from(Domain.ApplicationDocument.tableName).delete()
                .eq("application_id", value: applicationID).execute()
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    // MARK: Helpers

    private func details(_ applications: [Domain.Application]) async throws -> [ApplicationDetail] {
        let ids = applications.map(\.id.description)
        guard !ids.isEmpty else { return [] }
        async let peopleRead: [Domain.ApplicationPerson] = client.from(Domain.ApplicationPerson.tableName).select()
            .in("application_id", values: ids).order("created_at", ascending: true).execute().value
        async let documentsRead: [Domain.ApplicationDocument] = client.from(Domain.ApplicationDocument.tableName).select()
            .in("application_id", values: ids).order("created_at", ascending: true).execute().value
        let (people, documents) = try await (peopleRead, documentsRead)
        return applications.map { application in
            ApplicationDetail(application: application,
                              people: people.filter { $0.applicationID == application.id },
                              documents: documents.filter { $0.applicationID == application.id })
        }
    }
}
