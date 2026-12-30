//
//  VendorWorkViews.swift
//  RentalApp (Purrperty)
//
//  Maintenance — Working with vendors: the directory (add a vendor, invite
//  them to the vendor portal with a one-time code), quotes on a request
//  (the vendor sends one; an owner or manager approves or declines), and
//  the vendor's quote form.
//

import SwiftUI
import Observation

// MARK: - Directory

@MainActor
@Observable
final class VendorDirectoryViewModel {
    private(set) var vendors: [Vendor] = []
    private(set) var isLoaded = false
    var errorMessage: String?
    private let maintenance: MaintenanceRepositoryProtocol
    let work: VendorWorkRepositoryProtocol

    init(container: AppContainer) {
        maintenance = container.maintenance
        work = container.lifecycle.vendorWork
    }

    func load() async {
        do { vendors = try await maintenance.vendors().sorted { $0.company < $1.company } }
        catch { errorMessage = (error as? AppError)?.errorDescription ?? "Couldn't load vendors." }
        isLoaded = true
    }

    func add(_ draft: VendorDraft) async -> Bool {
        do { _ = try await work.addVendor(draft); await load(); return true }
        catch { errorMessage = (error as? AppError)?.errorDescription ?? "That didn't save."; return false }
    }
}

struct VendorDirectoryView: View {
    @State private var viewModel: VendorDirectoryViewModel
    @State private var adding = false
    @State private var selected: Vendor?

    init(container: AppContainer) {
        _viewModel = State(initialValue: VendorDirectoryViewModel(container: container))
    }

    var body: some View {
        List {
            if viewModel.isLoaded && viewModel.vendors.isEmpty {
                DSEmptyState(icon: "wrench.and.screwdriver", title: "No vendors yet",
                             message: "Add the plumbers, electricians and handypeople you call.", mood: .builder)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            ForEach(viewModel.vendors) { vendor in
                Button { selected = vendor } label: { VendorRow(vendor: vendor) }
                    .buttonStyle(.plain)
                    .inkRow()
            }
        }
        .inkList()
        .listStyle(.plain)
        .navigationTitle("Vendors")
        .toolbar {
            InkToolbarItem {
                InkIconButton(symbol: "plus", label: "Add vendor", isHot: true, size: 38) { adding = true }
            }
        }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .sheet(isPresented: $adding) {
            NavigationStack { AddVendorView(viewModel: viewModel) }.tint(DS.Colors.brand)
        }
        .sheet(item: $selected) { vendor in
            NavigationStack { VendorInviteView(vendor: vendor, work: viewModel.work) }.tint(DS.Colors.brand)
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil && !adding }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }
}

private struct VendorRow: View {
    let vendor: Vendor

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: vendor.specialty.icon)
                .font(.title3)
                .foregroundStyle(vendor.specialty.accent.ink)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(vendor.company).font(DS.Typography.brand(.headline, weight: .bold))
                Text("\(vendor.name) · \(vendor.specialty.rawValue)").font(.subheadline).foregroundStyle(DS.Colors.textSecondary)
            }
            Spacer(minLength: 8)
            if vendor.completedJobs > 0 {
                InkChip(text: "\(vendor.rating.formatted(.number.precision(.fractionLength(1)))) ★", style: .gold)
            } else {
                InkChip(text: "New", style: .mint)
            }
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(DS.Colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AddVendorView: View {
    @Bindable var viewModel: VendorDirectoryViewModel
    @State private var draft = VendorDraft()
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section("Company") {
                TextField("Company name", text: $draft.company).textContentType(.organizationName)
                TextField("Contact name", text: $draft.contactName).textContentType(.name)
                Picker("Trade", selection: $draft.trade) {
                    ForEach(TicketCategory.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Toggle("Takes emergency calls", isOn: $draft.handlesEmergencies)
            }
            .inkFormRows()
            Section {
                TextField("Email", text: $draft.email).textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Phone", text: $draft.phone).textContentType(.telephoneNumber).keyboardType(.phonePad)
            } header: {
                Text("Contact")
            } footer: {
                Text("Once added, you can assign them to repairs and invite them to the vendor portal.")
            }
            .inkFormRows()
        }
        .inkList()
        .navigationTitle("New vendor")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    Task { saving = true; if await viewModel.add(draft) { dismiss() }; saving = false }
                }
                .disabled(draft.problem != nil || saving)
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }
}

/// A vendor's card: a one-time code for the vendor portal, ready to send.
private struct VendorInviteView: View {
    let vendor: Vendor
    let work: VendorWorkRepositoryProtocol
    @State private var code: String?
    @State private var working = false
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                LabeledContent("Contact", value: vendor.name)
                LabeledContent("Trade", value: vendor.specialty.rawValue)
                if vendor.completedJobs > 0 {
                    LabeledContent("Jobs done", value: vendor.completedJobs.formatted())
                    LabeledContent("Usually responds", value: vendor.responseTime)
                }
            } header: {
                Text(vendor.company)
            }
            .inkFormRows()

            Section {
                if let code {
                    VStack(alignment: .center, spacing: 8) {
                        Text(code.chunked)
                            .font(DS.Typography.brandFixed(34, weight: .bold))
                            .monospaced()
                            .textSelection(.enabled)
                            .accessibilityLabel("Code \(code.map(String.init).joined(separator: " "))")
                        Text("Works once, for 14 days.").font(.caption).foregroundStyle(DS.Colors.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    ShareLink(item: message(code)) { Label("Send the code", systemImage: "square.and.arrow.up") }
                } else {
                    Button {
                        Task { await makeCode() }
                    } label: {
                        Label("Invite to the vendor portal", systemImage: "person.badge.plus")
                            .font(DS.Typography.brand(.headline, weight: .bold))
                    }
                    .disabled(working)
                }
            } header: {
                Text("Vendor portal")
            } footer: {
                Text("In the portal they see the jobs you send them, book visits, send quotes and mark work done. They sign in to Purrperty as a vendor and enter the code.")
            }
            .inkFormRows()
        }
        .inkList()
        .navigationTitle("Vendor")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .alert("Something went wrong", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(errorMessage ?? "") }
    }

    private func makeCode() async {
        working = true
        defer { working = false }
        do { code = try await work.inviteCode(vendorID: vendor.id) }
        catch { errorMessage = (error as? AppError)?.errorDescription ?? "Couldn't make a code." }
    }

    private func message(_ code: String) -> String {
        "Hi \(vendor.name), I'd like to send you jobs through Purrperty. Get the Purrperty app, sign in as a vendor and enter this code: \(code.chunked)"
    }
}

private extension String {
    /// "ABCD EFGH": easier to read aloud.
    var chunked: String {
        count == 8 ? "\(prefix(4)) \(suffix(4))" : self
    }
}

// MARK: - Quotes on a request

@MainActor
@Observable
final class RepairQuotesViewModel {
    private(set) var quotes: [Domain.RepairQuote] = []
    var errorMessage: String?
    private let work: VendorWorkRepositoryProtocol
    let requestID: String

    init(requestID: String, container: AppContainer) {
        self.requestID = requestID
        work = container.lifecycle.vendorWork
    }

    func load() async {
        quotes = (try? await work.quotes(requestID: requestID)) ?? []
    }

    func decide(_ quote: Domain.RepairQuote, approve: Bool, note: String?) async {
        do { try await work.decide(quoteID: quote.id, approve: approve, note: note); await load() }
        catch { errorMessage = (error as? AppError)?.errorDescription ?? "That didn't save." }
    }

    func submit(amount: Decimal, details: String) async -> Bool {
        do { try await work.submitQuote(requestID: requestID, amount: amount, details: details); await load(); return true }
        catch { errorMessage = (error as? AppError)?.errorDescription ?? "That didn't send."; return false }
    }
}

/// The staff's view of a request's quotes, as a card. Nothing shows until
/// a vendor has quoted.
struct RepairQuotesCard: View {
    @State private var viewModel: RepairQuotesViewModel
    @State private var declining: Domain.RepairQuote?
    @State private var note = ""

    init(requestID: String, container: AppContainer) {
        _viewModel = State(initialValue: RepairQuotesViewModel(requestID: requestID, container: container))
    }

    var body: some View {
        VStack(spacing: 0) {
            if !viewModel.quotes.isEmpty {
                DSCard(style: .raised) {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        Text("Quotes").dsOverline()
                        ForEach(viewModel.quotes) { quote in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(quote.amount.formatted(.currency(code: "CAD")))
                                        .font(DS.Typography.brand(.title3, weight: .bold))
                                    Spacer()
                                    InkChip(text: quote.status.title,
                                            style: quote.status == .approved ? .mint : quote.status == .pending ? .hot : .plain)
                                }
                                if let name = quote.vendorName { Text(name).font(.subheadline.bold()) }
                                if let details = quote.details { Text(details).font(.subheadline).foregroundStyle(DS.Colors.textSecondary) }
                                if let note = quote.decisionNote { Text("You said: \(note)").font(.caption).foregroundStyle(DS.Colors.textSecondary) }
                                if quote.status == .pending {
                                    HStack {
                                        Button("Approve", systemImage: "checkmark") { Task { await viewModel.decide(quote, approve: true, note: nil) } }
                                            .buttonStyle(.borderedProminent).tint(DS.Colors.brand)
                                        Button("Decline") { declining = quote }
                                            .buttonStyle(.bordered)
                                    }
                                }
                            }
                        }
                        Text("An approved quote becomes the job's estimate. The vendor's final cost goes into your expenses when the job is done.")
                            .font(.caption).foregroundStyle(DS.Colors.textSecondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .task { await viewModel.load() }
        .alert("Decline this quote?", isPresented: Binding(get: { declining != nil }, set: { if !$0 { declining = nil } })) {
            TextField("Reason (optional)", text: $note)
            Button("Decline", role: .destructive) {
                if let quote = declining { Task { await viewModel.decide(quote, approve: false, note: note); note = "" } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The vendor sees your reason and can quote again.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }
}

// MARK: - Vendor: quote

/// The vendor's quotes on their job, and a way to send one.
struct VendorQuoteCard: View {
    @Bindable var viewModel: RepairQuotesViewModel
    @State private var composing = false

    var body: some View {
        InkBannerCard(title: "Quote", lift: .soft) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(viewModel.quotes) { quote in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(quote.amount.formatted(.currency(code: "CAD")))
                                .font(DS.Typography.brand(.title3, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                            Spacer()
                            InkChip(text: quote.status.title, style: quote.status == .approved ? .mint : quote.status == .pending ? .gold : .plain)
                        }
                        if let note = quote.decisionNote {
                            Text(note).font(DS.Typography.brand(.footnote)).foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                }
                InkPick(title: viewModel.quotes.contains { $0.status == .pending } ? "Change quote" : "Send a quote") { composing = true }
                Text("The property manager approves it before you start, if the job needs one.")
                    .font(DS.Typography.brand(.footnote))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(isPresented: $composing) { QuoteFormView(viewModel: viewModel) }
    }
}

private struct QuoteFormView: View {
    @Bindable var viewModel: RepairQuotesViewModel
    @State private var amount: Decimal?
    @State private var details = ""
    @State private var sending = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.toasts) private var toasts

    var body: some View {
        PurrSheet(title: "Quote", mood: .moneyDance, line: "Name your price. They approve it before you start.",
                  actionTitle: "Send Quote", canSubmit: (amount ?? 0) > 0, isWorking: sending, action: send) {
            InkField(label: "Your price", help: "Include tax if you charge it.") {
                InkAmount(amount: $amount)
            }
            HStack(spacing: 10) {
                ForEach([25, 50, 100], id: \.self) { step in
                    InkPick(title: "+$\(step)") { amount = (amount ?? 0) + Decimal(step) }
                }
            }
            InkField(label: "What it covers") {
                TextField("What it covers", text: $details, prompt: Text("Parts, labour, how long it takes"), axis: .vertical)
                    .lineLimit(3...8)
            }
            if let error = viewModel.errorMessage { InkHelp(text: error, isProblem: true) }
        }
        .onAppear { viewModel.errorMessage = nil }
    }

    private func send() {
        guard let amount else { return }
        Task {
            sending = true
            defer { sending = false }
            if await viewModel.submit(amount: amount, details: details) {
                toasts.success("Quote sent", mood: .messageSent)
                dismiss()
            }
        }
    }
}

/// A dollar amount, big.
struct InkAmount: View {
    @Binding var amount: Decimal?

    var body: some View {
        HStack(spacing: 4) {
            Text("$").foregroundStyle(DS.Colors.textSecondary)
            TextField("Amount", value: $amount, format: .number.precision(.fractionLength(0...2)), prompt: Text("0"))
                .keyboardType(.decimalPad)
        }
        .font(DS.Typography.brandFixed(36, weight: .bold))
        .monospacedDigit()
    }
}

// MARK: - Vendor: invite code

/// For a vendor whose account isn't linked yet: the code their property
/// manager sent.
struct VendorInviteCodeEntry: View {
    let work: VendorWorkRepositoryProtocol
    let onLinked: () -> Void
    @State private var code = ""
    @State private var working = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: DS.Spacing.md) {
            TextField("Invite code", text: $code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(DS.Typography.brandFixed(22, weight: .bold))
                .multilineTextAlignment(.center)
                .padding(14)
                .inkPanel(radius: 18, lift: .soft)
            Button {
                Task {
                    working = true
                    defer { working = false }
                    do { try await work.claim(code: code); onLinked() }
                    catch { errorMessage = (error as? AppError)?.errorDescription ?? "That code didn't work." }
                }
            } label: {
                Text("Link my account").font(DS.Typography.brand(.headline, weight: .bold)).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(DS.Colors.brand)
            .disabled(code.filter { $0.isLetter || $0.isNumber }.count < 8 || working)
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(DS.Colors.brandInk)
            }
        }
    }
}
