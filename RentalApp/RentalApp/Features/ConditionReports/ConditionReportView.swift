//
//  ConditionReportView.swift
//  RentalApp (Purrperty)
//
//  Condition Reports — The landlord fills in a move-in or move-out report
//  room by room, signs it, and sends it to the tenant to sign. A move-out
//  report shows each item's move-in condition beside it.
//

import SwiftUI
import PhotosUI

struct ConditionReportView: View {

    @State private var viewModel: ConditionReportViewModel
    @State private var isSigning = false
    @State private var isAddingRoom = false
    @State private var newRoom = ""

    init(reportID: String, container: AppContainer) {
        _viewModel = State(initialValue: ConditionReportViewModel(reportID: reportID, container: container))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 5)
                    .padding(DS.Spacing.lg)
                    .frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded(let report):
                content(report)
            }
        }
        .background(DS.Colors.background)
        .navigationTitle(viewModel.report?.kind == .moveOut ? "Move-out report" : "Move-in report")
        .navigationSubtitle(viewModel.placeName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if viewModel.isSaving || viewModel.isUploading {
                    ProgressView().accessibilityLabel("Saving")
                }
            }
        }
        .sheet(isPresented: $isSigning) {
            SignReportSheet(
                title: "Sign as landlord",
                statement: "By signing, you confirm this report records the unit's condition as it is today."
            ) { name, _, png in
                await viewModel.signAsStaff(name: name, signature: png)
            }
        }
        .alert("Add a room", isPresented: $isAddingRoom) {
            TextField("Room name", text: $newRoom)
            Button("Add") { viewModel.addRoom(newRoom); newRoom = "" }
            Button("Cancel", role: .cancel) { newRoom = "" }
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
        .onDisappear { Task { await viewModel.save() } }
    }

    private func content(_ report: Domain.Inspection) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                header(report)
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
                                isLocked: viewModel.isLocked,
                                viewModel: viewModel
                            )
                        }
                    }
                }
                if !viewModel.isLocked {
                    addRoomButton
                    summaryField
                    if report.staffSignedAt == nil && report.tenantSignedAt == nil {
                        GuestInspectorCard(reportID: viewModel.reportID)
                    }
                }
                signOff(report)
                fileButton
            }
            .padding(DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.huge)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Header

    private func header(_ report: Domain.Inspection) -> some View {
        InkBannerCard(title: report.kind == .moveOut ? "Move-out" : "Move-in", lift: .ink) {
            InkChip(text: statusText(report), style: report.isFullySigned ? .mint : report.tenantSignedAt != nil ? .gold : .plain)
        } content: {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Text("\(viewModel.findings.count) items · \(viewModel.concerns) need attention")
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                Text("Started \(report.createdAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(DS.Typography.brand(.subheadline, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
                if let baseline = viewModel.baseline {
                    Label("Compared with the move-in report from \(baseline.createdAt.formatted(date: .abbreviated, time: .omitted))", systemImage: "arrow.left.arrow.right")
                        .font(DS.Typography.brand(.caption, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                } else if report.kind == .moveOut {
                    Label("No move-in report to compare with.", systemImage: "info.circle")
                        .font(DS.Typography.brand(.caption, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                if viewModel.isLocked {
                    Label("Signed by the tenant, so it can't change. Start a new report if something's wrong.", systemImage: "lock.fill")
                        .font(DS.Typography.brand(.caption, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
            }
        }
    }

    private func statusText(_ report: Domain.Inspection) -> String {
        if report.isFullySigned { return "Signed" }
        if report.tenantSignedAt != nil { return "Tenant signed" }
        if report.staffSignedAt != nil { return "You signed" }
        return "Draft"
    }

    // MARK: Editing extras

    private var addRoomButton: some View {
        Button { isAddingRoom = true } label: {
            Label("Add a room", systemImage: "plus")
                .font(DS.Typography.brand(.headline, weight: .bold))
                .foregroundStyle(DS.Colors.brandInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Spacing.md)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(DS.Ink.paper))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(DS.Ink.line, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [7, 6])))
        }
        .buttonStyle(DSPressStyle(scale: 0.98))
    }

    private var summaryField: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text("SUMMARY").dsOverline()
            TextField("Overall condition, keys handed over, meter readings…", text: $viewModel.summary, axis: .vertical)
                .lineLimit(3...8)
                .font(DS.Typography.brand(.body, weight: .medium))
                .padding(DS.Spacing.md)
                .inkPanel(radius: 14, lift: .soft, line: 2.5, drop: CGSize(width: 3, height: 4))
        }
    }

    // MARK: Sign-off

    private func signOff(_ report: Domain.Inspection) -> some View {
        InkBannerCard(title: "Sign-off", lift: .soft) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                signerRow("Landlord", name: report.staffSignerName, at: report.staffSignedAt)
                signerRow("Tenant", name: report.tenantSignerName, at: report.tenantSignedAt)
                if let comments = report.tenantComments {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("TENANT'S COMMENTS").dsOverline()
                        Text(comments)
                            .font(DS.Typography.brand(.body, weight: .medium))
                            .foregroundStyle(DS.Ink.line)
                    }
                }
                if report.staffSignedAt == nil {
                    DSButton(title: "Sign as landlord", icon: "signature", isFullWidth: true) { isSigning = true }
                }
                if report.tenantSignedAt == nil {
                    if report.leaseID == nil {
                        Text("There's no lease on this unit, so there's no tenant to sign.")
                            .font(DS.Typography.brand(.caption, weight: .medium))
                            .foregroundStyle(DS.Colors.textSecondary)
                    } else {
                        Text("Your tenant can read and sign this in their portal now. Once they sign, it's locked.")
                            .font(DS.Typography.brand(.caption, weight: .medium))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                }
            }
        }
    }

    private func signerRow(_ role: String, name: String?, at date: Date?) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            Image(systemName: date == nil ? "circle.dashed" : "checkmark.seal.fill")
                .font(DS.Typography.brandFixed(18, weight: .bold))
                .foregroundStyle(date == nil ? DS.Colors.textTertiary : DS.Colors.success)
            VStack(alignment: .leading, spacing: 1) {
                Text(role)
                    .font(DS.Typography.brand(.caption, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)
                Text(name.map { "\($0) · \(date?.formatted(date: .abbreviated, time: .shortened) ?? "")" } ?? "Not signed yet")
                    .font(DS.Typography.brand(.subheadline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var fileButton: some View {
        if let url = viewModel.pdfURL {
            ShareLink(item: url) {
                Label("Share the PDF", systemImage: "square.and.arrow.up")
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Spacing.md)
                    .foregroundStyle(DS.Ink.line)
                    .inkPanel(radius: 16, lift: .soft)
            }
            Label("Saved in Documents ▸ Inspections.", systemImage: "checkmark.circle.fill")
                .font(DS.Typography.brand(.caption, weight: .semibold))
                .foregroundStyle(DS.Colors.textSecondary)
        } else {
            DSButton(title: "Save PDF to Documents", icon: "doc.richtext.fill", variant: .secondary, isFullWidth: true) {
                Task { await viewModel.fileReport() }
            }
        }
    }
}

// MARK: - Item card

/// One item: its condition, notes and photos, and (move-out) how it was
/// at move-in.
struct ReportItemCard: View {

    let finding: Domain.Inspection.Finding
    let before: Domain.Inspection.Finding?
    let isLocked: Bool
    let viewModel: ConditionReportViewModel

    @State private var notes: String = ""
    @State private var pick: PhotosPickerItem?
    @Environment(\.feedback) private var feedback

    private static let conditions: [Domain.Inspection.Finding.Severity] = [.ok, .minor, .major, .hazard]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(finding.item ?? finding.area)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                Spacer(minLength: 0)
                if let before {
                    InkChip(text: "Move-in: \(ConditionReportTemplate.label(for: before.severity))",
                            style: before.severity == finding.severity ? .plain : .gold)
                }
            }

            conditionPicker

            if isLocked {
                if let text = finding.notes, !text.isEmpty {
                    Text(text)
                        .font(DS.Typography.brand(.subheadline, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
            } else {
                HStack(alignment: .center, spacing: DS.Spacing.sm) {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(1...4)
                        .font(DS.Typography.brand(.subheadline, weight: .medium))
                        .onChange(of: notes) { _, value in
                            if value != (finding.notes ?? "") { viewModel.setNotes(value, for: finding.id) }
                        }
                    cameraButton
                }
            }

            if !finding.photos.isEmpty || !(before?.photos.isEmpty ?? true) {
                photos
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inkPanel(radius: 16, lift: finding.severity == .major || finding.severity == .hazard ? .hot : .soft)
        .onAppear { notes = finding.notes ?? "" }
    }

    private var conditionPicker: some View {
        HStack(spacing: 6) {
            ForEach(Self.conditions, id: \.self) { condition in
                let isOn = finding.severity == condition
                Button {
                    feedback?.play(.select(0))
                    viewModel.setSeverity(condition, for: finding.id)
                } label: {
                    Text(ConditionReportTemplate.label(for: condition))
                        .font(DS.Typography.brand(.caption, weight: .bold))
                        .foregroundStyle(isOn ? onColor(condition) : DS.Ink.line)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(isOn ? fill(condition) : DS.Ink.paper))
                        .overlay(Capsule().strokeBorder(DS.Ink.line, lineWidth: isOn ? 2.5 : 1.5))
                }
                .buttonStyle(DSPressStyle(scale: 0.94))
                .disabled(isLocked)
                // Read-only: only the chosen condition stands out.
                .opacity(isLocked && !isOn ? 0.35 : 1)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func fill(_ condition: Domain.Inspection.Finding.Severity) -> Color {
        switch condition {
        case .ok: DS.Colors.accentMint
        case .minor: DS.Ink.gold
        case .major: DS.Colors.brand
        case .hazard, .unknown: DS.Ink.line
        }
    }

    private func onColor(_ condition: Domain.Inspection.Finding.Severity) -> Color {
        switch condition {
        case .ok, .minor: DS.Ink.line
        case .major: DS.Colors.textOnBrand
        case .hazard, .unknown: DS.Ink.paper
        }
    }

    private var cameraButton: some View {
        PhotosPicker(selection: $pick, matching: .images) {
            Image(systemName: "camera.fill")
                .font(DS.Typography.brandFixed(14, weight: .bold))
                .foregroundStyle(DS.Ink.line)
                .frame(width: 38, height: 38)
                .background(Circle().fill(DS.Ink.paper))
                .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2))
        }
        .accessibilityLabel("Add a photo of \(finding.item ?? finding.area)")
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await viewModel.addPhoto(image, to: finding.id)
                }
                pick = nil
            }
        }
    }

    private var photos: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let before, !before.photos.isEmpty {
                    ForEach(before.photos) { photo in
                        ReportPhoto(attachment: photo, viewModel: viewModel, caption: "Move-in")
                    }
                }
                ForEach(finding.photos) { photo in
                    ReportPhoto(attachment: photo, viewModel: viewModel, caption: before == nil ? nil : "Now")
                        .contextMenu {
                            if !isLocked {
                                Button(role: .destructive) {
                                    viewModel.removePhoto(photo, from: finding.id)
                                } label: { Label("Remove photo", systemImage: "trash") }
                            }
                        }
                }
            }
        }
    }
}

/// A stored photo, loaded from its file or signed URL.
private struct ReportPhoto: View {
    let attachment: Domain.Attachment
    let viewModel: ConditionReportViewModel
    var caption: String?

    @State private var url: URL?

    var body: some View {
        VStack(spacing: 2) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                DS.Ink.tone
            }
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 2))
            if let caption {
                Text(caption)
                    .font(DS.Typography.brand(.caption2, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        .task { url = await viewModel.url(for: attachment) }
        .accessibilityLabel(caption.map { "\($0) photo" } ?? "Photo")
    }
}
