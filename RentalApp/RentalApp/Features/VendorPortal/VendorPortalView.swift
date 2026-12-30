//
//  VendorPortalView.swift
//  RentalApp (Purrperty)
//
//  Vendor Portal — The app a contractor signs in to: their jobs and their
//  thread with the organization that sends them work, on the same paw bar
//  as the staff app. Nothing else from the management app is reachable.
//

import Combine
import SwiftUI
import UIKit

struct VendorPortalView: View {

    @State private var viewModel: VendorPortalViewModel

    @Environment(SessionViewModel.self) private var sessionModel
    @State private var showDeleteAccount = false
    @State private var tab: VendorTab = .jobs
    /// The open job, pushed over the board.
    @State private var path: [String] = []
    @State private var tabBar = TabBarModel()
    @State private var isKeyboardUp = false
    @Environment(\.container) private var container
    @Environment(\.feedback) private var feedback
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    /// As in the staff app: iPad and the largest text keep the system bar.
    private var usesPawBar: Bool { sizeClass == .compact && !typeSize.isAccessibilitySize }
    /// A job has its own buttons at the bottom, and typing needs the room.
    private var showsPawBar: Bool { usesPawBar && !isKeyboardUp && (tab != .jobs || path.isEmpty) }

    init(session: AuthSession, container: AppContainer) {
        _viewModel = State(initialValue: VendorPortalViewModel(
            session: session,
            portal: container.vendorPortal,
            maintenance: container.maintenance,
            sync: container.sync,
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
                NavigationStack {
                    VStack(spacing: DS.Spacing.lg) {
                        ContentUnavailableView {
                            PurrLabel("No Jobs Yet", mood: .cloudRide)
                        } description: {
                            Text("Your account isn't linked to a property manager yet. If they sent you an invite code, enter it here.")
                        }
                        VendorInviteCodeEntry(work: container.lifecycle.vendorWork) { Task { await viewModel.load() } }
                            .padding(.horizontal, DS.Spacing.lg)
                        Spacer()
                    }
                    .navigationTitle("Purrperty")
                    .toolbar { accountMenu }
                }
            case .failed(let message):
                NavigationStack {
                    ContentUnavailableView {
                        PurrLabel("Couldn't Load Your Jobs", mood: .error)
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
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .maintenanceRequests) { await viewModel.load() }
        }
    }

    // MARK: Tabs

    private enum VendorTab: Int, CaseIterable {
        case messages, jobs, settings
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Messages", systemImage: AppSymbol.messages.rawValue, value: VendorTab.messages) {
                NavigationStack {
                    messages
                        .safeAreaPadding(.bottom, showsPawBar ? PawBar.height : 0)
                        .toolbar(usesPawBar ? .hidden : .automatic, for: .tabBar)
                }
            }
            Tab("Jobs", systemImage: AppSymbol.vendor.rawValue, value: VendorTab.jobs) {
                NavigationStack(path: $path) {
                    VendorJobsView(viewModel: viewModel)
                        .reportsScroll(to: usesPawBar ? tabBar : nil)
                        .toolbar(usesPawBar ? .hidden : .automatic, for: .tabBar)
                        .navigationDestination(for: String.self) { id in
                            VendorJobDetailView(jobID: id, viewModel: viewModel)
                        }
                }
            }
            .badge(viewModel.newJobs.count)
            Tab("Settings", systemImage: "gearshape", value: VendorTab.settings) {
                PortalSettingsView(session: viewModel.session, container: .shared, isSheet: false,
                                   onDeleteAccount: { showDeleteAccount = true },
                                   onSignOut: { Task { await sessionModel.signOut() } })
                    .safeAreaPadding(.bottom, showsPawBar ? PawBar.height : 0)
                    .toolbar(usesPawBar ? .hidden : .automatic, for: .tabBar)
            }
        }
        .overlay { if usesPawBar { PanelCut(trigger: tab) } }
        .overlay(alignment: .bottom) {
            if showsPawBar {
                PawBar(items: [
                    PawBarItem(title: "Messages", icon: AppSymbol.messages.rawValue),
                    PawBarItem(title: "Jobs", icon: AppSymbol.vendor.rawValue, badge: viewModel.newJobs.count),
                    PawBarItem(title: "Settings", icon: "gearshape"),
                ], selection: tabIndex, model: tabBar)
                .ignoresSafeArea(.keyboard)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(DS.Motion.smooth, value: showsPawBar)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isKeyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isKeyboardUp = false }
        .onAppear { tabBar.feedback = feedback }
        .onChange(of: tab) { _, _ in tabBar.reset() }
    }

    /// Picking the tab you're on goes back to its start, as in the staff app.
    private var tabIndex: Binding<Int> {
        Binding(get: { tab.rawValue }, set: { index in
            let picked = VendorTab(rawValue: index) ?? .jobs
            if picked == tab, picked == .jobs { path = [] }
            tab = picked
        })
    }

    @ViewBuilder
    private var messages: some View {
        if let account = viewModel.account, let conversationID = account.conversationID {
            ChatView(
                conversationID: conversationID,
                perspective: .counterpart(otherName: account.client.name, context: "Property manager"),
                container: container
            )
        } else if let client = viewModel.account?.client {
            ContentUnavailableView {
                PurrLabel("No Messages Yet", mood: .inboxEmpty)
            } description: {
                Text("\(client.name) hasn't started a conversation with you in Purrperty yet. You can email \(client.email).")
            } actions: {
                if let url = URL(string: "mailto:\(client.email)") {
                    Link("Email \(client.name)", destination: url)
                }
            }
            .navigationTitle("Messages")
        }
    }

    // MARK: Account

    @ToolbarContentBuilder
    private var accountMenu: some ToolbarContent {
        InkToolbarItem {
            Menu {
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
