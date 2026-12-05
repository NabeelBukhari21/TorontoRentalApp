//
//  RouteDestinationView.swift
//  RentalApp (Purrperty)
//
//  Navigation — Thin dispatchers. Tabs map to feature roots;
//  pushed routes delegate to their domain navigation module.
//

import SwiftUI

// MARK: - Tab Roots

struct TabRootView: View {

    let tab: AppTab

    var body: some View {
        switch tab {
        case .dashboard:
            DashboardView()
        case .properties:
            PropertyListView()
        case .maintenance:
            MaintenanceInboxView()
        case .messages:
            ConversationListView()
        case .search:
            SearchTabRoot()
        }
    }
}

// MARK: - Pushed Destinations

struct RouteDestinationView: View {

    let route: AppRoute

    var body: some View {
        switch route {
        case .assistant:
            AIAssistantView()
        case .askCopilot(let question):
            AIAssistantView(question: question)
        case .propertyDetail, .units, .unitDetail, .homeGuide, .conditionReport, .listings, .listing, .leads, .showings, .applications, .application, .accounting, .insurance, .vendors:
            PropertyNavigation.destination(for: route)
        case .tenants, .tenantDetail:
            TenantNavigation.destination(for: route)
        case .rentCollection, .tenantLedger:
            PaymentsNavigation.destination(for: route)
        case .maintenanceDetail:
            MaintenanceNavigation.destination(for: route)
        case .conversation:
            MessagesNavigation.destination(for: route)
        case .documents, .signatures, .envelope:
            DocumentNavigation.destination(for: route)
        case .notifications, .profile, .settings, .settingsSection:
            SettingsNavigation.destination(for: route)
        }
    }
}
