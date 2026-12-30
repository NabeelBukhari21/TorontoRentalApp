//
//  TenantPortalView.swift
//  RentalApp (Purrperty)
//
//  Tenant Portal — The app a tenant signs in to: their home, their
//  requests, their rent account and their landlord. Nothing from the
//  management app is reachable from here.
//

import SwiftUI

struct TenantPortalView: View {

    enum PortalTab: Hashable {
        case home, requests, guide, payments, messages
    }

    @State private var viewModel: TenantPortalViewModel
    @State private var selectedTab: PortalTab = .home
    @State private var isReportingProblem = false

    @Environment(SessionViewModel.self) private var sessionModel
    @State private var showDeleteAccount = false
    @State private var showSettings = false
    @Environment(\.container) private var container

    init(session: AuthSession, container: AppContainer) {
        _viewModel = State(initialValue: TenantPortalViewModel(
            session: session,
            portal: container.tenantPortal,
            tenants: container.tenants,
            payments: container.payments,
            maintenance: container.maintenance,
            conditionReports: container.lifecycle.conditionReports,
            signatures: container.lifecycle.signatures,
            showings: container.lifecycle.showings,
            visitTracker: .shared
        ))
    }

    var body: some View {
        Group {
            switch viewModel.phase {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.groupedBackground)
            case .notLinked:
                NavigationStack { notLinked }
            case .failed(let message):
                NavigationStack {
                    ContentUnavailableView {
                        PurrLabel("Couldn't Load Your Home", mood: .error)
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try Again") { Task { await viewModel.load() } }
                    }
                    .toolbar { accountMenu }
                }
            case .ready:
                tabs
            }
        }
        .task { await viewModel.load() }
        .sheet(isPresented: $showDeleteAccount) { DeleteAccountView(session: sessionModel) }
        .sheet(isPresented: $showSettings) {
            PortalSettingsView(session: viewModel.session, container: .shared,
                               onDeleteAccount: { showDeleteAccount = true },
                               onSignOut: { Task { await sessionModel.signOut() } })
        }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .maintenanceRequests) { await viewModel.load() }
        }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .leases) { await viewModel.load() }
        }
        .sheet(isPresented: $isReportingProblem) {
            if let location = viewModel.requestLocation {
                NewMaintenanceRequestView(container: container, fixedLocation: location)
            }
        }
    }

    // MARK: Tabs

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: AppSymbol.home.rawValue, value: .home) {
                NavigationStack {
                    TenantHomeView(viewModel: viewModel, selectedTab: $selectedTab, onReportProblem: reportProblem)
                        .toolbar { accountMenu }
                }
            }
            Tab("Requests", systemImage: AppSymbol.maintenance.rawValue, value: .requests) {
                NavigationStack {
                    TenantRequestsView(viewModel: viewModel, onReportProblem: reportProblem)
                }
            }
            Tab("Guide", systemImage: "book.pages.fill", value: .guide) {
                NavigationStack {
                    if let location = viewModel.requestLocation {
                        TenantGuideView(location: location, container: container) {
                            selectedTab = .messages
                        }
                    } else {
                        DSEmptyState(icon: "book.pages", title: "No home yet",
                                     message: "Your guide appears once your lease starts.", mood: .help)
                    }
                }
            }
            Tab("Payments", systemImage: AppSymbol.rent.rawValue, value: .payments) {
                NavigationStack {
                    TenantPaymentsView(viewModel: viewModel)
                }
            }
            Tab("Messages", systemImage: AppSymbol.messages.rawValue, value: .messages) {
                NavigationStack {
                    TenantMessagesView(viewModel: viewModel)
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func reportProblem() {
        isReportingProblem = true
    }

    // MARK: Not Linked

    private var notLinked: some View {
        ContentUnavailableView {
            PurrLabel("Waiting for Your Landlord", mood: .idleTimeout)
        } description: {
            Text("Your account isn't linked to a rental yet. Ask your landlord or property manager to invite \(viewModel.session.email) from Purrperty, and your lease, rent and requests will appear here.")
        }
        .navigationTitle("Purrperty")
        .toolbar { accountMenu }
    }

    // MARK: Account

    @ToolbarContentBuilder
    private var accountMenu: some ToolbarContent {
        InkToolbarItem {
            Menu {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
                Section(viewModel.session.email) {
                    Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        Task { await sessionModel.signOut() }
                    }
                    Button("Delete Account…", systemImage: "person.crop.circle.badge.xmark", role: .destructive) {
                        showDeleteAccount = true
                    }
                }
            } label: {
                InkIcon(symbol: "person.fill", size: 38)
            }
            .accessibilityLabel("Account")
        }
    }
}
