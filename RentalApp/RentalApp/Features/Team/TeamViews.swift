//
//  TeamViews.swift
//  RentalApp (Purrperty)
//
//  Team — Settings ▸ Team: seats by plan, inviting with a role, what each
//  teammate can reach (every property or some), and the activity log.
//

import SwiftUI
import Observation

@MainActor
@Observable
final class TeamViewModel {
    private(set) var members: [TeamMemberAccess] = []
    private(set) var seats: SeatUsage?
    private(set) var properties: [(id: String, name: String)] = []
    private(set) var isWorking = false
    var inviteEmail = ""
    var inviteRole: Domain.User.Role = .propertyManager
    var errorMessage: String?
    var notice: String?
    private let team: TeamRepositoryProtocol
    private let propertyRepository: PropertyRepositoryProtocol
    let premium: PremiumGate

    init(container: AppContainer) {
        team = container.team
        propertyRepository = container.properties
        premium = container.premium
    }

    func load() async {
        do {
            async let m = team.members()
            async let s = team.seats()
            (members, seats) = try await (m, s)
        } catch { errorMessage = message(error) }
        properties = ((try? await propertyRepository.properties(
            matching: PropertyQuery(filter: .all, sort: SortOrder(.name)), forceRefresh: false).items) ?? []).map { ($0.id, $0.name) }
    }

    func invite() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await team.invite(email: inviteEmail, role: inviteRole)
            notice = "Invited \(inviteEmail.lowercased()). They join when they sign up with that email."
            inviteEmail = ""
            await load()
        } catch { errorMessage = message(error) }
    }

    func setAccess(_ member: TeamMemberAccess, to ids: [String]) async -> Bool {
        do { try await team.setAccess(memberID: member.id, propertyIDs: ids); await load(); return true }
        catch { errorMessage = message(error); return false }
    }

    func accessText(_ member: TeamMemberAccess) -> String {
        if !member.canBeLimited || member.propertyIDs.isEmpty { return "Every property" }
        return member.propertyIDs.count == 1
            ? properties.first { $0.id == member.propertyIDs[0] }?.name ?? "1 property"
            : "\(member.propertyIDs.count) properties"
    }

    private func message(_ error: Error) -> String {
        (error as? AppError)?.errorDescription ?? "That didn't work. Try again."
    }
}

struct SettingsTeamPage: View {
    @State private var viewModel: TeamViewModel
    @State private var editing: TeamMemberAccess?

    init() { self.init(container: .shared) }

    init(container: AppContainer) {
        _viewModel = State(initialValue: TeamViewModel(container: container))
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        VStack(spacing: DS.Spacing.lg) {
            if let seats = viewModel.seats {
                DSCard(style: .raised) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        HStack {
                            Text("Seats").dsOverline()
                            Spacer()
                            Text("\(seats.used) of \(seats.limit)").font(DS.Typography.brand(.headline, weight: .bold))
                        }
                        ProgressView(value: Double(min(seats.used, seats.limit)), total: Double(max(seats.limit, 1)))
                            .tint(seats.isFull ? DS.Colors.brand : DS.Colors.success)
                        Text(seats.isPremium ? "Premium includes \(SeatUsage.premiumLimit) seats." :
                                "Free includes \(SeatUsage.freeLimit) seats. Premium has \(SeatUsage.premiumLimit).")
                            .font(.caption).foregroundStyle(DS.Colors.textSecondary)
                    }
                }
            }

            DSCard(style: .raised) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    Text("Invite a teammate").dsOverline()
                    DSTextField(label: "Email", placeholder: "teammate@company.com", text: $viewModel.inviteEmail,
                                icon: "envelope.fill", keyboardType: .emailAddress)
                    Picker("Role", selection: $viewModel.inviteRole) {
                        ForEach(Domain.User.Role.invitable, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    Text(viewModel.inviteRole.blurb).font(.caption).foregroundStyle(DS.Colors.textSecondary)
                    DSButton(title: viewModel.seats?.isFull == true ? "Seats are full" : "Send invite", icon: DS.Icons.send,
                             variant: .primary, isFullWidth: true) {
                        if viewModel.seats?.isFull == true && viewModel.seats?.isPremium == false {
                            viewModel.premium.require(.teamMembers) {}
                        } else {
                            Task { await viewModel.invite() }
                        }
                    }
                    .disabled(viewModel.isWorking || viewModel.inviteEmail.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            SettingsSectionCard(title: "Members · \(viewModel.members.count)") {
                ForEach(Array(viewModel.members.enumerated()), id: \.element.id) { index, member in
                    Button {
                        if member.canBeLimited { editing = member }
                    } label: {
                        HStack(spacing: DS.Spacing.md) {
                            DSAvatar(name: member.name, size: .medium)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: DS.Spacing.xs) {
                                    Text(member.name).font(DS.Typography.subheadline).foregroundStyle(DS.Colors.textPrimary)
                                    if member.role == .owner {
                                        Image(systemName: "crown.fill").font(DS.Typography.brandFixed(10, weight: .bold)).foregroundStyle(DS.Colors.brand)
                                    }
                                }
                                Text("\(member.role.title) · \(viewModel.accessText(member))")
                                    .font(DS.Typography.brandFixed(11, weight: .medium))
                                    .foregroundStyle(DS.Colors.textTertiary).lineLimit(1)
                            }
                            Spacer()
                            if member.canBeLimited {
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(DS.Colors.textTertiary)
                            } else if member.isInvited {
                                DSBadge(text: "Invited", kind: .warning)
                            }
                        }
                        .padding(DS.Spacing.md + 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(member.canBeLimited ? "Choose which properties they can reach" : "")
                    if index < viewModel.members.count - 1 { SettingsRowDivider() }
                }
            }

            SettingsSectionCard(title: "Roles") {
                ForEach(Array(([.owner] + Domain.User.Role.invitable).enumerated()), id: \.element) { index, role in
                    SettingsValueRow(icon: role == .owner ? "crown.fill" : "person.fill", title: role.title, value: role.blurb)
                    if index < Domain.User.Role.invitable.count { SettingsRowDivider() }
                }
            }

            NavigationLink {
                ActivityLogView(container: .shared)
                    .inkBackButton()
            } label: {
                HStack {
                    Label("Activity log", systemImage: "list.bullet.rectangle")
                        .font(DS.Typography.brand(.headline, weight: .bold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .padding(DS.Spacing.lg)
                .foregroundStyle(DS.Colors.textPrimary)
                .inkPanel(radius: 18, lift: .soft)
            }
            .buttonStyle(.plain)
        }
        .task { await viewModel.load() }
        .sheet(item: $editing) { member in
            NavigationStack { MemberAccessView(member: member, viewModel: viewModel) }.tint(DS.Colors.brand)
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil && editing == nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
        .alert("Invite sent", isPresented: Binding(
            get: { viewModel.notice != nil }, set: { if !$0 { viewModel.notice = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.notice ?? "") }
    }
}

/// Which properties a teammate can reach.
private struct MemberAccessView: View {
    let member: TeamMemberAccess
    @Bindable var viewModel: TeamViewModel
    @State private var everything: Bool
    @State private var chosen: Set<String>
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    init(member: TeamMemberAccess, viewModel: TeamViewModel) {
        self.member = member
        self.viewModel = viewModel
        _everything = State(initialValue: member.propertyIDs.isEmpty)
        _chosen = State(initialValue: Set(member.propertyIDs))
    }

    var body: some View {
        Form {
            Section {
                Toggle("Every property", isOn: $everything)
            } header: {
                Text("\(member.name) · \(member.role.title)")
            } footer: {
                Text("Limited to some properties, they only see those homes, their tenants, rent, repairs and reports. New properties need adding here.")
            }
            .inkFormRows()
            if !everything {
                Section("Properties") {
                    ForEach(viewModel.properties, id: \.id) { property in
                        Toggle(property.name, isOn: Binding(
                            get: { chosen.contains(property.id) },
                            set: { if $0 { chosen.insert(property.id) } else { chosen.remove(property.id) } }))
                    }
                }
                .inkFormRows()
            }
        }
        .inkList()
        .navigationTitle("Access")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Task {
                        saving = true
                        if await viewModel.setAccess(member, to: everything ? [] : viewModel.properties.map(\.id).filter(chosen.contains)) { dismiss() }
                        saving = false
                    }
                }
                .disabled(saving || (!everything && chosen.isEmpty))
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }
}

// MARK: - Activity log

@MainActor
@Observable
final class ActivityLogViewModel {
    private(set) var entries: [ActivityEntry] = []
    private(set) var isLoaded = false
    var search = ""
    private let team: TeamRepositoryProtocol

    init(container: AppContainer) { team = container.team }

    var visible: [ActivityEntry] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return query.isEmpty ? entries : entries.filter { $0.summary.lowercased().contains(query) || $0.actor.lowercased().contains(query) }
    }

    func load() async {
        entries = (try? await team.activity(limit: 300)) ?? []
        isLoaded = true
    }
}

struct ActivityLogView: View {
    @State private var viewModel: ActivityLogViewModel

    init(container: AppContainer) {
        _viewModel = State(initialValue: ActivityLogViewModel(container: container))
    }

    var body: some View {
        List {
            if viewModel.isLoaded && viewModel.visible.isEmpty {
                DSEmptyState(icon: "list.bullet.rectangle", title: "Nothing yet",
                             message: "Changes your team makes show up here.", mood: .allCaughtUp)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            ForEach(viewModel.visible) { entry in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: entry.symbol).font(.title3).foregroundStyle(DS.Colors.brandInk).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.summary).font(.subheadline)
                        Text("\(entry.actor) · \(entry.at.formatted(.relative(presentation: .named)))")
                            .font(.caption).foregroundStyle(DS.Colors.textSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .inkRow()
            }
        }
        .inkList()
        .listStyle(.plain)
        .navigationTitle("Activity")
        .searchable(text: $viewModel.search, prompt: "Person or change")
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }
}
