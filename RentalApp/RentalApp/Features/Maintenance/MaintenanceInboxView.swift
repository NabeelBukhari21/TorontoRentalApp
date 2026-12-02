//
//  MaintenanceInboxView.swift
//  RentalApp (Purrperty)
//
//  Maintenance — The Maintenance tab. The screen itself is
//  `MaintenanceInbox`; this owns the view model, keeps it live, and opens
//  requests and the new-request form.
//

import SwiftUI

// MARK: - Inbox View

struct MaintenanceInboxView: View {

    @Environment(AppRouter.self) private var router
    @Environment(\.container) private var container
    @State private var viewModel: MaintenanceInboxViewModel

    /// Builds against the app's shared graph.
    init() {
        self.init(container: .shared)
    }

    init(container: AppContainer) {
        _viewModel = State(initialValue: MaintenanceInboxViewModel(
            repository: container.maintenance,
            notifications: container.notifications
        ))
    }

    var body: some View {
        ZStack {
            DS.Colors.background.ignoresSafeArea()
            MaintenanceInbox(
                viewModel: viewModel,
                onOpen: { router.push(.maintenanceDetail(requestID: $0.id)) },
                onNew: { router.present(.newMaintenanceRequest) }
            )
            .toolbar(.hidden, for: .navigationBar)
        }
        .task { await viewModel.load() }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .maintenanceRequests) {
                await viewModel.refresh()
            }
        }
        .navigationTitle("Maintenance")
    }
}
