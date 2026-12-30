//
//  TenantPortalView.swift
//  RentalApp (Purrperty)
//
//  Tenant Portal — The app a tenant signs in to: their home, their
//  repairs, their rent and their landlord, on the same paw bar as the
//  staff app. Nothing from the management app is reachable from here.
//

import SwiftUI

struct TenantPortalView: View {

    /// In the bar's order; Home is the paw.
    enum PortalTab: Int, CaseIterable {
        case repairs, rent, home, guide, messages
    }

    /// Pages pushed over Home and Repairs.
    enum Page: Hashable {
        case trophies, myHome
        case request(id: String)
    }

    @State private var viewModel: TenantPortalViewModel
    @State private var payOnline: TenantPayOnlineViewModel
    @State private var rentReporting: TenantRentReportingViewModel
    @State private var insurance: TenantInsuranceViewModel
    @State private var closet = TenantCloset()

    @State private var tab: PortalTab = .home
    @State private var homePath: [Page] = []
    @State private var repairsPath: [Page] = []
    @State private var isReportingProblem = false
    @State private var showDeleteAccount = false
    @State private var showAccount = false

    @State private var tabBar = TabBarModel()
    @State private var isKeyboardUp = false
    @Environment(SessionViewModel.self) private var sessionModel
    @Environment(\.container) private var container
    @Environment(\.toasts) private var toasts
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    /// As in the staff app: iPad and the largest text keep the system bar.
    private var usesPawBar: Bool { sizeClass == .compact && !typeSize.isAccessibilitySize }
    private var showsPawBar: Bool { usesPawBar && !isKeyboardUp }
    private var barRoom: CGFloat { showsPawBar ? PawBar.height : 0 }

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
        _payOnline = State(initialValue: TenantPayOnlineViewModel(container: container))
        _rentReporting = State(initialValue: TenantRentReportingViewModel(container: container))
        _insurance = State(initialValue: TenantInsuranceViewModel(container: container))
    }

    var body: some View {
        Group {
            switch viewModel.phase {
            case .loading:
                PurrPlayStage(mood: .loading, game: .keys, purrSize: 230) {
                    SayBubble { Text("One sec, finding your keys…") }
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DS.Colors.background)
            case .notLinked:
                NavigationStack { notLinked }
            case .failed(let message):
                NavigationStack {
                    ContentUnavailableView {
                        PurrLabel("Couldn't Load Your Home", mood: .error)
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try Again") { Task { await load() } }
                    }
                    .toolbar { accountButton }
                }
            case .ready:
                tabs
            }
        }
        .task { await load() }
        .onChange(of: rewards?.earned.map(\.id), initial: true) { _, _ in announceBadges() }
        // The ledger can arrive before the page is ready.
        .onChange(of: viewModel.phase == .ready) { _, _ in announceBadges() }
        .sheet(isPresented: $showDeleteAccount) { DeleteAccountView(session: sessionModel) }
        .sheet(isPresented: $showAccount) {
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
        .sheet(isPresented: $insurance.isAdding) { TenantInsuranceFormView(viewModel: insurance) }
        .sheet(isPresented: $isReportingProblem) {
            if let location = viewModel.requestLocation {
                TenantReportView(location: location, container: container)
            }
        }
    }

    private func load() async {
        async let portal: Void = viewModel.load()
        async let online: Void = payOnline.load()
        async let reporting: Void = rentReporting.load()
        async let insured: Void = insurance.load()
        _ = await (portal, online, reporting, insured)
    }

    // MARK: Tabs

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Repairs", systemImage: AppSymbol.maintenance.rawValue, value: PortalTab.repairs) {
                NavigationStack(path: $repairsPath) {
                    root(TenantRequestsView(viewModel: viewModel, onReportProblem: reportProblem))
                        .navigationDestination(for: Page.self) { page($0).inkBackButton() }
                }
            }
            Tab("Rent", systemImage: AppSymbol.rent.rawValue, value: PortalTab.rent) {
                NavigationStack {
                    root(TenantPaymentsView(viewModel: viewModel, payOnline: payOnline, rentReporting: rentReporting))
                }
            }
            Tab("Home", systemImage: AppSymbol.home.rawValue, value: PortalTab.home) {
                NavigationStack(path: $homePath) {
                    root(TenantHomeView(viewModel: viewModel, insurance: insurance, rewards: rewards, closet: closet,
                                        onOpen: { homePath.append($0) }, onTab: { tab = $0 },
                                        onReportProblem: reportProblem, onAccount: { showAccount = true },
                                        onRefresh: { await load() }))
                        .navigationDestination(for: Page.self) { page($0).inkBackButton() }
                }
            }
            Tab("Guide", systemImage: "book.pages.fill", value: PortalTab.guide) {
                NavigationStack {
                    if let location = viewModel.requestLocation {
                        root(TenantGuideView(location: location, container: container) { tab = .messages })
                    } else {
                        root(DSEmptyState(icon: "book.pages", title: "No home yet",
                                          message: "Your guide appears once your lease starts.", mood: .help))
                    }
                }
            }
            Tab("Messages", systemImage: AppSymbol.messages.rawValue, value: PortalTab.messages) {
                NavigationStack {
                    TenantMessagesView(viewModel: viewModel)
                        .safeAreaPadding(.bottom, barRoom)
                        .toolbar(usesPawBar ? .hidden : .automatic, for: .tabBar)
                }
            }
        }
        .pawBar([
            PawBarItem(title: "Repairs", icon: AppSymbol.maintenance.rawValue),
            PawBarItem(title: "Rent", icon: "dollarsign.circle"),
            PawBarItem(title: "Home", icon: "house"),
            PawBarItem(title: "Guide", icon: "book.pages"),
            PawBarItem(title: "Messages", icon: AppSymbol.messages.rawValue),
        ], selection: tabIndex, isUsed: usesPawBar, isShown: showsPawBar, isKeyboardUp: $isKeyboardUp, model: tabBar)
        .environment(\.purrLockedMoves, Set((rewards?.badges ?? []).filter { !$0.isEarned }.map(\.id.costume)))
    }

    private func root(_ content: some View) -> some View {
        content
            .reportsScroll(to: usesPawBar ? tabBar : nil)
            .toolbar(usesPawBar ? .hidden : .automatic, for: .tabBar)
    }

    @ViewBuilder
    private func page(_ page: Page) -> some View {
        Group {
            switch page {
            case .trophies:
                TenantTrophyRoom(rewards: rewards ?? .none, closet: closet)
            case .myHome:
                TenantMyHomeView(viewModel: viewModel, insurance: insurance) { tab = .messages }
            case .request(let id):
                TenantRequestDetailView(requestID: id, viewModel: viewModel, onMessage: { tab = .messages }, onReportAgain: reportProblem)
            }
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .reportsScroll(to: usesPawBar ? tabBar : nil)
        .toolbar(usesPawBar ? .hidden : .automatic, for: .tabBar)
        .safeAreaPadding(.bottom, barRoom)
    }

    /// Picking the tab you're on goes back to its start, as in the staff app.
    private var tabIndex: Binding<Int> {
        Binding(get: { tab.rawValue }, set: { index in
            let picked = PortalTab(rawValue: index) ?? .home
            if picked == tab {
                if picked == .home { homePath = [] }
                if picked == .repairs { repairsPath = [] }
            }
            tab = picked
        })
    }

    private func reportProblem() { isReportingProblem = true }

    // MARK: Rewards

    private var rewards: TenantRewards? {
        guard let ledger = viewModel.ledger else { return nil }
        return TenantRewardsCalculator.rewards(from: ledger, deeds: TenantDeeds(
            insuranceCovered: [.ok, .expiring].contains(insurance.status?.state ?? .missing),
            repairsFixed: viewModel.closedRequests.count,
            documentsSigned: viewModel.documentsSigned,
            movedIn: viewModel.lease?.start
        ))
    }

    private func announceBadges() {
        guard viewModel.phase == .ready, let rewards, let tenantID = viewModel.account?.tenantID else { return }
        closet.open(for: tenantID)
        if let badge = closet.newlyEarned(in: rewards).first {
            toasts.success("New trophy: \(badge.title)! Purr's \(badge.id.costumeTitle.lowercased()) is unlocked.", mood: badge.id.costume)
        }
    }

    // MARK: Not Linked

    private var notLinked: some View {
        ContentUnavailableView {
            PurrLabel("Waiting for Your Landlord", mood: .idleTimeout)
        } description: {
            Text("Your account isn't linked to a rental yet. Ask your landlord or property manager to invite \(viewModel.session.email) from Purrperty, and your lease, rent and requests will appear here.")
        }
        .navigationTitle("Purrperty")
        .toolbar { accountButton }
    }

    private var accountButton: some ToolbarContent {
        InkToolbarItem {
            InkIconButton(symbol: "person.fill", label: "Account", size: 38) { showAccount = true }
        }
    }
}
