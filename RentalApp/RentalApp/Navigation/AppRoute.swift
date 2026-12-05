//
//  AppRoute.swift
//  RentalApp
//
//  Navigation — Single source of truth for every destination in the app.
//  Tabs, push routes, bottom sheets, and full-screen covers are all
//  modeled as values so navigation stays data-driven and testable.
//

import SwiftUI

// MARK: - Tabs

/// Top-level sections shown in the tab bar (iPhone) and sidebar (iPad).
/// `search` is the system search tab (`Tab(role: .search)`): it sits
/// apart from the others in the tab bar and owns global search.
///
/// Four sections plus Search, because an iPhone tab bar fits five; a
/// sixth would push two tabs into a "More" tab. The AI Copilot lives on
/// Home's stack instead (`AppRoute.assistant`).
enum AppTab: String, CaseIterable, Identifiable, Hashable, Codable {
    case dashboard
    case properties
    case maintenance
    case messages
    case search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Home"
        case .properties: "Properties"
        case .maintenance: "Maintenance"
        case .messages: "Messages"
        case .search: "Search"
        }
    }

    var symbol: AppSymbol {
        switch self {
        case .dashboard: .home
        case .properties: .properties
        case .maintenance: .maintenance
        case .messages: .messages
        case .search: .search
        }
    }

    var icon: String { symbol.rawValue }
}

// MARK: - Push Routes

/// Destinations pushed onto a `NavigationStack`.
/// Associated values carry only identifiers — views resolve their own data later.
/// `Codable` so navigation state survives relaunch and deep links round-trip.
enum AppRoute: Hashable, Codable {
    case assistant
    /// Copilot, answering a question asked somewhere else (Home's search).
    case askCopilot(question: String)
    case propertyDetail(propertyID: String)
    case units(propertyID: String)
    case unitDetail(unitID: String)
    /// A building's Home Guide, or one unit's (its own entries plus the
    /// building's) when `unitID` is set.
    case homeGuide(propertyID: String, unitID: String?)
    /// Vacant units advertised, and one listing.
    case listings
    case listing(listingID: String)
    /// Inquiries: all, or one listing's.
    case leads(listingID: String?)
    /// Viewing times: all listings', or one listing's.
    case showings(listingID: String?)
    case applications(listingID: String?)
    case accounting
    case insurance
    case vendors
    case application(applicationID: String)
    /// A move-in or move-out condition report.
    case conditionReport(reportID: String)
    case tenants
    case tenantDetail(tenantID: String)
    case rentCollection
    case tenantLedger(tenantID: String)
    case maintenanceDetail(requestID: String)
    case conversation(conversationID: String)
    case documents
    /// Documents sent for signature.
    case signatures
    case envelope(envelopeID: String)
    case notifications
    case profile
    case settings
    case settingsSection(section: SettingsSection)

    var title: String {
        switch self {
        case .assistant, .askCopilot: "Copilot"
        case .propertyDetail: "Property Details"
        case .units: "Units"
        case .unitDetail: "Unit"
        case .homeGuide: "Home Guide"
        case .conditionReport: "Condition Report"
        case .listings: "Listings"
        case .listing: "Listing"
        case .leads: "Inquiries"
        case .showings: "Showings"
        case .applications: "Applications"
        case .accounting: "Money and taxes"
        case .insurance: "Tenant insurance"
        case .vendors: "Vendors"
        case .application: "Application"
        case .tenants: "Tenants"
        case .tenantDetail: "Tenant"
        case .rentCollection: "Rent"
        case .tenantLedger: "Payments"
        case .maintenanceDetail: "Request"
        case .conversation: "Conversation"
        case .documents: "Documents"
        case .signatures: "Signatures"
        case .envelope: "Signature"
        case .notifications: "Notifications"
        case .profile: "Profile"
        case .settings: "Settings"
        case .settingsSection(let section): section.title
        }
    }

    var icon: String {
        switch self {
        case .assistant, .askCopilot: AppSymbol.assistant.rawValue
        case .propertyDetail: DS.Icons.properties
        case .units, .unitDetail: DS.Icons.unit
        case .homeGuide: "book.pages.fill"
        case .conditionReport: "checklist"
        case .listings, .listing: "megaphone.fill"
        case .leads: "tray.full.fill"
        case .showings: "calendar.badge.clock"
        case .applications, .application: "doc.text.magnifyingglass"
        case .accounting: "chart.bar.doc.horizontal"
        case .insurance: "checkmark.shield"
        case .vendors: "wrench.and.screwdriver"
        case .tenants: DS.Icons.tenants
        case .tenantDetail: DS.Icons.tenant
        case .rentCollection, .tenantLedger: AppSymbol.rent.rawValue
        case .maintenanceDetail: DS.Icons.maintenance
        case .conversation: DS.Icons.messages
        case .documents: DS.Icons.documents
        case .signatures, .envelope: "signature"
        case .notifications: DS.Icons.notifications
        case .profile: DS.Icons.tenant
        case .settings: DS.Icons.settings
        case .settingsSection(let section): section.icon
        }
    }
}

// MARK: - Bottom Sheets

/// Modals presented as bottom sheets with detents.
enum DSSheetRoute: Identifiable, Hashable {
    case globalSearch
    case quickActions
    case newProperty
    case newMaintenanceRequest
    case newTenant
    case filters

    var id: String {
        switch self {
        case .globalSearch: "globalSearch"
        case .quickActions: "quickActions"
        case .newProperty: "newProperty"
        case .newMaintenanceRequest: "newMaintenanceRequest"
        case .newTenant: "newTenant"
        case .filters: "filters"
        }
    }

    var title: String {
        switch self {
        case .globalSearch: "Search"
        case .quickActions: "Quick Actions"
        case .newProperty: "New Property"
        case .newMaintenanceRequest: "New Request"
        case .newTenant: "New Tenant"
        case .filters: "Filters"
        }
    }

    /// Preferred sheet heights per modal.
    var detents: Set<PresentationDetent> {
        switch self {
        // Large only: a half-height search sheet shows three results and
        // hides the keyboard behind the fold.
        case .globalSearch: [.large]
        case .quickActions: [.height(340)]
        case .newProperty: [.medium, .large]
        case .newMaintenanceRequest: [.large]
        case .newTenant: [.large]
        case .filters: [.medium]
        }
    }
}

// MARK: - Full-Screen Covers

/// Immersive flows presented over the entire app.
enum DSFullScreenRoute: Identifiable, Hashable {
    case onboarding
    case authentication
    case photoViewer(photoID: String)

    var id: String {
        switch self {
        case .onboarding: "onboarding"
        case .authentication: "authentication"
        case .photoViewer(let photoID): "photoViewer-\(photoID)"
        }
    }

    var title: String {
        switch self {
        case .onboarding: "Onboarding"
        case .authentication: "Sign In"
        case .photoViewer: "Photo"
        }
    }
}
