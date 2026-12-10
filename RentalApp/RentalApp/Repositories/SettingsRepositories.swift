//
//  SettingsRepositories.swift
//  RentalApp (Purrperty)
//
//  Repositories — The former `SettingsStore` God object, split into
//  four single-responsibility data sources. Each settings page depends
//  on exactly one of them.
//

import SwiftUI
import Observation

// MARK: - Profile & Organization

@MainActor
@Observable
final class InMemoryProfileRepository: ProfileRepositoryProtocol {

    /// One profile per workspace, seeded from that workspace's owner and
    /// staff, so a new account's Settings shows its own name and team.
    private struct Record {
        var fullName: String
        var email: String
        var phone: String
        var jobTitle: String
        var photo: Data?
        var orgName: String
        var orgSlug: String
        var orgCity: String
        var members: [TeamMember]

        @MainActor
        init(backend: FakeBackend) {
            let owner = backend.users.first { $0.role == .owner } ?? backend.users.first
            fullName = owner?.fullName ?? ""
            email = owner?.email ?? ""
            phone = owner?.phone ?? ""
            jobTitle = owner?.jobTitle ?? "Owner"
            orgName = backend.organization.name
            orgSlug = backend.organization.slug
            orgCity = "Toronto, ON"
            members = backend.users.map { user in
                let invited = user.status == .invited
                return TeamMember(
                    name: user.fullName,
                    email: user.email,
                    role: user.jobTitle ?? (user.role == .owner ? "Owner" : "Property Manager"),
                    isOwner: user.role == .owner,
                    status: invited ? "Invited" : "Active",
                    statusKind: invited ? .warning : .success
                )
            }
        }
    }

    private var records: [String: Record] = [:]

    private var record: Record {
        get { records[FakeBackend.workspace.key] ?? Record(backend: FakeBackend.shared) }
        set { records[FakeBackend.workspace.key] = newValue }
    }

    // Person
    var fullName: String {
        get { record.fullName }
        set { record.fullName = newValue }
    }
    var email: String {
        get { record.email }
        set { record.email = newValue }
    }
    var phone: String {
        get { record.phone }
        set { record.phone = newValue }
    }
    var jobTitle: String {
        get { record.jobTitle }
        set { record.jobTitle = newValue }
    }
    var photo: Data? {
        get { record.photo }
        set { record.photo = newValue }
    }

    // Workspace
    var orgName: String {
        get { record.orgName }
        set { record.orgName = newValue }
    }
    var orgSlug: String {
        get { record.orgSlug }
        set { record.orgSlug = newValue }
    }
    var orgCity: String {
        get { record.orgCity }
        set { record.orgCity = newValue }
    }

    // Team

    /// The seeded team, then who joined through the app, then invites
    /// still waiting (kept in `MockDirectory`, so they survive a relaunch
    /// and turn into members when the teammate signs up).
    var members: [TeamMember] {
        let organizationID = FakeBackend.workspace.organizationID
        var members = record.members
        for account in MockDirectory.shared.members(of: organizationID) where !members.contains(where: { $0.email == account.email }) {
            members.append(TeamMember(name: account.fullName, email: account.email,
                                      role: account.role == .owner ? "Owner" : "Property Manager",
                                      isOwner: account.role == .owner, status: "Active", statusKind: .success))
        }
        for invite in MockDirectory.shared.invites(to: organizationID) where !members.contains(where: { $0.email == invite.email }) {
            members.append(TeamMember(name: invite.email.components(separatedBy: "@").first?.capitalized ?? "Invitee",
                                      email: invite.email, role: "Property Manager", isOwner: false,
                                      status: "Invited", statusKind: .warning))
        }
        return members
    }

    /// Persists the profile. Local today; one call away from a PATCH.
    func save() async throws {
        try await Task.sleep(for: .milliseconds(700))
    }

    /// Invites a property manager. When they sign up with this email,
    /// they join this organization instead of making their own.
    func invite(email: String) {
        let trimmed = email.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("@") else { return }
        withAnimation(DS.Motion.bouncy) {
            MockDirectory.shared.invite(trimmed, to: FakeBackend.workspace.organizationID, named: orgName)
        }
    }
}

// MARK: - Preferences

@MainActor
@Observable
final class InMemoryPreferencesRepository: PreferencesRepositoryProtocol {

    // Notifications
    var notifyUrgentMaintenance = true
    var notifyPayments = true
    var notifyMessages = true
    var notifyLeaseEvents = true
    var notifyAIInsights = true
    var emailWeeklyDigest = true
    var emailMonthlyReport = false
    var quietHoursEnabled = true

    // Appearance
    //
    // System by default, like every first-party app: dark mode, Increase
    // Contrast and Reduce Transparency then come from the user's device
    // settings. Light and Dark stay one tap away in Settings → Appearance.
    // Persisted, unlike the rest of this mock: onboarding asks for it, and
    // an answer that resets on the next launch is a broken promise.
    var theme: AppTheme = InMemoryPreferencesRepository.storedTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: Self.themeKey) }
    }
    /// Purr's look; persisted for the same reason as `theme`.
    var purrStyle: PurrStyle = InMemoryPreferencesRepository.storedPurrStyle {
        didSet { UserDefaults.standard.set(purrStyle.rawValue, forKey: Self.purrStyleKey) }
    }
    var scrollHapticsEnabled = InMemoryPreferencesRepository.storedFlag(scrollHapticsKey) {
        didSet { UserDefaults.standard.set(scrollHapticsEnabled, forKey: Self.scrollHapticsKey) }
    }
    /// Persisted: turning sound off has to stay off.
    var soundEffectsEnabled = InMemoryPreferencesRepository.storedFlag(soundEffectsKey) {
        didSet { UserDefaults.standard.set(soundEffectsEnabled, forKey: Self.soundEffectsKey) }
    }
    var hapticsEnabled = InMemoryPreferencesRepository.storedFlag(hapticsKey) {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: Self.hapticsKey) }
    }
    var showsWeather = InMemoryPreferencesRepository.storedFlag(weatherKey) {
        didSet { UserDefaults.standard.set(showsWeather, forKey: Self.weatherKey) }
    }
    /// Persisted: an accessibility choice has to stick.
    var reduceGlassEffects = UserDefaults.standard.bool(forKey: reduceGlassKey) {
        didSet { UserDefaults.standard.set(reduceGlassEffects, forKey: Self.reduceGlassKey) }
    }
    /// Persisted: a privacy choice has to stick.
    var showPortfolioValueOnHome = InMemoryPreferencesRepository.storedFlag(amountsKey) {
        didSet { UserDefaults.standard.set(showPortfolioValueOnHome, forKey: Self.amountsKey) }
    }

    // Copilot behaviour
    var aiAutoTriage = true
    var aiDraftReplies = true
    var aiVendorMatching = true
    var aiWeeklyBriefing = true
    var aiPricingAlerts = false
    /// 0 (only urgent) ... 1 (highly proactive)
    var aiProactiveness: Double = 0.7

    // MARK: Persistence

    private static let themeKey = "appearance.theme.v1"
    private static let purrStyleKey = "appearance.purrStyle.v1"

    private static let soundEffectsKey = "feedback.sounds.v1"
    private static let weatherKey = "home.weather.v1"
    private static let scrollHapticsKey = "feedback.scrollHaptics.v1"
    private static let hapticsKey = "feedback.haptics.v1"
    private static let reduceGlassKey = "appearance.reduceGlass.v1"
    private static let amountsKey = "home.showAmounts.v1"

    /// On until someone turns it off.
    private static func storedFlag(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    private static var storedPurrStyle: PurrStyle {
        UserDefaults.standard.string(forKey: purrStyleKey).flatMap(PurrStyle.init(rawValue:)) ?? .classic
    }

    /// System when nothing has been chosen yet — see the note on `theme`.
    private static var storedTheme: AppTheme {
        UserDefaults.standard.string(forKey: themeKey).flatMap(AppTheme.init(rawValue:)) ?? .system
    }
}

// MARK: - Billing

@MainActor
@Observable
final class InMemoryBillingRepository: BillingRepositoryProtocol {

    let planName = "Purrperty Premium"
    /// The same price the paywall sells (the monthly Premium product).
    let planPrice = "CA$49.99/mo"
    /// Read from the workspace, so the meter matches the portfolio.
    var unitQuota: Int { FakeBackend.shared.organization.unitQuota }
    var unitsUsed: Int { FakeBackend.shared.units.count }

    let invoices: [InvoiceItem] = [
        InvoiceItem(period: "November 2026", amount: "CA$49.99", status: "Paid"),
        InvoiceItem(period: "October 2026", amount: "CA$49.99", status: "Paid"),
        InvoiceItem(period: "September 2026", amount: "CA$49.99", status: "Paid")
    ]
}

// MARK: - Integrations

@MainActor
@Observable
final class InMemoryIntegrationsRepository: IntegrationsRepositoryProtocol {

    // Nothing is connected: these are planned, not built.
    private(set) var integrations: [IntegrationItem] = [
        IntegrationItem(id: "quickbooks", name: "QuickBooks", icon: "book.closed.fill",
                        detail: "Sync rent payments & expenses", isConnected: false),
        IntegrationItem(id: "interac", name: "Interac e-Transfer", icon: DS.Icons.payment,
                        detail: "Match e-Transfers to tenants", isConnected: false),
        IntegrationItem(id: "gcal", name: "Google Calendar", icon: "calendar",
                        detail: "Vendor visits & inspections", isConnected: false),
        IntegrationItem(id: "docusign", name: "DocuSign", icon: "signature",
                        detail: "Digital lease signatures", isConnected: false),
        IntegrationItem(id: "slack", name: "Slack", icon: "bubble.left.and.bubble.right.fill",
                        detail: "Team alerts channel", isConnected: false)
    ]
}
