//
//  VendorPortalView.swift
//  RentalApp (Purrperty)
//
//  Vendor Portal — The app a contractor signs in to: their jobs and their
//  thread with the organization that sends them work. Nothing else from
//  the management app is reachable.
//

import SwiftUI

struct VendorPortalView: View {

    @State private var viewModel: VendorPortalViewModel

    @Environment(SessionViewModel.self) private var sessionModel
    @State private var showDeleteAccount = false
    @State private var showSettings = false
    @Environment(\.container) private var container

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
        .sheet(isPresented: $showSettings) {
            PortalSettingsView(session: viewModel.session, container: .shared,
                               onDeleteAccount: { showDeleteAccount = true },
                               onSignOut: { Task { await sessionModel.signOut() } })
        }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .maintenanceRequests) { await viewModel.load() }
        }
    }

    // MARK: Tabs

    private var tabs: some View {
        TabView {
            Tab("Jobs", systemImage: AppSymbol.vendor.rawValue) {
                NavigationStack {
                    VendorJobsView(viewModel: viewModel)
                        .toolbar { accountMenu }
                }
            }
            .badge(viewModel.newJobs.count)

            Tab("Messages", systemImage: AppSymbol.messages.rawValue) {
                NavigationStack {
                    messages
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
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
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Account", systemImage: AppSymbol.person.rawValue) {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
                Section(viewModel.account.map { "\($0.contactName) · \($0.company)" } ?? viewModel.session.email) {
                    Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        Task { await sessionModel.signOut() }
                    }
                    Button("Delete Account…", systemImage: "person.crop.circle.badge.xmark", role: .destructive) {
                        showDeleteAccount = true
                    }
                }
            }
        }
    }
}
