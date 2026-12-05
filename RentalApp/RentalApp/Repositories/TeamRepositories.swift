//
//  TeamRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — The team on the demo backend. Members come from the demo
//  directory (an invited email that signs up joins this workspace); access
//  limits are kept on the phone; the activity log is the seeded history
//  plus what's done here. Seats follow the plan (2 Free, 10 Premium).
//

import Foundation
import Observation

@MainActor
@Observable
final class InMemoryTeamRepository: TeamRepositoryProtocol {

    @ObservationIgnored @WorkspaceLocal(saved: "team.access") private var access: [String: [String]] = [:]
    @ObservationIgnored @WorkspaceLocal(saved: "team.roles") private var invitedRoles: [String: String] = [:]
    @ObservationIgnored @WorkspaceLocal(saved: "team.activity") private var logged: [Logged] = []
    private let profile: ProfileRepositoryProtocol
    private let publicLinks: PublicLinkServiceProtocol
    private let isPremium: () -> Bool

    private struct Logged: Codable, Hashable {
        var id: String
        var verb: String
        var summary: String
        var at: Date
    }

    init(profile: ProfileRepositoryProtocol, publicLinks: PublicLinkServiceProtocol, isPremium: @escaping () -> Bool) {
        self.profile = profile
        self.publicLinks = publicLinks
        self.isPremium = isPremium
    }

    func members() async throws -> [TeamMemberAccess] {
        try await SimulatedLatency.wait(.list)
        let users = FakeBackend.shared.users
        return profile.members.map { member in
            let user = users.first { $0.email.lowercased() == member.email.lowercased() }
            let invited = member.status == "Invited"
            let role: Domain.User.Role = member.isOwner ? .owner
                : user?.role ?? invitedRoles[member.email.lowercased()].flatMap(Domain.User.Role.init(rawValue:)) ?? .propertyManager
            return TeamMemberAccess(id: user?.id.description ?? member.email.lowercased(), name: member.name, email: member.email,
                                    role: role, isInvited: invited, propertyIDs: access[member.email.lowercased()] ?? [])
        }
    }

    func seats() async throws -> SeatUsage {
        let premium = isPremium()
        return SeatUsage(used: profile.members.count, limit: premium ? SeatUsage.premiumLimit : SeatUsage.freeLimit, isPremium: premium)
    }

    func invite(email: String, role: Domain.User.Role) async throws {
        try await SimulatedLatency.wait(.write)
        let email = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard email.contains("@"), email.contains(".") else { throw AppError.validation("Check the email address.") }
        guard role != .owner else { throw AppError.validation("Ownership is transferred, not invited.") }
        let already = profile.members.contains { $0.email.lowercased() == email }
        if !already, try await seats().isFull {
            throw AppError.validation("Your plan's seats are full. Premium has \(SeatUsage.premiumLimit).")
        }
        profile.invite(email: email)
        invitedRoles[email] = role.rawValue
        log(.invited, "Invited \(email) as \(role.title.lowercased())")
    }

    func setAccess(memberID: String, propertyIDs: [String]) async throws {
        try await SimulatedLatency.wait(.write)
        guard let member = try await members().first(where: { $0.id == memberID }) else { throw AppError.notFound("Teammate") }
        guard member.canBeLimited else { throw AppError.validation("Owners and admins always see every property.") }
        access[member.email.lowercased()] = propertyIDs
        log(.updated, propertyIDs.isEmpty ? "Gave \(member.name) access to every property"
                                         : "Limited \(member.name) to \(propertyIDs.count) \(propertyIDs.count == 1 ? "property" : "properties")")
    }

    func activity(limit: Int) async throws -> [ActivityEntry] {
        try await SimulatedLatency.wait(.list)
        let backend = FakeBackend.shared
        let seeded = backend.activities.map { activity in
            ActivityEntry(id: activity.id.description,
                          actor: activity.isSystemGenerated ? "Purrperty"
                              : activity.actorUserID.flatMap { id in backend.users.first { $0.id == id }?.fullName } ?? "Purrperty",
                          verb: activity.verb, summary: activity.summary, at: activity.createdAt)
        }
        let mine = logged.map { ActivityEntry(id: $0.id, actor: profile.fullName.isEmpty ? "You" : profile.fullName,
                                              verb: Domain.Activity.Verb(rawValue: $0.verb) ?? .unknown, summary: $0.summary, at: $0.at) }
        // The seed schedules some events ahead; the log only shows what has happened.
        return (seeded + mine).filter { $0.at <= .now }.sorted { $0.at > $1.at }.prefix(limit).map { $0 }
    }

    func guestInspectionLink(reportID: String) async throws -> SharedLink {
        guard isPremium() else { throw AppError.validation("Guest inspectors are part of Premium.") }
        guard let id = UUID(uuidString: reportID) else { throw AppError.notFound("Report") }
        let link = try await publicLinks.issue(.inspection, for: id, lasting: 7 * 24 * 3600)
        log(.created, "Shared a report with a guest inspector")
        return link
    }

    private func log(_ verb: Domain.Activity.Verb, _ summary: String) {
        logged.append(Logged(id: UUID().uuidString, verb: verb.rawValue, summary: summary, at: .now))
    }
}
