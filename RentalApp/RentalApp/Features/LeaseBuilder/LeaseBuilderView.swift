//
//  LeaseBuilderView.swift
//  RentalApp (Purrperty)
//
//  Lease Builder — Ontario's Standard Lease, filled from what Purrperty
//  already knows (tenant, unit, rent, deposit, the organization), checked
//  for void additional terms as you type, previewed as the real government
//  form, and sent for e-signature.
//

import SwiftUI
import Observation
import OSLog

// MARK: - View model

@MainActor
@Observable
final class LeaseBuilderViewModel {

    let tenantID: String
    /// Others who sign as tenants, e.g. co-applicants on an approved
    /// application. Editable in the form like any name.
    let coTenantNames: [String]
    var lease: StandardLease?
    private(set) var leaseID: String?
    private(set) var tenantEmail = ""
    private(set) var loadError: String?
    var previewURL: URL?
    var envelopeDraft: EnvelopeDraft?
    var errorMessage: String?
    private(set) var isRendering = false

    private let tenants: TenantRepositoryProtocol
    private let properties: PropertyRepositoryProtocol
    private let session: AuthSession?

    init(tenantID: String, coTenantNames: [String] = [], container: AppContainer) {
        self.tenantID = tenantID
        self.coTenantNames = coTenantNames
        self.tenants = container.tenants
        self.properties = container.properties
        self.session = container.auth.currentSession
    }

    var issues: [LeaseTermIssue] { LeaseTermsChecker.check(lease?.additionalTerms ?? "") }
    var voidCount: Int { issues.filter { $0.severity == .void }.count }

    func load() async {
        guard lease == nil else { return }
        do {
            let tenant = try await tenants.tenant(id: tenantID)
            let summary = try await tenants.lease(forTenantID: tenantID)
            let property = try? await properties.property(id: summary.propertyID)
            leaseID = summary.leaseID
            tenantEmail = tenant.email
            let organization = session?.organizationName ?? "Your company"
            var unit = Self.address(from: property?.address ?? "")
            unit.unit = summary.unitName.replacingOccurrences(of: "Unit ", with: "").replacingOccurrences(of: "Suite ", with: "")
            lease = StandardLease(
                landlordName: organization,
                tenants: [Self.person(tenant.name)] + coTenantNames.map(Self.person),
                unitAddress: unit,
                noticeAddress: StandardLease.Address(),
                noticeEmails: [session?.email, tenant.email].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "),
                start: summary.start,
                term: summary.end.map { .fixed(ends: $0) } ?? .monthly,
                baseRent: Decimal(summary.rent),
                payableTo: organization,
                rentDeposit: summary.deposit > 0 ? Decimal(summary.deposit) : nil
            )
        } catch {
            AppLog.sync.failure("Lease builder load failed", error: error)
            loadError = (error as? AppError)?.errorDescription ?? "The lease details couldn't be loaded."
        }
    }

    /// "863 College St, Toronto · Little Italy" → number, street, city.
    static func address(from text: String) -> StandardLease.Address {
        var address = StandardLease.Address()
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if let street = parts.first {
            let words = street.split(separator: " ", maxSplits: 1).map(String.init)
            if words.count == 2, words[0].first?.isNumber == true {
                address.streetNumber = words[0]
                address.streetName = words[1]
            } else {
                address.streetName = street
            }
        }
        if parts.count > 1 {
            address.city = parts[1].components(separatedBy: " · ").first ?? "Toronto"
        }
        return address
    }

    static func person(_ name: String) -> StandardLease.Person {
        let words = name.split(separator: " ").map(String.init)
        guard words.count > 1 else { return .init(firstName: "", lastName: name) }
        return .init(firstName: words.dropLast().joined(separator: " "), lastName: words.last ?? "")
    }

    // MARK: Output

    func preview() async {
        guard let pdf = await render() else { return }
        let url = FileManager.default.temporaryDirectory.appending(path: "Standard Lease (draft).pdf")
        do {
            try pdf.write(to: url, options: .atomic)
            previewURL = url
        } catch {
            errorMessage = "The preview couldn't be made."
        }
    }

    /// Fills the form and opens the send sheet, with the tenant and you as
    /// signers, tenant first.
    func prepareToSend() async {
        guard let lease, let pdf = await render() else { return }
        var signers = lease.tenants.enumerated().map { index, person in
            SignerDraft(name: person.fullName, email: index == 0 ? tenantEmail : "", role: .tenant,
                        tenantID: index == 0 ? tenantID : nil)
        }
        if let session {
            signers.append(SignerDraft(name: session.fullName, email: session.email, role: .landlord, userID: session.userID))
        }
        envelopeDraft = EnvelopeDraft(
            title: "Lease · \(lease.unitAddress.unit.isEmpty ? "" : "Unit \(lease.unitAddress.unit), ")\(lease.unitAddress.streetNumber) \(lease.unitAddress.streetName)",
            message: "Here's your lease on Ontario's Standard Form. Please read it all; sign when you're ready, or decline and tell me what to change.",
            pdf: pdf,
            signers: signers,
            subjectKind: "lease",
            subjectID: leaseID.map(SignerIdentity.uuid(for:))
        )
    }

    private func render() async -> Data? {
        guard let lease else { return nil }
        if let problem = lease.problems.first {
            errorMessage = problem
            return nil
        }
        isRendering = true
        defer { isRendering = false }
        // Rendering 14 pages takes a moment; keep the UI responsive.
        await Task.yield()
        guard let pdf = StandardLeaseForm.render(lease) else {
            errorMessage = "The lease form couldn't be filled."
            return nil
        }
        return pdf
    }
}

// MARK: - View

struct LeaseBuilderView: View {

    @State private var viewModel: LeaseBuilderViewModel
    @Environment(\.container) private var container
    @Environment(\.dismiss) private var dismiss
    let onSent: () -> Void

    init(tenantID: String, coTenantNames: [String] = [], container: AppContainer, onSent: @escaping () -> Void = {}) {
        _viewModel = State(initialValue: LeaseBuilderViewModel(tenantID: tenantID, coTenantNames: coTenantNames, container: container))
        self.onSent = onSent
    }

    var body: some View {
        NavigationStack {
            Group {
                if let error = viewModel.loadError {
                    DSEmptyState(icon: "doc.text", title: "Can't build this lease", message: error, mood: .error)
                } else if viewModel.lease != nil {
                    form
                } else {
                    DSListSkeleton(rows: 6).padding(DS.Spacing.lg)
                }
            }
            .background(DS.Colors.background)
            .navigationTitle("Ontario Standard Lease")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { Task { await viewModel.preview() } } label: { Image(systemName: "eye") }
                        .accessibilityLabel("Preview the form")
                        .disabled(viewModel.isRendering)
                }
            }
            .sheet(isPresented: Binding(get: { viewModel.previewURL != nil },
                                        set: { if !$0 { viewModel.previewURL = nil } })) {
                if let url = viewModel.previewURL { PDFPreviewSheet(url: url, title: "Standard Lease (draft)") }
            }
            .sheet(isPresented: Binding(get: { viewModel.envelopeDraft != nil },
                                        set: { if !$0 { viewModel.envelopeDraft = nil } })) {
                if let draft = viewModel.envelopeDraft {
                    NewEnvelopeView(container: container, prefill: draft) { _ in
                        onSent()
                        dismiss()
                    }
                }
            }
            .alert("Check the lease", isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .task { await viewModel.load() }
        }
    }

    // MARK: Form

    @ViewBuilder
    private var form: some View {
        if let binding = Binding($viewModel.lease) {
            Form {
                Section {
                    HStack(alignment: .center, spacing: DS.Spacing.md) {
                        PurrMascot(mood: .aiLeaseSummary, size: 64)
                        Text("This fills in Ontario's official Standard Lease (Form 2229E). Check each section, then send it to sign.")
                            .font(DS.Typography.brand(.subheadline, weight: .medium))
                            .foregroundStyle(DS.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .listRowBackground(Color.clear)
                }

                Section("1 · Parties") {
                    TextField("Landlord's legal name", text: binding.landlordName)
                    ForEach(binding.tenants) { $person in
                        HStack {
                            TextField("First name", text: $person.firstName)
                            TextField("Last name", text: $person.lastName)
                        }
                    }
                    if binding.wrappedValue.tenants.count < 4 {
                        Button("Add a tenant", systemImage: "person.badge.plus") {
                            binding.wrappedValue.tenants.append(.init(firstName: "", lastName: ""))
                        }
                    }
                }
                .inkFormRows()

                Section("2 · Rental unit") {
                    addressFields(binding.unitAddress)
                    TextField("Parking spaces (e.g. 1 outdoor, spot 12)", text: binding.parking)
                    Toggle("It's a condo unit", isOn: binding.isCondo)
                }
                .inkFormRows()

                Section {
                    addressFields(binding.noticeAddress)
                    Toggle("Notices by email", isOn: binding.emailNotices)
                    if binding.wrappedValue.emailNotices {
                        TextField("Email addresses", text: binding.noticeEmails)
                            .keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    }
                    TextField("Emergency contact (optional)", text: binding.emergencyContact)
                } header: {
                    Text("3 · Where the landlord gets notices")
                }
                .inkFormRows()

                Section("4 · Term") {
                    DatePicker("Starts", selection: binding.start, displayedComponents: .date)
                    Picker("Length", selection: Binding(
                        get: { if case .fixed = binding.wrappedValue.term { true } else { false } },
                        set: { binding.wrappedValue.term = $0 ? .fixed(ends: Calendar.current.date(byAdding: .year, value: 1, to: binding.wrappedValue.start)?.addingTimeInterval(-86_400) ?? .now) : .monthly }
                    )) {
                        Text("Fixed term").tag(true)
                        Text("Monthly").tag(false)
                    }
                    if case .fixed(let end) = binding.wrappedValue.term {
                        DatePicker("Ends", selection: Binding(get: { end }, set: { binding.wrappedValue.term = .fixed(ends: $0) }),
                                   displayedComponents: .date)
                    }
                }
                .inkFormRows()

                Section {
                    moneyField("Base rent", binding.baseRent)
                    moneyField("Parking", binding.parkingCharge)
                    LabeledContent("Total (lawful rent)") {
                        Text(binding.wrappedValue.totalRent, format: .currency(code: "CAD")).bold()
                    }
                    TextField("Rent is payable to", text: binding.payableTo)
                    TextField("Ways to pay", text: binding.paymentMethods, axis: .vertical)
                    moneyField("NSF charge (max $20)", binding.nsfCharge)
                } header: {
                    Text("5 · Rent")
                } footer: {
                    Text("Due on the \(binding.wrappedValue.rentDay) day of each month. Ontario doesn't allow late fees.")
                }
                .inkFormRows()

                Section("6 · Services and utilities") {
                    Toggle("Gas", isOn: binding.gas)
                    Toggle("Air conditioning", isOn: binding.airConditioning)
                    Toggle("Extra storage", isOn: binding.storage)
                    Picker("On-site laundry", selection: binding.laundry) {
                        ForEach(StandardLease.UsageCharge.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Guest parking", selection: binding.guestParking) {
                        ForEach(StandardLease.UsageCharge.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Electricity", selection: binding.electricity) { payerOptions }
                    Picker("Heat", selection: binding.heat) { payerOptions }
                    Picker("Water", selection: binding.water) { payerOptions }
                    TextField("Utility details (e.g. tenant sets up Toronto Hydro)", text: binding.utilityDetails, axis: .vertical)
                }
                .inkFormRows()

                Section {
                    Toggle("Rent deposit", isOn: Binding(
                        get: { binding.wrappedValue.rentDeposit != nil },
                        set: { binding.wrappedValue.rentDeposit = $0 ? binding.wrappedValue.baseRent : nil }))
                    if binding.wrappedValue.rentDeposit != nil {
                        moneyField("Amount (last month's rent)", Binding(
                            get: { binding.wrappedValue.rentDeposit ?? 0 },
                            set: { binding.wrappedValue.rentDeposit = $0 }))
                    }
                    Toggle("Refundable key deposit", isOn: Binding(
                        get: { binding.wrappedValue.keyDeposit != nil },
                        set: { binding.wrappedValue.keyDeposit = $0 ? 50 : nil }))
                    if binding.wrappedValue.keyDeposit != nil {
                        moneyField("Key deposit", Binding(get: { binding.wrappedValue.keyDeposit ?? 0 },
                                                          set: { binding.wrappedValue.keyDeposit = $0 }))
                        TextField("Keys, fobs, cards", text: binding.keyDepositDescription)
                    }
                    TextField("Rent discount (optional)", text: binding.discount)
                    TextField("Smoking rules (optional)", text: binding.smokingRules, axis: .vertical)
                    Toggle("Tenant must have liability insurance", isOn: binding.insuranceRequired)
                } header: {
                    Text("7–11 · Deposits, smoking, insurance")
                } footer: {
                    Text("Only a rent deposit (up to one month) and a refundable key deposit are allowed. No damage or pet deposits.")
                }
                .inkFormRows()

                Section {
                    TextField("Anything else both sides agree to", text: binding.additionalTerms, axis: .vertical)
                        .lineLimit(3...12)
                    ForEach(viewModel.issues) { issue in
                        TermIssueRow(issue: issue)
                    }
                } header: {
                    Text("15 · Additional terms")
                } footer: {
                    if viewModel.issues.isEmpty {
                        Text("Purr checks these against the Residential Tenancies Act as you type. It's a helper, not legal advice.")
                    } else {
                        Text("Void terms don't bind the tenant, and showing them one can mislead them. Remove or reword them before sending.")
                    }
                }
                .inkFormRows()

                Section {
                    DSButton(title: viewModel.voidCount > 0 ? "Send anyway" : "Send to sign", icon: "signature",
                             variant: viewModel.voidCount > 0 ? .secondary : .primary, isFullWidth: true,
                             isLoading: viewModel.isRendering) {
                        Task { await viewModel.prepareToSend() }
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .inkList()
            .scrollDismissesKeyboard(.interactively)
        }
    }

    @ViewBuilder
    private var payerOptions: some View {
        ForEach(StandardLease.Payer.allCases) { Text($0.title).tag($0) }
    }

    @ViewBuilder
    private func addressFields(_ address: Binding<StandardLease.Address>) -> some View {
        HStack {
            TextField("Unit", text: address.unit).frame(maxWidth: 70)
            TextField("No.", text: address.streetNumber).frame(maxWidth: 70)
            TextField("Street", text: address.streetName)
        }
        HStack {
            TextField("City", text: address.city)
            TextField("Prov.", text: address.province).frame(maxWidth: 60)
            TextField("Postal code", text: address.postalCode).frame(maxWidth: 110)
                .textInputAutocapitalization(.characters)
        }
    }

    private func moneyField(_ title: String, _ value: Binding<Decimal>) -> some View {
        LabeledContent(title) {
            TextField("0", value: value, format: .number.precision(.fractionLength(0...2)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// One flagged term, with the law behind it.
private struct TermIssueRow: View {
    let issue: LeaseTermIssue

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: issue.severity == .void ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(issue.severity == .void ? DS.Colors.brandInk : DS.Colors.accentGoldInk)
                Text(issue.title).font(DS.Typography.brand(.headline, weight: .bold))
                Spacer(minLength: 0)
                InkChip(text: issue.severity == .void ? "Void" : "Check", style: issue.severity == .void ? .hot : .gold)
            }
            Text("“\(issue.matched)”")
                .font(DS.Typography.brand(.caption, weight: .semibold))
                .foregroundStyle(DS.Colors.textSecondary)
            Text(issue.explanation)
                .font(DS.Typography.brand(.subheadline, weight: .medium))
            Text(issue.citation)
                .font(DS.Typography.brand(.caption, weight: .bold))
                .foregroundStyle(DS.Colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}
