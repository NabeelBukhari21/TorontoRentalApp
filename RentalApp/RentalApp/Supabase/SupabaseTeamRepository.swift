//
//  SupabaseTeamRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — The team. Members are the organization's users plus open
//  invites; access limits are member_property_scopes (set with
//  set_member_scope, owners and admins only); invite_member checks seats;
//  the activity log is the activities table (staff only, by RLS).
//

import Foundation
import Supabase

@MainActor
final class SupabaseTeamRepository: TeamRepositoryProtocol {

    private let client: SupabaseClient
    private let publicLinks: PublicLinkServiceProtocol

    init(client: SupabaseClient, publicLinks: PublicLinkServiceProtocol) {
        self.client = client
        self.publicLinks = publicLinks
    }

    private struct UserRow: Decodable {
        let id: String
        let email: String
        let full_name: String
        let role: Domain.User.Role
    }
    private struct InviteRow: Decodable {
        let email: String
        let role: Domain.User.Role
        let accepted_at: Date?
    }
    private struct ScopeRow: Decodable {
        let user_id: String
        let property_id: String
    }

    func members() async throws -> [TeamMemberAccess] {
        do {
            async let users: [UserRow] = client.from("users").select("id, email, full_name, role")
                .is("deleted_at", value: nil).order("created_at").execute().value
            async let invites: [InviteRow] = client.from("organization_invites").select("email, role, accepted_at")
                .is("accepted_at", value: nil).gt("expires_at", value: ISO8601DateFormatter().string(from: .now)).execute().value
            async let scopes: [ScopeRow] = client.from("member_property_scopes").select("user_id, property_id").execute().value
            let (u, i, s) = try await (users, invites, scopes)
            let joined = u.map { user in
                TeamMemberAccess(id: user.id, name: user.full_name.isEmpty ? user.email : user.full_name, email: user.email,
                                 role: user.role, isInvited: false,
                                 propertyIDs: s.filter { $0.user_id == user.id }.map(\.property_id))
            }
            let pending = i.filter { invite in !u.contains { $0.email.lowercased() == invite.email } }.map { invite in
                TeamMemberAccess(id: invite.email, name: invite.email.components(separatedBy: "@").first?.capitalized ?? invite.email,
                                 email: invite.email, role: invite.role, isInvited: true, propertyIDs: [])
            }
            return joined + pending
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func seats() async throws -> SeatUsage {
        struct Row: Decodable { let used: Int; let limit: Int; let premium: Bool }
        do {
            let row: Row = try await client.rpc("current_seats").execute().value
            return SeatUsage(used: row.used, limit: row.limit, isPremium: row.premium)
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func invite(email: String, role: Domain.User.Role) async throws {
        struct Params: Encodable { let p_email: String; let p_role: String }
        do { try await client.rpc("invite_member", params: Params(p_email: email, p_role: role.rawValue)).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func setAccess(memberID: String, propertyIDs: [String]) async throws {
        struct Params: Encodable { let p_user_id: String; let p_property_ids: [String] }
        do { try await client.rpc("set_member_scope", params: Params(p_user_id: memberID, p_property_ids: propertyIDs)).execute() }
        catch { throw SupabaseErrorMapper.map(error) }
    }

    func activity(limit: Int) async throws -> [ActivityEntry] {
        struct Row: Decodable {
            let id: String
            let verb: Domain.Activity.Verb
            let summary: String
            let is_system_generated: Bool
            let created_at: Date
            let users: Name?
            struct Name: Decodable { let full_name: String }
        }
        do {
            let rows: [Row] = try await client.from("activities")
                .select("id, verb, summary, is_system_generated, created_at, users:actor_user_id(full_name)")
                .order("created_at", ascending: false).limit(limit).execute().value
            return rows.map {
                ActivityEntry(id: $0.id, actor: $0.is_system_generated ? "Purrperty" : $0.users?.full_name ?? "Purrperty",
                              verb: $0.verb, summary: $0.summary, at: $0.created_at)
            }
        } catch { throw SupabaseErrorMapper.map(error) }
    }

    func guestInspectionLink(reportID: String) async throws -> SharedLink {
        guard let id = UUID(uuidString: reportID) else { throw AppError.notFound("Report") }
        return try await publicLinks.issue(.inspection, for: id, lasting: 7 * 24 * 3600)
    }
}
