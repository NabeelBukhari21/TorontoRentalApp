//
//  PartnerProvider.swift
//  RentalApp (Purrperty)
//
//  Core/Partners — The default outside company for each capability.
//
//  Swappable by design: the app only ever talks to Purrperty's own Edge
//  Functions, which talk to the provider. Changing provider is a server
//  change (a new function and secret) plus one line here for its name.
//  Nothing here holds a key.
//

import Foundation

/// An outside company Purrperty can work with.
struct PartnerProvider: Hashable, Sendable, Identifiable {
    /// Matches `partner_connections.provider` and the Edge Function's
    /// provider switch.
    let id: String
    let name: String
    /// One line on what it does for a landlord.
    let purpose: String
    /// What a landlord needs before it works, said plainly.
    let requirement: String
    /// Premium feature behind it, if any.
    let entitlement: Entitlement?
}

enum PartnerCatalog {

    /// The default provider for each capability (docs/FEATURES_PLAN.md).
    static func defaultProvider(for kind: Domain.PartnerConnection.Kind) -> PartnerProvider {
        switch kind {
        case .payments:
            PartnerProvider(id: "stripe", name: "Stripe",
                            purpose: "Tenants pay rent by card or pre-authorized debit",
                            requirement: "A Stripe account in your name",
                            entitlement: nil)
        case .screening:
            PartnerProvider(id: "certn", name: "Certn",
                            purpose: "Credit and background checks, paid by the applicant",
                            requirement: "The applicant's consent",
                            entitlement: nil)
        case .documentVerification:
            PartnerProvider(id: "document_check", name: "Document check",
                            purpose: "Spots edited pay stubs and bank statements",
                            requirement: "Provider chosen at sign-up",
                            entitlement: .fraudChecks)
        case .listingFeeds:
            PartnerProvider(id: "purrperty_feed", name: "Listing feed",
                            purpose: "Sends your listings to rental sites that take feeds",
                            requirement: "Each site accepts the feed on its side",
                            entitlement: nil)
        case .telephony:
            PartnerProvider(id: "twilio", name: "Twilio",
                            purpose: "A phone number for each listing, and text reminders",
                            requirement: "Numbers are billed monthly",
                            entitlement: .listingPhone)
        case .email:
            PartnerProvider(id: "resend", name: "Resend",
                            purpose: "Reminders and receipts by email",
                            requirement: "Your sending domain, verified",
                            entitlement: nil)
        case .bankFeeds:
            PartnerProvider(id: "flinks", name: "Flinks",
                            purpose: "Brings in bank transactions to sort for taxes",
                            requirement: "You sign in to your bank through Flinks",
                            entitlement: .bankFeeds)
        case .rentReporting:
            PartnerProvider(id: "frontlobby", name: "FrontLobby",
                            purpose: "On-time rent helps tenants build credit",
                            requirement: "Each tenant opts in",
                            entitlement: nil)
        case .insurance:
            PartnerProvider(id: "insurance_partner", name: "Tenant insurance",
                            purpose: "Tenants buy or upload proof of insurance",
                            requirement: "Partner chosen at sign-up",
                            entitlement: nil)
        case .unknown:
            PartnerProvider(id: "unknown", name: "Unknown", purpose: "", requirement: "", entitlement: nil)
        }
    }

    /// The provider named on a server row, falling back to the default
    /// when the row names one this build doesn't know.
    static func provider(id: String, kind: Domain.PartnerConnection.Kind) -> PartnerProvider {
        let fallback = defaultProvider(for: kind)
        return fallback.id == id ? fallback
            : PartnerProvider(id: id, name: id.capitalized, purpose: fallback.purpose,
                              requirement: fallback.requirement, entitlement: fallback.entitlement)
    }

    /// Every capability the Integrations page lists, in order.
    static let kinds: [Domain.PartnerConnection.Kind] = [
        .payments, .screening, .listingFeeds, .rentReporting, .insurance,
        .email, .telephony, .bankFeeds, .documentVerification
    ]
}
