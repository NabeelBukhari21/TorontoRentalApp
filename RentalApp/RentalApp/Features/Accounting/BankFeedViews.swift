//
//  BankFeedViews.swift
//  RentalApp (Purrperty)
//
//  Accounting — The bank feed (Premium). Connect a bank through Flinks (its
//  own page, in a web view; Purrperty never sees the bank password), then
//  sort what comes in: an expense in a T776 category, or ignored (rent
//  deposits are already counted from the rent roll). Rules do it for you
//  next time.
//

import SwiftUI
import WebKit
import Observation

@MainActor
@Observable
final class BankFeedViewModel {
    private(set) var connections: [Domain.BankConnection] = []
    private(set) var accounts: [Domain.BankAccount] = []
    private(set) var transactions: [Domain.BankTransaction] = []
    private(set) var rules: [Domain.BankRule] = []
    private(set) var isWorking = false
    private(set) var isLoaded = false
    /// Flinks' page, while it's open.
    var connectPage: ConnectPage?
    var errorMessage: String?
    let repository: ProAccountingRepositoryProtocol
    private let payments: PaymentRepositoryProtocol?

    init(repository: ProAccountingRepositoryProtocol, payments: PaymentRepositoryProtocol? = nil) {
        self.repository = repository
        self.payments = payments
    }

    // MARK: e-Transfers

    /// Tenants this deposit could be rent from (see ETransferMatcher).
    func rentMatches(for transaction: Domain.BankTransaction) async -> [RentRollRow] {
        guard !transaction.isMoneyOut, let payments else { return [] }
        let rows = (try? await payments.rentRoll(for: transaction.postedOn, forceRefresh: false).rows) ?? []
        return ETransferMatcher.candidates(for: transaction, in: rows)
    }

    /// Records it on the rent roll as an e-Transfer, and sets the bank line
    /// aside so it isn't counted twice.
    func recordRent(_ transaction: Domain.BankTransaction, from row: RentRollRow) async -> Bool {
        guard let payments, let credit = transaction.credit else { return false }
        var ok = false
        await work {
            try await payments.record(PaymentDraft(
                tenantID: row.tenantID, month: row.oldestOwingMonth ?? row.dueOn.startOfMonth,
                amount: NSDecimalNumber(decimal: credit).intValue, method: .eTransfer,
                receivedOn: transaction.postedOn, reference: String(transaction.description.prefix(80)),
                note: "Matched from the bank feed"))
            try await repository.sort(transaction, as: .ignored, category: nil, propertyID: nil)
            await load()
            ok = true
        }
        return ok
    }

    var inbox: [Domain.BankTransaction] { transactions.filter { $0.status == .new } }
    var sorted: [Domain.BankTransaction] { transactions.filter { $0.status != .new }.prefix(40).map { $0 } }

    func load() async {
        do {
            async let c = repository.bankConnections()
            async let t = repository.bankTransactions()
            async let r = repository.bankRules()
            connections = try await c.filter { $0.status != .disconnected }
            transactions = try await t
            rules = try await r
            accounts = (try? await repository.bankAccounts()) ?? []
            isLoaded = true
        } catch {
            errorMessage = message(error)
            isLoaded = true
        }
    }

    func connect() async {
        await work {
            if let url = try await repository.connectURL() {
                connectPage = ConnectPage(url: url)
            } else {
                try await repository.link(loginID: nil, institution: nil)   // the demo's sample bank
                await load()
            }
        }
    }

    func linked(loginID: String, institution: String?) async {
        connectPage = nil
        await work { try await repository.link(loginID: loginID, institution: institution); await load() }
    }

    func sync(_ connection: Domain.BankConnection) async {
        await work { try await repository.sync(connectionID: connection.id.description); await load() }
    }

    func disconnect(_ connection: Domain.BankConnection) async {
        await work { try await repository.disconnect(connectionID: connection.id.description); await load() }
    }

    func sort(_ transaction: Domain.BankTransaction, as status: Domain.BankTransaction.Status, category: ExpenseCategory?,
              propertyID: String?, ruleText: String?) async -> Bool {
        var ok = false
        await work {
            try await repository.sort(transaction, as: status, category: category, propertyID: propertyID)
            if let text = ruleText?.trimmingCharacters(in: .whitespaces), text.count >= 2, status != .new {
                _ = try await repository.save(Domain.BankRule(
                    id: .init(), matchText: text, action: status, category: status == .expense ? category : nil,
                    propertyID: propertyID.map { .init(stringLiteral: $0) }, priority: 100 + rules.count))
            }
            await load()
            ok = true
        }
        return ok
    }

    func delete(_ rule: Domain.BankRule) async {
        await work { try await repository.deleteRule(id: rule.id.description); await load() }
    }

    private func work(_ body: () async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do { try await body() } catch { errorMessage = message(error) }
    }

    private func message(_ error: Error) -> String {
        (error as? AppError)?.errorDescription ?? "The bank didn't answer. Try again in a moment."
    }
}

struct BankFeedView: View {
    @State private var viewModel: BankFeedViewModel
    let properties: [(id: String, name: String)]
    @State private var sorting: Domain.BankTransaction?
    @State private var confirmDisconnect: Domain.BankConnection?
    @Environment(\.dismiss) private var dismiss

    init(repository: ProAccountingRepositoryProtocol, payments: PaymentRepositoryProtocol? = nil, properties: [(id: String, name: String)]) {
        _viewModel = State(initialValue: BankFeedViewModel(repository: repository, payments: payments))
        self.properties = properties
    }

    var body: some View {
        Form {
            if viewModel.isLoaded && viewModel.connections.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        PurrMascot(mood: .receipt, size: 70)
                        Text("Connect the account your rent and bills go through. Transactions come in, and you sort each into a T776 category, or let rules do it.")
                        Text("You sign in on Flinks' page, a Canadian bank-data company: Purrperty never sees your bank password, and you can disconnect any time.")
                            .font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
                    }
                    DSButton(title: "Connect a bank", icon: "building.columns", isFullWidth: true, isLoading: viewModel.isWorking) {
                        Task { await viewModel.connect() }
                    }
                    .listRowBackground(Color.clear)
                }
                .inkFormRows()
            }

            ForEach(viewModel.connections) { connection in
                Section {
                    LabeledContent("Status", value: connection.status.title)
                    if let synced = connection.lastSyncedAt {
                        LabeledContent("Last synced", value: synced.formatted(.relative(presentation: .named)))
                    }
                    if let error = connection.lastError { Text(error).foregroundStyle(DS.Colors.danger) }
                    ForEach(viewModel.accounts.filter { $0.connectionID == connection.id }) { account in
                        LabeledContent("\(account.title ?? "Account")\(account.lastFour.map { " ••\($0)" } ?? "")",
                                       value: account.balance.map { $0.formatted(.currency(code: account.currency ?? "CAD")) } ?? "")
                    }
                    Button("Sync now", systemImage: "arrow.triangle.2.circlepath") { Task { await viewModel.sync(connection) } }
                        .disabled(viewModel.isWorking)
                    Button("Disconnect", systemImage: "xmark.circle", role: .destructive) { confirmDisconnect = connection }
                } header: {
                    Text(connection.institution ?? "Bank")
                }
                .inkFormRows()
            }

            if !viewModel.inbox.isEmpty {
                Section {
                    ForEach(viewModel.inbox) { transaction in
                        Button { sorting = transaction } label: { row(transaction) }.buttonStyle(.plain)
                    }
                } header: {
                    Text("To sort · \(viewModel.inbox.count)")
                } footer: {
                    Text("Money in is usually rent, already counted from the rent roll: ignore it. Transfers between your own accounts too.")
                }
                .inkFormRows()
            }

            if !viewModel.sorted.isEmpty {
                Section("Sorted") {
                    ForEach(viewModel.sorted) { transaction in
                        Button { sorting = transaction } label: { row(transaction) }.buttonStyle(.plain)
                    }
                }
                .inkFormRows()
            }

            if !viewModel.rules.isEmpty {
                Section {
                    ForEach(viewModel.rules) { rule in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\u{201C}\(rule.matchText)\u{201D}").font(DS.Typography.brand(.subheadline, weight: .bold))
                            Text(rule.action == .ignored ? "Ignore" : "Expense · \(rule.category?.title ?? "")\(rule.propertyID.flatMap { id in properties.first { $0.id == id.description }?.name }.map { " · \($0)" } ?? "")")
                                .font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
                        }
                        .swipeActions { Button("Delete", role: .destructive) { Task { await viewModel.delete(rule) } } }
                    }
                } header: {
                    Text("Rules")
                } footer: {
                    Text("New transactions whose description contains the words are sorted on their own, first rule first.")
                }
                .inkFormRows()
            }
        }
        .inkList()
        .navigationTitle("Bank feed")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .sheet(item: $sorting) { transaction in
            NavigationStack { SortTransactionView(transaction: transaction, properties: properties, viewModel: viewModel) }
        }
        .sheet(item: $viewModel.connectPage) { page in
            NavigationStack {
                FlinksConnectView(url: page.url) { loginID, institution in
                    Task { await viewModel.linked(loginID: loginID, institution: institution) }
                }
                .navigationTitle("Connect a bank")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { viewModel.connectPage = nil } } }
            }
        }
        .confirmationDialog("Disconnect this bank?", isPresented: Binding(
            get: { confirmDisconnect != nil }, set: { if !$0 { confirmDisconnect = nil } }), titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                if let connection = confirmDisconnect { Task { await viewModel.disconnect(connection) } }
            }
        } message: {
            Text("Flinks deletes its copy of the login. Expenses you've already sorted stay.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }

    private func row(_ transaction: Domain.BankTransaction) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.description).font(DS.Typography.brand(.subheadline, weight: .semibold)).lineLimit(1)
                Text([transaction.postedOn.formatted(.dateTime.month(.abbreviated).day()),
                      transaction.status == .expense ? "expense" : transaction.status == .ignored ? "ignored" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
            }
            Spacer()
            Text(transaction.amount.formatted(.currency(code: "CAD")))
                .font(DS.Typography.brand(.subheadline, weight: .bold))
                .foregroundStyle(transaction.isMoneyOut ? DS.Ink.line : DS.Colors.success)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Flinks' sign-in page, as a sheet's subject.
struct ConnectPage: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

// MARK: - Sorting one

struct SortTransactionView: View {
    let transaction: Domain.BankTransaction
    let properties: [(id: String, name: String)]
    let viewModel: BankFeedViewModel
    @State private var category: ExpenseCategory
    @State private var propertyID: String?
    @State private var makeRule = false
    @State private var ruleText: String
    @State private var rentMatches: [RentRollRow] = []
    @Environment(\.dismiss) private var dismiss

    init(transaction: Domain.BankTransaction, properties: [(id: String, name: String)], viewModel: BankFeedViewModel) {
        self.transaction = transaction
        self.properties = properties
        self.viewModel = viewModel
        _category = State(initialValue: ExpenseCategory.guess(from: transaction.description) ?? .other)
        // The first two words usually name who it's from.
        _ruleText = State(initialValue: transaction.description.split(separator: " ").prefix(2).joined(separator: " "))
    }

    var body: some View {
        Form {
            Section {
                LabeledContent(transaction.description, value: transaction.amount.formatted(.currency(code: "CAD")))
                LabeledContent("Date", value: transaction.postedOn.formatted(date: .abbreviated, time: .omitted))
            }
            .inkFormRows()

            if !rentMatches.isEmpty, transaction.status == .new {
                Section {
                    ForEach(rentMatches) { row in
                        Button {
                            Task { if await viewModel.recordRent(transaction, from: row) { dismiss() } }
                        } label: {
                            Label("Rent from \(row.tenantName) · \(row.unitName)", systemImage: "arrow.left.arrow.right.circle")
                        }
                    }
                } header: {
                    Text("Looks like rent")
                } footer: {
                    Text("Records it on the rent roll as an e-Transfer for the oldest month owing, and sets this line aside so it isn't counted twice.")
                }
                .inkFormRows()
            }

            if transaction.isMoneyOut {
                Section {
                    Picker("Category", selection: $category) {
                        ForEach(ExpenseCategory.pickable) { item in
                            Text(item.t776Line.map { "\(item.title) · \($0)" } ?? item.title).tag(item)
                        }
                    }
                    Picker("Property", selection: $propertyID) {
                        Text("Shared by all").tag(String?.none)
                        ForEach(properties, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                    }
                    Button("Make it an expense", systemImage: "checkmark.circle") { Task { await sort(.expense) } }
                } header: {
                    Text("An expense")
                } footer: {
                    Text(category == .interestBank
                         ? "A mortgage payment is mostly principal, which isn't deductible: add the loan under Mortgages and loans instead, and ignore the payment here."
                         : category.hint)
                }
                .inkFormRows()
            }

            Section {
                Button("Ignore it", systemImage: "eye.slash") { Task { await sort(.ignored) } }
                if transaction.status != .new {
                    Button("Back to the inbox", systemImage: "tray") { Task { await sort(.new) } }
                }
            } footer: {
                Text(transaction.isMoneyOut ? "Personal spending and transfers between your accounts." : "Rent is counted from the rent roll, so a deposit is ignored here.")
            }
            .inkFormRows()

            if transaction.status == .new {
                Section {
                    Toggle("Do the same next time", isOn: $makeRule)
                    if makeRule { TextField("When the description contains", text: $ruleText) }
                }
                .inkFormRows()
            }
        }
        .inkList()
        .navigationTitle("Sort")
        .navigationBarTitleDisplayMode(.inline)
        .task { rentMatches = await viewModel.rentMatches(for: transaction) }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }

    private func sort(_ status: Domain.BankTransaction.Status) async {
        if await viewModel.sort(transaction, as: status, category: status == .expense ? category : nil,
                                propertyID: status == .expense ? propertyID : nil, ruleText: makeRule ? ruleText : nil) {
            dismiss()
        }
    }
}

// MARK: - Flinks Connect

/// Flinks' own page in a web view. It ends by redirecting to our redirect
/// address with ?loginId=…&institution=… (and also announces it with a
/// message event); either way, we catch it here and never load the
/// redirect page itself.
struct FlinksConnectView: UIViewRepresentable {
    let url: URL
    let finished: (String, String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()   // nothing about the bank sign-in kept on the phone
        let relay = "window.addEventListener('message', function (e) { try { window.webkit.messageHandlers.flinks.postMessage(JSON.stringify(e.data)); } catch (_) {} });"
        configuration.userContentController.addUserScript(WKUserScript(source: relay, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.userContentController.add(context.coordinator, name: "flinks")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "flinks")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let finished: (String, String?) -> Void
        private var done = false
        init(finished: @escaping (String, String?) -> Void) { self.finished = finished }

        /// A Flinks login id is a UUID; anything else is ignored.
        private func handle(_ url: URL?) -> Bool {
            guard !done, let url, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                  let login = items.first(where: { $0.name.lowercased() == "loginid" })?.value,
                  UUID(uuidString: login) != nil else { return false }
            done = true
            finished(login, items.first { $0.name.lowercased() == "institution" }?.value)
            return true
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            decisionHandler(handle(action.request.url) ? .cancel : .allow)
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let text = message.body as? String, let data = text.data(using: .utf8),
                  let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (event["step"] as? String)?.uppercased() == "REDIRECT", let link = event["url"] as? String else { return }
            _ = handle(URL(string: link))
        }
    }
}

// MARK: - e-Transfer matching

/// Which tenants a deposit could be rent from: the amount is what they owe
/// (this month or in all), and their name or unit number is in the
/// description. With no name match, an amount that only one tenant owes.
/// A suggestion: the landlord confirms it.
enum ETransferMatcher {
    static func candidates(for transaction: Domain.BankTransaction, in rows: [RentRollRow]) -> [RentRollRow] {
        guard let credit = transaction.credit, credit > 0 else { return [] }
        let amount = NSDecimalNumber(decimal: credit).intValue
        let text = transaction.description.uppercased()
        let owing = rows.filter { row in
            row.isOwing && (row.outstanding == amount || row.totalOwing == amount || row.amountDue == amount)
        }
        let named = owing.filter { row in
            let words = row.tenantName.uppercased().split(separator: " ").filter { $0.count >= 3 }
            let unit = row.unitName.uppercased().replacingOccurrences(of: "UNIT ", with: "")
            return words.contains { text.contains($0) } || (!unit.isEmpty && text.contains("UNIT \(unit)"))
        }
        if !named.isEmpty { return named }
        return owing.count == 1 ? owing : []
    }
}
