//
//  SupabaseHomeGuideRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — The Home Guide.
//
//  RLS decides who sees what (staff: their organization; a tenant: their
//  building and unit, while their lease is current). The organization is
//  never sent: inserts are stamped from the session. Tenants record
//  questions through ask_home_guide(), which checks the unit is theirs.
//

import Foundation
import Supabase

@MainActor
final class SupabaseHomeGuideRepository: HomeGuideRepositoryProtocol {

    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func guide(propertyID: String, unitID: String?) async throws -> HomeGuide {
        do {
            var query = client
                .from(Domain.HomeGuideEntry.tableName)
                .select()
                .eq("property_id", value: propertyID)
                .is("deleted_at", value: nil)
            // Shared entries, plus this unit's.
            query = if let unitID {
                query.or("unit_id.is.null,unit_id.eq.\(unitID)")
            } else {
                query.is("unit_id", value: nil)
            }
            let entries: [Domain.HomeGuideEntry] = try await query
                .order("section")
                .order("position")
                .execute()
                .value
            return HomeGuide(propertyID: propertyID, unitID: unitID, entries: entries)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    private struct EntryRow: Encodable {
        let property_id: String
        let unit_id: String?
        let section: String
        let title: String
        let body: String
        let is_private: Bool
    }

    func save(_ draft: HomeGuideEntryDraft) async throws -> Domain.HomeGuideEntry {
        if let problem = draft.problem { throw AppError.validation(problem) }
        let row = EntryRow(
            property_id: draft.propertyID, unit_id: draft.unitID, section: draft.section.rawValue,
            title: draft.trimmedTitle, body: draft.trimmedBody, is_private: draft.isPrivate
        )
        do {
            if let id = draft.id {
                return try await client.from(Domain.HomeGuideEntry.tableName)
                    .update(row).eq("id", value: id).select().single().execute().value
            }
            return try await client.from(Domain.HomeGuideEntry.tableName)
                .insert(row).select().single().execute().value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func deleteEntry(id: String) async throws {
        do {
            _ = try await client.from(Domain.HomeGuideEntry.tableName)
                .update(["deleted_at": Date()]).eq("id", value: id).execute()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func openQuestions(propertyID: String?) async throws -> [Domain.HomeGuideQuestion] {
        do {
            var query = client.from(Domain.HomeGuideQuestion.tableName)
                .select()
                .eq("status", value: Domain.HomeGuideQuestion.Status.forwarded.rawValue)
            if let propertyID { query = query.eq("property_id", value: propertyID) }
            return try await query.order("created_at", ascending: false).limit(100).execute().value
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    func setStatus(_ status: Domain.HomeGuideQuestion.Status, forQuestion id: String) async throws {
        do {
            _ = try await client.from(Domain.HomeGuideQuestion.tableName)
                .update(["status": status.rawValue]).eq("id", value: id).execute()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    private struct AskParams: Encodable {
        let p_unit_id: String
        let p_question: String
        let p_answered_entry_id: String?
    }

    func ask(_ question: String, unitID: String, answeredBy entryID: String?) async throws {
        do {
            _ = try await client.rpc("ask_home_guide", params: AskParams(
                p_unit_id: unitID, p_question: String(question.prefix(500)), p_answered_entry_id: entryID
            )).execute()
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}

// MARK: - Remote answers

/// Asks the `home-guide-answer` Edge Function. The tenant sends only the
/// question; the server builds the prompt from non-private entries.
@MainActor
final class SupabaseHomeGuideAnswerer: HomeGuideRemoteAnswering {

    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    private struct Body: Encodable {
        let unit_id: String
        let question: String
    }

    func answer(_ question: String, unitID: String) async throws -> HomeGuideRemoteAnswer {
        do {
            return try await client.functions.invoke(
                "home-guide-answer",
                options: FunctionInvokeOptions(body: Body(unit_id: unitID, question: question))
            )
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }
}
