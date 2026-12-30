//
//  InsuranceViews.swift
//  RentalApp (Purrperty)
//
//  Insurance — The landlord's list of who's covered (what needs them
//  first), each lease's requirement, and checking proof; the tenant's
//  section to hand in proof or get a quote from the partner.
//

import SwiftUI
import Observation
import PhotosUI
import QuickLook
import UniformTypeIdentifiers

// MARK: - Landlord

@MainActor
@Observable
final class InsuranceComplianceViewModel {
    private(set) var rows: [InsuranceComplianceRow] = []
    private(set) var isLoaded = false
    var filter: Filter = .needsYou
    var previewURL: URL?
    var errorMessage: String?
    private let repository: InsuranceRepositoryProtocol

    enum Filter: String, CaseIterable, Identifiable {
        case needsYou = "Needs you", all = "All"
        var id: String { rawValue }
    }

    init(container: AppContainer) {
        repository = container.lifecycle.insurance
    }

    var visible: [InsuranceComplianceRow] {
        rows.filter { filter == .all || $0.state.needsAttention }
            .sorted { ($0.state.rank, $0.tenantName) < ($1.state.rank, $1.tenantName) }
    }

    func count(_ state: InsuranceState) -> Int { rows.filter { $0.state == state }.count }

    var coveredShare: Double {
        let required = rows.filter(\.required)
        guard !required.isEmpty else { return 1 }
        return Double(required.filter { $0.state == .ok || $0.state == .expiring }.count) / Double(required.count)
    }

    func load() async {
        do { rows = try await repository.compliance() } catch { errorMessage = message(error) }
        isLoaded = true
    }

    func setRequirement(_ row: InsuranceComplianceRow, required: Bool, minLiability: Decimal?) async {
        do { try await repository.setRequirement(leaseID: row.leaseID, required: required, minLiability: minLiability); await load() }
        catch { errorMessage = message(error) }
    }

    func review(_ policy: Domain.TenantInsurancePolicy, accept: Bool, note: String?) async -> Bool {
        do { try await repository.review(policyID: policy.id, accept: accept, note: note); await load(); return true }
        catch { errorMessage = message(error); return false }
    }

    func preview(_ policy: Domain.TenantInsurancePolicy) async {
        do { previewURL = try await repository.file(for: policy) } catch { errorMessage = message(error) }
    }

    private func message(_ error: Error) -> String {
        (error as? AppError)?.errorDescription ?? "That didn't work. Try again."
    }
}

struct InsuranceComplianceView: View {
    @State private var viewModel: InsuranceComplianceViewModel
    @State private var selected: InsuranceComplianceRow?

    init(container: AppContainer) {
        _viewModel = State(initialValue: InsuranceComplianceViewModel(container: container))
    }

    var body: some View {
        List {
            Section {
                summary
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section {
                Picker("Show", selection: $viewModel.filter) {
                    ForEach(InsuranceComplianceViewModel.Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if viewModel.isLoaded && viewModel.visible.isEmpty {
                    DSEmptyState(icon: "checkmark.shield", title: "All covered",
                                 message: "Nothing needs you. Tenants get reminders before their insurance ends.", mood: .allCaughtUp)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                ForEach(viewModel.visible) { row in
                    Button { selected = row } label: { InsuranceRowView(row: row) }
                        .buttonStyle(.plain)
                        .inkRow(lift: row.state.needsAttention && row.state != .expiring ? .hot : .soft)
                }
            }

            if let url = InsurancePartners.landlordQuoteURL {
                Section {
                    Link(destination: url) { Label("Get a landlord insurance quote", systemImage: "arrow.up.right.square") }
                }
                .inkFormRows()
            }
        }
        .inkList()
        .listStyle(.plain)
        .navigationTitle("Tenant insurance")
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .overlay { if !viewModel.isLoaded { ProgressView() } }
        .sheet(item: $selected) { row in
            NavigationStack { InsuranceLeaseView(row: row, viewModel: viewModel) }
                .tint(DS.Colors.brand)
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil && selected == nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Covered").font(DS.Typography.brand(.subheadline, weight: .semibold)).foregroundStyle(DS.Colors.textSecondary)
                    Text(viewModel.coveredShare.formatted(.percent.precision(.fractionLength(0))))
                        .font(DS.Typography.brand(.largeTitle, weight: .bold))
                    Text("of leases that require it").font(.caption).foregroundStyle(DS.Colors.textSecondary)
                }
                Spacer()
                PurrMascot(mood: .security, size: 84)
            }
            HStack(spacing: 6) {
                InkChip(text: "\(viewModel.count(.submitted)) to check", symbol: "doc.badge.clock", style: viewModel.count(.submitted) > 0 ? .hot : .plain)
                InkChip(text: "\(viewModel.count(.missing) + viewModel.count(.expired)) missing", symbol: "exclamationmark.shield",
                        style: viewModel.count(.missing) + viewModel.count(.expired) > 0 ? .hot : .plain)
                InkChip(text: "\(viewModel.count(.expiring)) ending", symbol: "clock", style: .gold)
            }
        }
        .padding(16)
        .inkPanel(radius: 22, lift: .ink)
    }
}

private struct InsuranceRowView: View {
    let row: InsuranceComplianceRow

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: row.state.symbol)
                .font(.title3)
                .foregroundStyle(row.state == .ok ? DS.Colors.success : row.state.needsAttention ? DS.Colors.brandInk : DS.Colors.textSecondary)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.tenantName).font(DS.Typography.brand(.headline, weight: .bold))
                Text("\(row.unitLabel) · \(row.propertyName)").font(.subheadline).foregroundStyle(DS.Colors.textSecondary).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(DS.Colors.textSecondary)
            }
            Spacer(minLength: 8)
            InkChip(text: row.state.title, style: row.state == .ok ? .mint : row.state == .expiring ? .gold : row.state.needsAttention ? .hot : .plain)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(DS.Colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        guard let policy = row.policy else { return row.required ? "No proof yet" : "Not required by the lease" }
        let verb = policy.isExpired() ? "Ended" : "Ends"
        return "\(policy.insurer) · \(verb) \(policy.expiresOn.formatted(.dateTime.month(.abbreviated).day().year()))"
    }
}

/// One lease: its requirement, the latest proof, accept or ask again.
private struct InsuranceLeaseView: View {
    let row: InsuranceComplianceRow
    @Bindable var viewModel: InsuranceComplianceViewModel
    @State private var required: Bool
    @State private var minLiability: Decimal?
    @State private var askingAgain = false
    @State private var note = ""
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    init(row: InsuranceComplianceRow, viewModel: InsuranceComplianceViewModel) {
        self.row = row
        self.viewModel = viewModel
        _required = State(initialValue: row.required)
        _minLiability = State(initialValue: row.minLiability)
    }

    var body: some View {
        Form {
            Section {
                Toggle("Lease requires tenant insurance", isOn: $required)
                if required {
                    Picker("Minimum liability", selection: $minLiability) {
                        Text("Any amount").tag(Decimal?.none)
                        ForEach(InsurancePartners.liabilityChoices, id: \.self) { amount in
                            Text(amount.formatted(.currency(code: "CAD").precision(.fractionLength(0)))).tag(Decimal?.some(amount))
                        }
                    }
                }
            } header: {
                Text("\(row.tenantName) · \(row.unitLabel)")
            } footer: {
                Text("Ontario's standard lease (section 11) lets a lease require tenant liability insurance. Tenants get reminders before it ends.")
            }
            .inkFormRows()

            if let policy = row.policy {
                Section("Latest proof") {
                    LabeledContent("Insurer", value: policy.insurer)
                    if let number = policy.policyNumber { LabeledContent("Policy number", value: number) }
                    if let liability = policy.liabilityAmount {
                        LabeledContent("Liability", value: liability.formatted(.currency(code: "CAD").precision(.fractionLength(0))))
                    }
                    LabeledContent(policy.isExpired() ? "Ended" : "Ends", value: policy.expiresOn.formatted(date: .long, time: .omitted))
                    LabeledContent("Status", value: row.state.title)
                    if let note = policy.reviewNote, policy.status == .rejected { LabeledContent("You asked", value: note) }
                    if let short = shortfall(policy) {
                        Label(short, systemImage: "exclamationmark.triangle").foregroundStyle(DS.Colors.brandInk)
                    }
                    Button("View proof", systemImage: "doc.text.magnifyingglass") { Task { await viewModel.preview(policy) } }
                }
                .inkFormRows()

                if policy.status == .submitted {
                    Section {
                        Button {
                            Task { isWorking = true; if await viewModel.review(policy, accept: true, note: nil) { dismiss() }; isWorking = false }
                        } label: {
                            Label("Accept", systemImage: "checkmark.shield").font(DS.Typography.brand(.headline, weight: .bold))
                        }
                        Button("Ask again", systemImage: "arrow.uturn.backward") { askingAgain = true }
                    }
                    .disabled(isWorking)
                    .inkFormRows()
                }
            } else {
                Section {
                    PurrNote(mood: .documentsEmpty, text: "No proof yet. \(row.tenantName.components(separatedBy: " ").first ?? "Your tenant") can add it in their portal.")
                }
                .inkFormRows()
            }
        }
        .inkList()
        .navigationTitle("Insurance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Task {
                        isWorking = true
                        await viewModel.setRequirement(row, required: required, minLiability: minLiability)
                        isWorking = false
                        if viewModel.errorMessage == nil { dismiss() }
                    }
                }
                .disabled(isWorking || (required == row.required && minLiability == row.minLiability))
            }
        }
        .quickLookPreview($viewModel.previewURL)
        .alert("What's missing?", isPresented: $askingAgain) {
            TextField("e.g. The policy doesn't list this address", text: $note)
            Button("Send") {
                guard let policy = row.policy else { return }
                Task { if await viewModel.review(policy, accept: false, note: note) { dismiss() } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The tenant sees this and can send it again.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }

    private func shortfall(_ policy: Domain.TenantInsurancePolicy) -> String? {
        guard row.required, let minimum = row.minLiability, let amount = policy.liabilityAmount, amount < minimum else { return nil }
        return "Below the lease's \(minimum.formatted(.currency(code: "CAD").precision(.fractionLength(0)))) minimum"
    }
}

// MARK: - Tenant

@MainActor
@Observable
final class TenantInsuranceViewModel {
    private(set) var status: TenantInsuranceStatus?
    private(set) var isWorking = false
    var isAdding = false
    var draft = TenantInsuranceDraft()
    var previewURL: URL?
    var errorMessage: String?
    private let repository: InsuranceRepositoryProtocol

    init(container: AppContainer) {
        repository = container.lifecycle.insurance
    }

    func load() async {
        status = try? await repository.myStatus()
    }

    func startAdding() {
        draft = TenantInsuranceDraft()
        if let minimum = status?.minLiability { draft.liability = minimum }
        isAdding = true
    }

    func submit() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await repository.submit(draft)
            isAdding = false
            status = try await repository.myStatus()
        } catch { errorMessage = (error as? AppError)?.errorDescription ?? "That didn't send. Try again." }
    }

    func preview() async {
        guard let policy = status?.policy else { return }
        previewURL = try? await repository.file(for: policy)
    }
}

/// Hand in proof: the document first, then who insures you and until when.
struct TenantInsuranceFormView: View {
    @Bindable var viewModel: TenantInsuranceViewModel
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var isOtherInsurer = false

    /// Ones Ontario tenants often have; any insurer works.
    private static let insurers = ["APOLLO", "Square One", "Sonnet", "TD Insurance", "Intact"]

    var body: some View {
        // Read here; PhotosPicker's label closure isn't on the main actor.
        let hasPhoto = viewModel.draft.file != nil && viewModel.draft.contentType == "image/jpeg"
        let hasPDF = viewModel.draft.file != nil && !hasPhoto

        PurrSheet(title: "Your insurance", mood: .rainyDay, line: line, actionTitle: "Send It",
                  canSubmit: viewModel.draft.isReady, isWorking: viewModel.isWorking,
                  action: { Task { await viewModel.submit() } }) {
            VStack(alignment: .leading, spacing: 10) {
                InkLabel(text: "Your proof", info: "The page of your policy that shows your name, address and dates. Only you and your landlord can see it.")
                HStack(spacing: 16) {
                    PhotosPicker(selection: $photo, matching: .images) {
                        InkTileFace(symbol: hasPhoto ? "checkmark" : "camera.fill", accent: hasPhoto ? .mint : .sky, title: hasPhoto ? "Photo added" : "Photo")
                    }
                    InkTile(symbol: hasPDF ? "checkmark" : "doc.fill", accent: hasPDF ? .mint : .gold,
                            title: hasPDF ? "PDF added" : "PDF", detail: hasPDF ? viewModel.draft.fileName : nil) { importing = true }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                InkLabel(text: "Who with?")
                LazyVGrid(columns: Self.pair, spacing: 12) {
                    ForEach(Self.insurers, id: \.self) { name in
                        InkPick(title: name, isOn: !isOtherInsurer && viewModel.draft.insurer == name) {
                            isOtherInsurer = false
                            viewModel.draft.insurer = name
                        }
                    }
                    InkPick(title: "Someone else", isOn: isOtherInsurer) {
                        isOtherInsurer = true
                        viewModel.draft.insurer = ""
                    }
                }
                if isOtherInsurer {
                    InkField(label: "Their name") {
                        TextField("Insurer", text: $viewModel.draft.insurer).textContentType(.organizationName)
                    }
                }
            }
            HStack(spacing: 14) {
                InkField(label: "Starts") {
                    DatePicker("Starts", selection: $viewModel.draft.startsOn, displayedComponents: .date).labelsHidden()
                }
                InkField(label: "Ends") {
                    DatePicker("Ends", selection: $viewModel.draft.expiresOn, in: Date.now..., displayedComponents: .date).labelsHidden()
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                InkLabel(text: "Personal liability", info: liabilityHelp)
                HStack(spacing: 12) {
                    ForEach(liabilityChoices, id: \.self) { amount in
                        InkPick(title: short(amount), isOn: viewModel.draft.liability == amount) { viewModel.draft.liability = amount }
                    }
                    InkPick(title: "Not sure", isOn: viewModel.draft.liability == nil) { viewModel.draft.liability = nil }
                }
            }
            InkField(label: "Policy number", help: "Optional. It's near the top of your policy.") {
                TextField("Policy number", text: $viewModel.draft.policyNumber, prompt: Text("Optional")).textInputAutocapitalization(.characters)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), data.count <= 10_000_000 else {
                viewModel.errorMessage = "That file is too big (10 MB at most)."
                return
            }
            viewModel.draft.file = data
            viewModel.draft.fileName = url.lastPathComponent
            viewModel.draft.contentType = "application/pdf"
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.8) else { return }
                viewModel.draft.file = jpeg
                viewModel.draft.fileName = "Photo"
                viewModel.draft.contentType = "image/jpeg"
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }

    private static let pair = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    /// What the landlord said last time matters more than a hello.
    private var line: String {
        if viewModel.status?.state == .rejected, let note = viewModel.status?.policy?.reviewNote { return "Your landlord said: \(note)" }
        return "Snap your policy and I'll keep it dry!"
    }

    private var liabilityChoices: [Decimal] {
        var choices = InsurancePartners.liabilityChoices
        if let minimum = viewModel.status?.minLiability, !choices.contains(minimum) { choices.insert(minimum, at: 0) }
        return choices
    }

    private var liabilityHelp: String {
        let what = "What your policy pays if you're responsible for damage or someone getting hurt."
        guard viewModel.status?.required == true, let minimum = viewModel.status?.minLiability else { return what }
        return "\(what) Your lease asks for at least \(short(minimum))."
    }

    /// "$1 million": short enough for a button, and how people say it.
    private func short(_ amount: Decimal) -> String {
        let millions = amount / 1_000_000
        return millions >= 1 ? "$\(millions.formatted()) million" : amount.formatted(.currency(code: "CAD").precision(.fractionLength(0)))
    }
}
