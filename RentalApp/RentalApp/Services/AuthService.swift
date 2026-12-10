//
//  AuthService.swift
//  RentalApp (Purrperty)
//
//  Services — Authentication.
//
//  ─────────────────────────────────────────────────────────────────
//  MOCK, BUT NOT FAKE
//  ─────────────────────────────────────────────────────────────────
//  `MockAuthService` behaves like a real identity provider: it has a
//  directory of accounts, rejects wrong passwords, issues expiring
//  tokens, refreshes them, escalates to MFA for enrolled accounts,
//  and persists sessions across launches. Every one of those is a
//  branch the UI must handle, so simulating them now means the UI is
//  already correct when Supabase replaces this file.
//
//  What is *not* simulated: cryptography. Passwords are compared in
//  plaintext against a seeded directory and tokens are UUIDs. That is
//  intentional and safe — there is no real credential in this app.
//  See the `SupabaseAuthService` notes at the bottom.
//

import Foundation
import LocalAuthentication

// MARK: - Mock Directory

/// A demo account in the mock identity provider.
struct MockAccount: Sendable {
    let userID: String
    let email: String
    var password: String
    let fullName: String
    let role: AppRole
    var organizationID: String?
    var organizationName: String?
    var mfaEnrolled: Bool = false
}

/// The seeded accounts — one per role, so every path through the app
/// can be reached without a backend.
enum MockAccountDirectory {

    /// The seeded portfolio's organization. Staff in it see the demo data.
    static let demoOrganizationID = "org_0001"

    static let accounts: [MockAccount] = [
        MockAccount(
            userID: "usr_owner_0001",
            email: "owner@rentos.ca",
            password: "rentos",
            fullName: "Syed Bukhari",
            role: .owner,
            organizationID: demoOrganizationID,
            organizationName: "Bukhari Properties"
        ),
        MockAccount(
            userID: "usr_manager_0002",
            email: "manager@rentos.ca",
            password: "rentos",
            fullName: "Sarah Mitchell",
            role: .propertyManager,
            organizationID: demoOrganizationID,
            organizationName: "Bukhari Properties",
            mfaEnrolled: true
        ),
        MockAccount(
            userID: "usr_tenant_0003",
            email: "tenant@rentos.ca",
            password: "rentos",
            fullName: "Priya Raghunathan",
            role: .tenant
        ),
        MockAccount(
            userID: "usr_vendor_0004",
            email: "vendor@rentos.ca",
            password: "rentos",
            fullName: "Marco Bianchi",
            role: .vendor
        )
    ]

    static func account(email: String) -> MockAccount? {
        let normalized = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return accounts.first { $0.email.lowercased() == normalized }
    }

    /// Shown on the login screen so the app is usable without signing
    /// up. Deleted the day a real provider lands.
    static let demoPassword = "rentos"

    /// The verification code the mock provider accepts. Lives here
    /// rather than on the service so views can show it without
    /// touching an actor-isolated type.
    static let demoMFACode = "123456"
}

extension MockAccount {
    init(_ saved: MockDirectory.Account) {
        self.init(userID: saved.userID, email: saved.email, password: "", fullName: saved.fullName,
                  role: saved.role, organizationID: saved.organizationID, organizationName: saved.organizationName)
    }
}

// MARK: - Demo Identity

/// The seeded accounts sign into the seeded workspace, so their names come
/// from it: the demo owner is the workspace's owner, the demo tenant is the
/// tenant the portal shows, and the company is the organization's name.
/// Without this the app had two people and two company names at once.
@MainActor
enum DemoIdentity {

    static func aligned(_ session: AuthSession) -> AuthSession {
        guard let seeded = MockAccountDirectory.account(email: session.email),
              seeded.userID == session.userID else { return session }
        let world = FakeBackend.demo
        var aligned = session
        switch seeded.role {
        case .owner:
            if let user = world.users.first(where: { $0.role == .owner }) { aligned.fullName = user.fullName }
        case .propertyManager:
            if let user = world.users.first(where: { $0.role == .propertyManager }) { aligned.fullName = user.fullName }
        case .tenant:
            if let tenant = InMemoryTenantPortalRepository.demoTenant(in: world) { aligned.fullName = tenant.fullName }
        case .vendor:
            if let name = InMemoryVendorPortalRepository.demoVendor(in: world)?.contactName, !name.isEmpty {
                aligned.fullName = name
            }
        }
        if aligned.organizationID == MockAccountDirectory.demoOrganizationID {
            aligned.organizationName = world.organization.name
        }
        return aligned
    }
}

// MARK: - Service

@MainActor
final class MockAuthService: AuthServiceProtocol {

    private(set) var currentSession: AuthSession?

    private let store: SessionStoring
    private let latency: Duration
    private let sessionLifetime: TimeInterval

    /// Accounts made in the app, and invites to join organizations.
    /// Kept on the phone until a real provider owns the directory.
    private let directory: MockDirectory

    /// Live MFA challenges keyed by ID, holding the account each one
    /// resolves into once its code is verified.
    private var pendingChallenges: [String: MockAccount] = [:]

    /// Set by `sendPasswordReset` so `resetPassword` knows whose
    /// password is changing — the stand-in for a recovery token.
    private var recoveryEmail: String?

    init(
        store: SessionStoring,
        directory: MockDirectory? = nil,
        latency: Duration = .milliseconds(1200),
        sessionLifetime: TimeInterval = 60 * 60 * 24 * 7
    ) {
        self.store = store
        self.directory = directory ?? .shared
        self.latency = latency
        self.sessionLifetime = sessionLifetime
    }

    // MARK: Session Lifecycle

    func restoreSession() async -> AuthSession? {
        // Deliberately brief: this runs behind the splash animation and
        // a launch check should feel instant, not like loading.
        try? await Task.sleep(for: .milliseconds(450))

        guard let saved = store.load() else { return nil }

        let stored = DemoIdentity.aligned(saved)
        if stored.isValid() {
            currentSession = stored
            store.save(stored)
            return stored
        }

        // Expired access token — a real client silently refreshes using
        // the refresh token. Same here.
        let refreshed = reissue(stored)
        currentSession = refreshed
        store.save(refreshed)
        return refreshed
    }

    func refreshIfNeeded() async throws -> AuthSession? {
        guard let session = currentSession else { return nil }
        guard !session.isValid() else { return session }

        try await Task.sleep(for: .milliseconds(400))
        let refreshed = reissue(session)
        currentSession = refreshed
        store.save(refreshed)
        return refreshed
    }

    func signOut() async {
        try? await Task.sleep(for: .milliseconds(300))
        currentSession = nil
        pendingChallenges.removeAll()
        recoveryEmail = nil
        store.clear()
    }

    // MARK: Account Deletion

    /// The demo mirrors the server's rule: the last owner takes the
    /// workspace with them.
    func accountDeletionPreview() async throws -> AccountDeletionPreview {
        try await Task.sleep(for: .milliseconds(300))
        guard let session = currentSession else { throw AppError.unauthorized }
        let isStaff = session.role.isStaff
        let others = session.organizationID.map { org in
            directory.members(of: org).filter { $0.email != MockDirectory.normalized(session.email) }
        } ?? []
        let isDemo = session.organizationID == MockAccountDirectory.demoOrganizationID
        let otherOwners = isDemo ? (session.role == .owner ? 0 : 1) : others.filter { $0.role == .owner }.count
        return AccountDeletionPreview(
            isStaff: isStaff,
            organizationName: isStaff ? session.organizationName : nil,
            deletesOrganization: isStaff && session.role == .owner && otherOwners == 0,
            teammates: isStaff ? others.count : 0
        )
    }

    func deleteAccount() async throws {
        let preview = try await accountDeletionPreview()
        guard let session = currentSession else { throw AppError.unauthorized }
        try await Task.sleep(for: latency)
        directory.remove(email: session.email)
        if preview.deletesOrganization, let org = session.organizationID {
            directory.removeOrganization(org)
            // The seeded demo can't be deleted, only reset to its start.
            WorkspaceArchive.shared.erase(org == MockAccountDirectory.demoOrganizationID
                ? FakeBackend.Workspace.demo.key
                : "org:\(org)")
        }
        await signOut()
    }

    // MARK: Credentials

    func signIn(email: String, password: String) async throws -> SignInOutcome {
        try await Task.sleep(for: latency)

        if let saved = directory.account(email: email) {
            guard directory.checks(password, for: saved) else { throw AppError.invalidCredentials }
            return issueOutcome(for: MockAccount(saved))
        }
        guard let account = MockAccountDirectory.account(email: email), account.password == password else {
            throw AppError.invalidCredentials
        }
        return issueOutcome(for: account)
    }

    func signUp(name: String, email: String, password: String, role: AppRole) async throws -> SignInOutcome {
        try await Task.sleep(for: latency)

        guard account(for: email) == nil else {
            throw AppError.validation("An account already exists for that email.")
        }

        let email = MockDirectory.normalized(email)
        // Invited staff join the organization that invited them, as a
        // property manager. Everyone else starts with no organization,
        // which is what routes staff into the org-setup flow.
        let invite = role.isStaff ? directory.invite(for: email) : nil
        let saved = MockDirectory.Account(
            userID: "usr_\(UUID().uuidString.prefix(8).lowercased())",
            email: email,
            passwordHash: MockDirectory.hash(password, email: email),
            fullName: name,
            role: invite == nil ? role : .propertyManager,
            organizationID: invite?.organizationID,
            organizationName: invite?.organizationName
        )
        directory.add(saved)
        if let invite { directory.accept(invite) }
        return issueOutcome(for: MockAccount(saved))
    }

    func signIn(with provider: SocialProvider) async throws -> SignInOutcome {
        try await Task.sleep(for: .milliseconds(900))

        let domain = provider == .apple ? "privaterelay.appleid.com" : "gmail.com"
        let email = "amara.okonkwo@\(domain)"
        if let saved = directory.account(email: email) { return issueOutcome(for: MockAccount(saved)) }
        let saved = MockDirectory.Account(
            userID: "usr_\(provider.rawValue)_\(UUID().uuidString.prefix(6).lowercased())",
            email: email,
            passwordHash: "",
            fullName: "Amara Okonkwo",
            role: .owner
        )
        directory.add(saved)
        return issueOutcome(for: MockAccount(saved))
    }

    // MARK: Recovery

    func sendPasswordReset(to email: String) async throws {
        try await Task.sleep(for: latency)
        // Never reveal whether an address is registered — a real
        // provider returns success either way to block enumeration.
        recoveryEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func resetPassword(newPassword: String) async throws {
        try await Task.sleep(for: latency)

        guard let email = recoveryEmail else {
            throw AppError.validation("This password reset link is no longer valid.")
        }

        directory.setPassword(newPassword, email: email)
        recoveryEmail = nil
    }

    // MARK: Multi-Factor

    func verifyMFA(code: String, for challenge: MFAChallenge) async throws -> AuthSession {
        try await Task.sleep(for: .milliseconds(900))

        guard let account = pendingChallenges[challenge.challengeID] else {
            throw AppError.validation("This verification code expired. Sign in again.")
        }
        guard code == MockAccountDirectory.demoMFACode else {
            throw AppError.validation("That code isn't right. Check and try again.")
        }

        pendingChallenges.removeValue(forKey: challenge.challengeID)
        return activate(makeSession(for: account))
    }

    func resendMFACode(for challenge: MFAChallenge) async throws -> MFAChallenge {
        try await Task.sleep(for: .milliseconds(700))

        guard let account = pendingChallenges[challenge.challengeID] else {
            throw AppError.validation("This verification code expired. Sign in again.")
        }

        pendingChallenges.removeValue(forKey: challenge.challengeID)
        let fresh = makeChallenge(for: account)
        pendingChallenges[fresh.challengeID] = account
        return fresh
    }

    // MARK: Organization

    func attachOrganization(id: String, name: String) async throws -> AuthSession {
        guard var session = currentSession else { throw AppError.unauthorized }

        try await Task.sleep(for: .milliseconds(500))
        session.organizationID = id
        session.organizationName = name
        // Kept with the account, so signing in again goes straight to it.
        directory.attach(email: session.email, organizationID: id, organizationName: name)
        return activate(session)
    }

    // MARK: Biometrics

    /// What this device supports. Evaluated per call so a user who
    /// enrolls Face ID mid-session is picked up without a relaunch.
    var biometricKind: BiometricKind {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .none
        }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .none
        }
    }

    func setBiometricEnabled(_ enabled: Bool) async throws {
        guard var session = currentSession else { throw AppError.unauthorized }
        if enabled, !biometricKind.isAvailable {
            throw AppError.validation("This device doesn't have biometrics set up.")
        }
        session.biometricEnabled = enabled
        activate(session)
    }

    /// Unlocks an already-stored session behind a biometric prompt.
    ///
    /// Biometrics never *authenticate* — they gate access to a session
    /// that already exists on the device. Modelling that distinction
    /// now is what makes turning Face ID on later a one-line change.
    func unlockWithBiometrics() async throws -> AuthSession {
        guard let stored = store.load(), stored.biometricEnabled else {
            throw AppError.unauthorized
        }
        try await Task.sleep(for: .milliseconds(600))

        // FUTURE: replace the sleep above with
        //   try await LAContext().evaluatePolicy(
        //       .deviceOwnerAuthenticationWithBiometrics,
        //       localizedReason: "Unlock Purrperty"
        //   )
        // Held back while mock auth is in place so the simulator, which
        // has no enrolled biometry, can't lock the user out.

        return activate(stored.isValid() ? stored : reissue(stored))
    }

    // MARK: Internals

    private func account(for email: String) -> MockAccount? {
        directory.account(email: email).map(MockAccount.init) ?? MockAccountDirectory.account(email: email)
    }

    /// Either a session, or an MFA challenge when the account is enrolled.
    private func issueOutcome(for account: MockAccount) -> SignInOutcome {
        if account.mfaEnrolled {
            let challenge = makeChallenge(for: account)
            pendingChallenges[challenge.challengeID] = account
            return .mfaRequired(challenge)
        }
        return .session(activate(makeSession(for: account)))
    }

    private func makeChallenge(for account: MockAccount) -> MFAChallenge {
        MFAChallenge(
            challengeID: UUID().uuidString,
            method: .totp,
            hint: nil,
            expiresAt: .now.addingTimeInterval(300)
        )
    }

    private func makeSession(for account: MockAccount) -> AuthSession {
        DemoIdentity.aligned(AuthSession(
            userID: account.userID,
            email: account.email,
            fullName: account.fullName,
            role: account.role,
            organizationID: account.organizationID,
            organizationName: account.organizationName,
            accessToken: "mock_at_\(UUID().uuidString)",
            refreshToken: "mock_rt_\(UUID().uuidString)",
            expiresAt: .now.addingTimeInterval(sessionLifetime),
            mfaEnrolled: account.mfaEnrolled,
            biometricEnabled: store.load()?.biometricEnabled ?? false
        ))
    }

    private func reissue(_ session: AuthSession) -> AuthSession {
        var refreshed = session
        refreshed.accessToken = "mock_at_\(UUID().uuidString)"
        refreshed.expiresAt = .now.addingTimeInterval(sessionLifetime)
        return refreshed
    }

    /// The single write path: anything that changes the session goes
    /// through here, so memory and disk can never disagree.
    @discardableResult
    private func activate(_ session: AuthSession) -> AuthSession {
        currentSession = session
        store.save(session)
        return session
    }
}

// MARK: - Organization

@MainActor
final class MockOrganizationService: OrganizationServiceProtocol {

    private let directory: MockDirectory

    init(directory: MockDirectory? = nil) {
        self.directory = directory ?? .shared
    }

    /// Creates the organization and sends its invites; returns its id.
    func createOrganization(_ draft: OrganizationDraft) async throws -> String {
        try await Task.sleep(for: .milliseconds(900))
        let id = "org_\(UUID().uuidString.prefix(8).lowercased())"
        for email in draft.inviteEmails {
            directory.invite(email, to: id, named: draft.name)
        }
        return id
    }
}

// ─────────────────────────────────────────────────────────────────
// FUTURE: SupabaseAuthService
// ─────────────────────────────────────────────────────────────────
// A Supabase implementation conforms to `AuthServiceProtocol` with no
// changes above this layer:
//
//   signIn(email:password:) → auth.signIn(email:password:), returning
//                             .mfaRequired when the response carries an
//                             AAL2 factor challenge
//   restoreSession()        → auth.session (SDK reads the Keychain)
//   refreshIfNeeded()       → auth.refreshSession()
//   verifyMFA(code:for:)    → auth.mfa.verify(factorId:challengeId:code:)
//   attachOrganization      → PATCH /rest/v1/profiles + JWT claim refresh
//   signOut()               → auth.signOut()
//
// `SessionStore` becomes `KeychainSessionStore` at the same time. Both
// swaps happen in `AppContainer.live()` and nowhere else.
