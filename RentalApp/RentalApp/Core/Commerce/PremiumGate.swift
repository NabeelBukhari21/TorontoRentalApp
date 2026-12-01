//
//  PremiumGate.swift
//  RentalApp (Purrperty)
//
//  Core/Commerce — The one way a screen asks for a Premium feature.
//
//      premium.require(.bankFeeds) { startBankFeed() }
//
//  Runs the action when the plan allows it; otherwise opens the paywall
//  (`.premiumPaywall()` at the root). While `paywallEnforced` is off,
//  as in DEBUG, everything is allowed: see `EntitlementStore.allows`.
//
//  This is the UI's copy of the rule. The server enforces it as well,
//  because a client check is only a courtesy.
//

import SwiftUI
import Observation

@MainActor
@Observable
final class PremiumGate {

    /// The feature someone just reached for. Drives the paywall sheet.
    var request: Entitlement?

    @ObservationIgnored private let entitlements: EntitlementStore

    init(entitlements: EntitlementStore) {
        self.entitlements = entitlements
    }

    func allows(_ entitlement: Entitlement) -> Bool {
        entitlements.allows(entitlement)
    }

    /// Runs `action` if allowed, otherwise asks for Premium.
    func require(_ entitlement: Entitlement, _ action: () -> Void) {
        if allows(entitlement) {
            action()
        } else {
            request = entitlement
        }
    }
}

// MARK: - Paywall host

private struct PremiumPaywallModifier: ViewModifier {
    @Environment(\.container) private var container

    func body(content: Content) -> some View {
        @Bindable var gate = container.premium
        content.sheet(item: $gate.request) { entitlement in
            PaywallFlowView(
                container: container,
                profile: container.onboardingProfile.profile,
                source: "premium_gate.\(entitlement.rawValue)"
            ) { _ in
                gate.request = nil
            }
        }
    }
}

extension Entitlement: Identifiable {
    var id: String { rawValue }
}

extension View {
    /// Hosts the paywall for `PremiumGate`. Attach once, at the signed-in
    /// root.
    func premiumPaywall() -> some View {
        modifier(PremiumPaywallModifier())
    }
}
