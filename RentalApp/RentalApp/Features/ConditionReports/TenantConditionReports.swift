//
//  TenantConditionReports.swift
//  RentalApp (Purrperty)
//
//  Condition Reports — The tenant's side: their move-in and move-out
//  reports, to read and sign. They can add comments (damage that was
//  already there) but never change the landlord's findings.
//

import SwiftUI

/// One report, read-only, with the tenant's sign-off.
struct TenantConditionReportView: View {

    @State private var viewModel: ConditionReportViewModel
    @State private var isSigning = false
    @Environment(\.dismiss) private var dismiss

    init(reportID: String, container: AppContainer) {
        _viewModel = State(initialValue: ConditionReportViewModel(reportID: reportID, container: container))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 4).padding(DS.Spacing.lg).frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded(let report):
                content(report)
            }
        }
        .background(DS.Colors.background)
        .navigationTitle(viewModel.report?.kind == .moveOut ? "Move-out report" : "Move-in report")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
        }
        .sheet(isPresented: $isSigning) {
            SignReportSheet(
                title: "Sign the report",
                statement: "By signing, you agree this report records the unit's condition, apart from anything you note in your comments. Once you sign, it can't be changed.",
                allowsComments: true
            ) { name, comments, png in
                await viewModel.signAsTenant(name: name, comments: comments, signature: png)
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task { await viewModel.load() }
    }

    private func content(_ report: Domain.Inspection) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                MascotGuide(
                    mood: report.tenantSignedAt == nil ? .help : .success,
                    message: report.tenantSignedAt == nil
                        ? "Check each room. If something's wrong or was already damaged, say so in your comments when you sign."
                        : "You signed this report. It's locked, so nobody can change it.",
                    mascotSize: 80
                )
                ForEach(viewModel.rooms, id: \.room) { group in
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        Text(group.room)
                            .font(DS.Typography.brand(.title3, weight: .bold))
                            .foregroundStyle(DS.Colors.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group.findings) { finding in
                            ReportItemCard(
                                finding: finding,
                                before: report.kind == .moveOut ? viewModel.baseline(for: finding) : nil,
                                isLocked: true,
                                viewModel: viewModel
                            )
                        }
                    }
                }
                if let summary = report.summary {
                    InkBannerCard(title: "Summary", lift: .soft) {
                        Text(summary).font(DS.Typography.brand(.body, weight: .medium)).foregroundStyle(DS.Ink.line)
                    }
                }
                if report.tenantSignedAt == nil {
                    DSButton(title: "Read it all? Sign", icon: "signature", isFullWidth: true) { isSigning = true }
                } else if let comments = report.tenantComments {
                    InkBannerCard(title: "Your comments", lift: .soft) {
                        Text(comments).font(DS.Typography.brand(.body, weight: .medium)).foregroundStyle(DS.Ink.line)
                    }
                }
            }
            .padding(DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.huge)
        }
    }
}
