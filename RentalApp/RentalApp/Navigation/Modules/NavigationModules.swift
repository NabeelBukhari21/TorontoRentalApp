//
//  NavigationModules.swift
//  RentalApp (Purrperty)
//
//  Navigation — Domain navigation modules.
//  Each module owns its slice of the route space: which pushed routes
//  it renders, and how its deep-link paths resolve to a tab + stack.
//  `RouteDestinationView` dispatches to these; `AppRouter.open(_:)`
//  parses rentos:// URLs through them.
//
//  Adding a feature = add a case to AppRoute + one module. Nothing
//  else in the navigation layer changes.
//

import SwiftUI

// MARK: - Property Navigation

enum PropertyNavigation {

    static let deepLinkHost = "properties"

    @MainActor
    @ViewBuilder
    static func destination(for route: AppRoute) -> some View {
        switch route {
        case .propertyDetail(let propertyID):
            PropertyDetailView(propertyID: propertyID)
        case .unitDetail(let unitID):
            UnitDetailView(unitID: unitID)
        case .homeGuide(let propertyID, let unitID):
            HomeGuideEditorView(propertyID: propertyID, unitID: unitID, container: .shared)
        case .conditionReport(let reportID):
            ConditionReportView(reportID: reportID, container: .shared)
        case .listings:
            ListingListView(container: .shared)
        case .listing(let listingID):
            ListingEditorView(listingID: listingID, container: .shared)
        case .leads(let listingID):
            LeadsInboxView(listingID: listingID, container: .shared)
        case .showings(let listingID):
            ShowingsView(listingID: listingID, container: .shared)
        case .accounting:
            AccountingView(container: .shared)
        case .insurance:
            InsuranceComplianceView(container: .shared)
        case .vendors:
            VendorDirectoryView(container: .shared)
        case .applications(let listingID):
            ApplicationsView(listingID: listingID, container: .shared)
        case .application(let applicationID):
            ApplicationDetailView(applicationID: applicationID, container: .shared)
        case .units:
            NavigationComingSoonView(route: route)
        default:
            EmptyView()
        }
    }

    /// properties → list · properties/showings → every viewing time
    /// (the showing Live Activity) · properties/<id> → detail
    static func resolve(_ path: [String]) -> (tab: AppTab, stack: [AppRoute])? {
        guard let first = path.first else { return (.properties, []) }
        if first == showingsPath { return (.properties, [.listings, .showings(listingID: nil)]) }
        if first == accountingPath { return (.properties, [.accounting]) }
        if first == insurancePath { return (.properties, [.insurance]) }
        if first == vendorsPath { return (.properties, [.vendors]) }
        return (.properties, [.propertyDetail(propertyID: first)])
    }

    static let showingsPath = "showings"
    static let accountingPath = "accounting"
    static let insurancePath = "insurance"
    static let vendorsPath = "vendors"
}

// MARK: - Tenant Navigation

enum TenantNavigation {

    static let deepLinkHost = "tenants"

    @MainActor
    @ViewBuilder
    static func destination(for route: AppRoute) -> some View {
        switch route {
        case .tenants:
            TenantListView()
        case .tenantDetail(let tenantID):
            TenantDetailView(tenantID: tenantID)
        default:
            EmptyView()
        }
    }

    /// tenants → directory · tenants/<id> → profile
    static func resolve(_ path: [String]) -> (tab: AppTab, stack: [AppRoute])? {
        path.isEmpty
            ? (.properties, [.tenants])
            : (.properties, [.tenants, .tenantDetail(tenantID: path[0])])
    }
}

// MARK: - Payments Navigation

enum PaymentsNavigation {

    static let deepLinkHost = "rent"

    @MainActor
    @ViewBuilder
    static func destination(for route: AppRoute) -> some View {
        switch route {
        case .rentCollection:
            RentCollectionRoot()
        case .tenantLedger(let tenantID):
            TenantLedgerRoot(tenantID: tenantID)
        default:
            EmptyView()
        }
    }

    /// rent → this month's rent roll · rent/<tenant id> → their payments
    static func resolve(_ path: [String]) -> (tab: AppTab, stack: [AppRoute])? {
        path.isEmpty
            ? (.dashboard, [.rentCollection])
            : (.dashboard, [.rentCollection, .tenantLedger(tenantID: path[0])])
    }
}

// MARK: - Maintenance Navigation

enum MaintenanceNavigation {

    static let deepLinkHost = "maintenance"

    @MainActor
    @ViewBuilder
    static func destination(for route: AppRoute) -> some View {
        switch route {
        case .maintenanceDetail(let requestID):
            MaintenanceDetailView(ticketID: requestID)
        default:
            EmptyView()
        }
    }

    /// maintenance → inbox · maintenance/<id> → ticket
    static func resolve(_ path: [String]) -> (tab: AppTab, stack: [AppRoute])? {
        path.isEmpty
            ? (.maintenance, [])
            : (.maintenance, [.maintenanceDetail(requestID: path[0])])
    }
}

// MARK: - Messages Navigation

enum MessagesNavigation {

    static let deepLinkHost = "messages"

    @MainActor
    @ViewBuilder
    static func destination(for route: AppRoute) -> some View {
        switch route {
        case .conversation(let conversationID):
            ChatView(conversationID: conversationID)
        default:
            EmptyView()
        }
    }

    /// messages → list · messages/<id> → thread
    static func resolve(_ path: [String]) -> (tab: AppTab, stack: [AppRoute])? {
        path.isEmpty
            ? (.messages, [])
            : (.messages, [.conversation(conversationID: path[0])])
    }
}

// MARK: - Document Navigation

enum DocumentNavigation {

    static let deepLinkHost = "documents"

    @MainActor
    @ViewBuilder
    static func destination(for route: AppRoute) -> some View {
        switch route {
        case .documents:
            DocumentCenterView()
        case .signatures:
            EnvelopeListView(container: .shared)
        case .envelope(let envelopeID):
            EnvelopeDetailView(envelopeID: envelopeID, container: .shared)
        default:
            EmptyView()
        }
    }

    /// documents → document center (lives off the dashboard stack)
    static func resolve(_ path: [String]) -> (tab: AppTab, stack: [AppRoute])? {
        (.dashboard, [.documents])
    }
}

// MARK: - Settings Navigation

enum SettingsNavigation {

    static let deepLinkHost = "settings"

    @MainActor
    @ViewBuilder
    static func destination(for route: AppRoute) -> some View {
        switch route {
        case .settings:
            SettingsHubView()
        case .settingsSection(let section):
            SettingsSectionView(section: section)
        case .profile:
            SettingsSectionView(section: .profile)
        case .notifications:
            NotificationsView()
        default:
            EmptyView()
        }
    }

    /// settings → hub · settings/<section> → page
    static func resolve(_ path: [String]) -> (tab: AppTab, stack: [AppRoute])? {
        if let raw = path.first, let section = SettingsSection(rawValue: raw) {
            return (.dashboard, [.settings, .settingsSection(section: section)])
        }
        return (.dashboard, [.settings])
    }
}

// MARK: - Coming Soon

/// Refined landing for destinations shipping in the next release.
struct NavigationComingSoonView: View {

    let route: AppRoute

    var body: some View {
        ZStack {
            DSAmbientBackground()

            VStack {
                Spacer()

                DSEmptyState(
                    icon: route.icon,
                    title: route.title,
                    message: "Unit-level views arrive in the next release. Units are visible today inside each property's detail page.",
                    mood: .comingSoon
                )

                Spacer()
            }
        }
        .navigationTitle(route.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
