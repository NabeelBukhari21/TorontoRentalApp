//
//  TenantConditionReports.swift
//  RentalApp (Purrperty)
//
//  Condition Reports — The tenant's side: their move-in and move-out
//  reports, to read and sign. They can add comments (damage that was
//  already there) but never change the landlord's findings.
//

import SwiftUI

/// The tenant portal's list of reports. The portal's view model loads them,
/// so this has nothing to fetch.
struct TenantConditionReportsSection: View {

    let reports: [Domain.Inspection]
    /// Opens a report. The page presents it: a sheet on a List section
    /// doesn't reliably present.
    let onOpen: (Domain.Inspection) -> Void

    var body: some View {
        Section("Condition reports") {
            ForEach(reports) { report in
                Button { onOpen(report) } label: {
                    HStack(spacing: DS.Spacing.md) {
                        Image(systemName: report.tenantSignedAt == nil ? "signature" : "checkmark.seal.fill")
                            .font(DS.Typography.brandFixed(16, weight: .bold))
                            .foregroundStyle(report.tenantSignedAt == nil ? DS.Colors.brandInk : DS.Colors.success)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(report.kind == .moveOut ? "Move-out report" : "Move-in report")
                                .font(DS.Typography.brand(.headline, weight: .bold))
                                .foregroundStyle(DS.Ink.line)
                            Text(subtitle(report))
                                .font(DS.Typography.brand(.caption, weight: .medium))
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                }
            }
        }
        .inkFormRows()
    }

    private func subtitle(_ report: Domain.Inspection) -> String {
        guard let signed = report.tenantSignedAt else { return "Ready for you to read and sign" }
        return "You signed \(signed.formatted(date: .abbreviated, time: .omitted))"
    }
}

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
