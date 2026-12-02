//
//  EnvelopeListView.swift
//  RentalApp (Purrperty)
//
//  Signatures — Everything sent for signature: what's waiting on you,
//  what's out, and what's done.
//

import SwiftUI

struct EnvelopeListView: View {

    @State private var viewModel: EnvelopeListViewModel
    @State private var isComposing = false
    @Environment(\.container) private var container
    @Environment(AppRouter.self) private var router

    init(container: AppContainer) {
        _viewModel = State(initialValue: EnvelopeListViewModel(
            repository: container.lifecycle.signatures, session: container.auth.currentSession))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 4).padding(DS.Spacing.lg).frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded(let all):
                if all.isEmpty {
                    DSEmptyState(icon: "signature", title: "Nothing to sign yet",
                                 message: "Send a lease, addendum or agreement. Each person signs in order, and you get a sealed copy with its history.",
                                 mood: .help, actionTitle: "Send a document") { isComposing = true }
                } else {
                    content
                }
            }
        }
        .background(DS.Colors.background)
        .navigationTitle("Signatures")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { isComposing = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Send a document to sign")
            }
        }
        .sheet(isPresented: $isComposing) {
            NewEnvelopeView(container: container) { sent in
                Task { await viewModel.load() }
                router.push(.envelope(envelopeID: sent.envelope.id.description))
            }
        }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                section("Waiting on you", viewModel.waitingOnMe, lift: .hot)
                section("Out for signature", viewModel.outForSignature, lift: .soft)
                section("Done", viewModel.finished, lift: .flat)
            }
            .padding(DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.huge)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [EnvelopeDetail], lift: InkLift) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text(title)
                    .font(DS.Typography.brand(.title3, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(items) { detail in
                    InkLinkCard(value: AppRoute.envelope(envelopeID: detail.envelope.id.description), lift: lift) {
                        EnvelopeCard(detail: detail)
                    }
                }
            }
        }
    }
}
