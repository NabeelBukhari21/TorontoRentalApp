//
//  OnlinePaymentViews.swift
//  RentalApp (Purrperty)
//
//  Payments — Online rent through Stripe. The landlord connects where the
//  money goes (Stripe's own onboarding), chooses card and/or bank debit,
//  AutoPay, and a reminder schedule. The tenant pays what's owed, or turns
//  on AutoPay, on Stripe's page. Tenants never pay a fee and never have to
//  pay online: e-Transfer works as always.
//

import SwiftUI
import SafariServices
import Observation

// MARK: - Stripe's pages

/// Stripe's checkout or onboarding, in Safari's own view (cards and bank
/// details are typed on Stripe's page, never in the app).
struct StripePage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .done
        return controller
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct StripeLink: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

// MARK: - Landlord: set-up

@MainActor
@Observable
final class OnlinePaymentsSetupViewModel {
    var settings = Domain.RentPaymentSettings()
    private(set) var accounts: [Domain.PayoutAccount] = []
    private(set) var recent: [Domain.OnlinePayment] = []
    private(set) var properties: [(id: String, name: String)] = []
    private(set) var isLoaded = false
    var page: StripeLink?
    var errorMessage: String?
    private let repository: OnlinePaymentRepositoryProtocol
    private let propertyRepository: PropertyRepositoryProtocol
    let premium: PremiumGate

    init(container: AppContainer) {
        repository = container.lifecycle.onlinePayments
        propertyRepository = container.properties
        premium = container.premium
    }

    var companyAccount: Domain.PayoutAccount? { accounts.first { $0.propertyID == nil } }
    func account(for propertyID: String) -> Domain.PayoutAccount? { accounts.first { $0.propertyID == propertyID } }

    func load() async {
        do {
            settings = try await repository.settings()
            accounts = try await repository.payoutAccounts()
            recent = try await repository.recentPayments()
            properties = ((try? await propertyRepository.properties(
                matching: PropertyQuery(filter: .all, sort: SortOrder(.name)), forceRefresh: false).items) ?? []).map { ($0.id, $0.name) }
        } catch {
            errorMessage = message(error)
        }
        isLoaded = true
    }

    func save() async {
        do { try await repository.save(settings) } catch { errorMessage = message(error) }
    }

    func connect(propertyID: String?) async {
        do {
            if let url = try await repository.onboardingURL(propertyID: propertyID) { page = StripeLink(url: url) }
            else { accounts = try await repository.payoutAccounts() }
        } catch {
            errorMessage = message(error)
        }
    }

    func refresh() async {
        try? await repository.refreshPayoutAccounts()
        accounts = (try? await repository.payoutAccounts()) ?? accounts
    }

    private func message(_ error: Error) -> String {
        (error as? AppError)?.errorDescription ?? "That didn't save. Try again."
    }
}

struct OnlinePaymentsSetupView: View {
    @State private var viewModel: OnlinePaymentsSetupViewModel
    @Environment(\.dismiss) private var dismiss

    init(container: AppContainer) {
        _viewModel = State(initialValue: OnlinePaymentsSetupViewModel(container: container))
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        Form {
            Section {
                Toggle("Tenants can pay online", isOn: $viewModel.settings.acceptsOnline)
                    .disabled(viewModel.companyAccount?.chargesEnabled != true && viewModel.accounts.allSatisfy { !$0.chargesEnabled })
            } footer: {
                Text("Free for tenants, always: they pay exactly the rent, never a fee, and can still pay by e-Transfer. Ontario doesn't allow charging extra or requiring card or automatic payments.")
            }
            .inkFormRows()

            Section {
                payoutRow(title: "Your company", account: viewModel.companyAccount) {
                    Task { await viewModel.connect(propertyID: nil) }
                }
                ForEach(viewModel.properties, id: \.id) { property in
                    if let account = viewModel.account(for: property.id) {
                        payoutRow(title: property.name, account: account) { Task { await viewModel.connect(propertyID: property.id) } }
                    }
                }
                Menu {
                    ForEach(viewModel.properties.filter { viewModel.account(for: $0.id) == nil }, id: \.id) { property in
                        Button(property.name) {
                            viewModel.premium.require(.payoutAccounts) { Task { await viewModel.connect(propertyID: property.id) } }
                        }
                    }
                } label: {
                    HStack { Label("A separate account for one property", systemImage: "plus"); InkChip(text: "Premium", style: .gold) }
                }
            } header: {
                Text("Where the money goes")
            } footer: {
                Text("Rent goes straight to your Stripe account, then to your bank; Purrperty never holds it. Stripe asks for your details on its own page.")
            }
            .inkFormRows()

            Section {
                Toggle("Card", isOn: $viewModel.settings.allowCard)
                Toggle("Bank debit (pre-authorized debit)", isOn: $viewModel.settings.allowPAD)
                Toggle("AutoPay on the due date", isOn: $viewModel.settings.allowAutopay)
            } header: {
                Text("Ways to pay")
            } footer: {
                Text("A bank debit takes about five business days to arrive. Card and bank processing costs come out of what you receive; tenants never pay them. Premium waives Purrperty's own fee.")
            }
            .inkFormRows()

            Section {
                dayChips("Before the due date", choices: Domain.RentPaymentSettings.beforeChoices, selection: $viewModel.settings.remindDaysBefore)
                Toggle("On the due date", isOn: $viewModel.settings.remindOnDue)
                dayChips("After, if it's still open", choices: Domain.RentPaymentSettings.afterChoices, selection: $viewModel.settings.remindDaysAfter)
                ForEach(Domain.RentPaymentSettings.Channel.allCases) { channel in
                    Toggle(channel.title, isOn: Binding(
                        get: { viewModel.settings.remindChannels.contains(channel) },
                        set: { on in
                            viewModel.settings.remindChannels.removeAll { $0 == channel }
                            if on { viewModel.settings.remindChannels.append(channel) }
                        }))
                }
            } header: {
                Text("Reminders")
            } footer: {
                Text("Friendly and factual. Never a late fee: Ontario doesn't allow them. If rent stays unpaid, the N4 notice is in the rent roll.")
            }
            .inkFormRows()

            if !viewModel.recent.isEmpty {
                Section("Recent online payments") {
                    ForEach(viewModel.recent.prefix(10)) { payment in
                        LabeledContent {
                            Text(payment.amount.formatted(.currency(code: "CAD")))
                        } label: {
                            Text("\(payment.status.title) · \(payment.method?.title ?? "Online")\(payment.autopay ? " · AutoPay" : "")")
                            Text(payment.createdAt.formatted(date: .abbreviated, time: .shortened))
                        }
                    }
                }
                .inkFormRows()
            }
        }
        .inkList()
        .navigationTitle("Online payments")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await viewModel.save(); if viewModel.errorMessage == nil { dismiss() } } }
            }
        }
        .task { await viewModel.load() }
        .sheet(item: $viewModel.page, onDismiss: { Task { await viewModel.refresh() } }) { StripePage(url: $0.url).ignoresSafeArea() }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }

    private func payoutRow(title: String, account: Domain.PayoutAccount?, connect: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(DS.Typography.brand(.subheadline, weight: .bold))
                Text(account == nil ? "Not connected" : account!.isReady ? "Ready" : "Stripe needs a few more details")
                    .font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(account?.isReady == true ? DS.Colors.success : DS.Colors.textSecondary)
            }
            Spacer()
            if account?.isReady != true {
                Button(account == nil ? "Connect" : "Finish", action: connect).buttonStyle(.borderedProminent).tint(DS.Colors.brand)
            }
        }
    }

    private func dayChips(_ title: String, choices: [Int], selection: Binding<[Int]>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            HStack {
                ForEach(choices, id: \.self) { day in
                    let on = selection.wrappedValue.contains(day)
                    Button {
                        if on { selection.wrappedValue.removeAll { $0 == day } } else { selection.wrappedValue.append(day) }
                        selection.wrappedValue.sort()
                    } label: {
                        Text("\(day)d").font(DS.Typography.brand(.caption, weight: .bold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .foregroundStyle(on ? DS.Colors.textOnBrand : DS.Ink.line)
                            .background(Capsule().fill(on ? DS.Colors.brand : DS.Colors.surfaceRaised))
                            .overlay(Capsule().strokeBorder(DS.Ink.line, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(day) days")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

// MARK: - Tenant: pay

@MainActor
@Observable
final class TenantPayOnlineViewModel {
    private(set) var options: TenantRentOptions?
    private(set) var payments: [Domain.OnlinePayment] = []
    private(set) var isWorking = false
    var page: StripeLink?
    var choosingDemoMethod: Bool = false
    var demoAutopay = false
    var errorMessage: String?
    private let repository: OnlinePaymentRepositoryProtocol
    let isDemo: Bool

    init(container: AppContainer) {
        repository = container.lifecycle.onlinePayments
        isDemo = !container.lifecycle.isLive
    }

    var processing: Domain.OnlinePayment? { payments.first { $0.status == .processing } }

    func load() async {
        options = try? await repository.rentOptions()
        payments = (try? await repository.myPayments()) ?? []
    }

    func pay() async {
        if isDemo { demoAutopay = false; choosingDemoMethod = true; return }
        await open { try await repository.payURL() }
    }

    func setUpAutopay() async {
        if isDemo { demoAutopay = true; choosingDemoMethod = true; return }
        await open { try await repository.autopayURL() }
    }

    func demo(_ method: Domain.OnlinePayment.Method) async {
        isWorking = true
        defer { isWorking = false }
        do { try await repository.demoPay(method: method, autopay: demoAutopay); await load() }
        catch { errorMessage = message(error) }
    }

    func stopAutopay() async {
        guard let id = options?.autopay?.id else { return }
        do { try await repository.cancelAutopay(id: id); await load() } catch { errorMessage = message(error) }
    }

    private func open(_ make: () async throws -> URL?) async {
        isWorking = true
        defer { isWorking = false }
        do { if let url = try await make() { page = StripeLink(url: url) } } catch { errorMessage = message(error) }
    }

    private func message(_ error: Error) -> String {
        (error as? AppError)?.errorDescription ?? "That didn't go through. Try again, or pay by e-Transfer."
    }
}

/// The tenant home owns the view model and loads it with the rest of the
/// page (a section with no rows yet would never run its own `.task`).
struct TenantPayOnlineSection: View {
    @Bindable var viewModel: TenantPayOnlineViewModel
    /// The rent balance above changed (a payment was recorded).
    var onRecorded: () -> Void = {}

    var body: some View {
        Group {
            if let options = viewModel.options, options.acceptsOnline {
                Section {
                    if let processing = viewModel.processing {
                        Label("\(processing.amount.formatted(.currency(code: "CAD"))) by bank debit is on its way. It takes a few business days.",
                              systemImage: "hourglass")
                    }
                    if options.owing > 0 {
                        Button {
                            Task { await viewModel.pay() }
                        } label: {
                            Label("Pay \(options.owing.formatted(.currency(code: "CAD")))", systemImage: "creditcard")
                                .font(DS.Typography.brand(.headline, weight: .bold))
                        }
                        .disabled(viewModel.isWorking)
                    } else if viewModel.processing == nil {
                        Label("This month's rent is paid.", systemImage: "checkmark.seal.fill").foregroundStyle(DS.Colors.success)
                    }
                    if let autopay = options.autopay {
                        LabeledContent("AutoPay", value: autopay.description ?? autopay.method.title)
                        Button("Turn off AutoPay", role: .destructive) { Task { await viewModel.stopAutopay() } }
                    } else if options.allowAutopay {
                        Button("Set up AutoPay", systemImage: "arrow.triangle.2.circlepath") { Task { await viewModel.setUpAutopay() } }
                            .disabled(viewModel.isWorking)
                    }
                } header: {
                    Text("Pay online")
                } footer: {
                    Text("Free: you pay just the rent, by \([options.allowCard ? "card" : nil, options.allowPAD ? "bank debit" : nil].compactMap { $0 }.joined(separator: " or ")), on Stripe's secure page. It's your choice; e-Transfer works as always.\(viewModel.isDemo ? " (Demo: no real money moves.)" : "")")
                }
                .inkFormRows()
            }
        }
        .sheet(item: $viewModel.page, onDismiss: { Task { await viewModel.load(); onRecorded() } }) { StripePage(url: $0.url).ignoresSafeArea() }
        .confirmationDialog(viewModel.demoAutopay ? "AutoPay with…" : "Pay with…", isPresented: $viewModel.choosingDemoMethod, titleVisibility: .visible) {
            if viewModel.options?.allowCard == true { Button("Card") { Task { await viewModel.demo(.card); onRecorded() } } }
            if viewModel.options?.allowPAD == true { Button("Bank debit (PAD)") { Task { await viewModel.demo(.acssDebit); onRecorded() } } }
        } message: {
            Text("Demo: this stands in for Stripe's page. No real money moves.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }
}
