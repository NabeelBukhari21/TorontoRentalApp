//
//  ProAccountingViews.swift
//  RentalApp (Purrperty)
//
//  Accounting — Premium tools: capital cost allowance (CCA) on buildings
//  and what's in them, mortgages and loans (interest deductible, principal
//  not), and the bank feed. Every figure is an estimate to take to an
//  accountant, and says so.
//

import SwiftUI

// MARK: - Entry cards

struct ProToolsSection: View {
    let viewModel: AccountingViewModel
    @State private var sheet: Sheet?

    enum Sheet: String, Identifiable { case cca, loans, bank; var id: String { rawValue } }

    var body: some View {
        let report = viewModel.report
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack {
                Text("Pro tools").font(DS.Typography.brand(.title3, weight: .bold))
                InkChip(text: "Premium", style: .gold)
            }
            card("Capital cost allowance", "building.2.crop.circle",
                 report.assets.isEmpty ? "Buildings and appliances, claimed over years." :
                    "Up to \(AccountingView.money(report.cca.allowed)) this year", .cca)
            card("Mortgages and loans", "percent",
                 report.loans.isEmpty ? "Interest is deductible; principal isn't." :
                    "\(AccountingView.money(report.loanInterest)) interest this year", .loans)
            card("Bank feed", "building.columns", "Bring in transactions and sort them with rules.", .bank)
        }
        .sheet(item: $sheet, onDismiss: { Task { await viewModel.loadPro(); await viewModel.reloadExpenses() } }) { sheet in
            NavigationStack {
                switch sheet {
                case .cca: CCAView(viewModel: viewModel)
                case .loans: LoansView(viewModel: viewModel)
                case .bank: BankFeedView(repository: viewModel.pro, payments: viewModel.payments, properties: viewModel.properties)
                }
            }
        }
    }

    private func card(_ title: String, _ symbol: String, _ detail: String, _ target: Sheet) -> some View {
        Button {
            let entitlement: Entitlement = target == .bank ? .bankFeeds : .accountingReports
            viewModel.premium.require(entitlement) { sheet = target }
        } label: {
            HStack(spacing: DS.Spacing.md) {
                Image(systemName: symbol).font(DS.Typography.brandFixed(20, weight: .bold))
                    .foregroundStyle(DS.Colors.brandInk).frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(DS.Typography.brand(.headline, weight: .bold)).foregroundStyle(DS.Ink.line)
                    Text(detail).font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(DS.Colors.textSecondary)
            }
            .padding(14)
            .inkPanel(radius: 16, lift: .soft, line: 2, drop: CGSize(width: 3, height: 4))
        }
        .buttonStyle(DSPressStyle(scale: 0.98))
    }
}

// MARK: - CCA

struct CCAView: View {
    let viewModel: AccountingViewModel
    @State private var editing: Domain.CapitalAsset?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let report = viewModel.report
        let summary = report.cca
        Form {
            Section {
                LabeledContent("Most you can claim", value: AccountingView.money(summary.maximum))
                LabeledContent("Net rental income before CCA", value: AccountingView.money(summary.netBeforeCCA))
                LabeledContent("Claim up to (line 9936)") {
                    Text(AccountingView.money(summary.allowed)).font(DS.Typography.brand(.body, weight: .bold))
                }
            } header: {
                Text("\(String(report.year)) · \(report.scope.title)")
            } footer: {
                Text(summary.isLimitedByLoss
                     ? "Limited: CCA can't create or increase a rental loss (T4036). Claiming is optional; an unclaimed amount stays in the class for later years."
                     : "Claiming is optional, from nothing up to the maximum; what you don't claim stays for later years. An accountant confirms the claim.")
            }
            .inkFormRows()

            Section {
                if report.assets.isEmpty {
                    Text("Add the building (without the land: land isn't depreciable) and things like appliances.")
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                ForEach(report.assets) { asset in
                    Button { editing = asset } label: { assetRow(asset, year: report.year) }
                        .buttonStyle(.plain)
                }
                Button("Add an asset", systemImage: "plus") { editing = Self.newAsset() }
            } header: {
                Text("Assets")
            }
            .inkFormRows()
        }
        .inkList()
        .navigationTitle("Capital cost allowance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .sheet(item: $editing, onDismiss: { Task { await viewModel.loadPro() } }) { asset in
            NavigationStack { AssetEditorView(asset: asset, properties: viewModel.properties, repository: viewModel.pro) }
        }
    }

    private func assetRow(_ asset: Domain.CapitalAsset, year: Int) -> some View {
        let line = CCASchedule.years(for: asset, through: year).last { $0.year == year }
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(asset.name).font(DS.Typography.brand(.subheadline, weight: .bold))
                Spacer()
                Text(line.map { AccountingView.money($0.maxCCA) } ?? "—").font(DS.Typography.brand(.subheadline, weight: .bold))
            }
            Text([asset.ccaClass == .other ? "Other class" : asset.ccaClass.title,
                  "\(NSDecimalNumber(decimal: asset.rate * 100).intValue)%",
                  line.map { "UCC \(AccountingView.money($0.openingUCC))" },
                  asset.disposedOn != nil ? "sold" : nil].compactMap { $0 }.joined(separator: " · "))
                .font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
            if let rule = line?.firstYearRule {
                Text(rule.explanation).font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    static func newAsset() -> Domain.CapitalAsset {
        Domain.CapitalAsset(id: .init(), organizationID: .init(), propertyID: nil, name: "", ccaClass: .class8, customRate: nil,
                            capitalCost: 0, landCost: nil, acquiredOn: .now, availableOn: .now, openingUCC: nil, openingYear: nil,
                            disposedOn: nil, proceeds: nil, expenseID: nil, createdAt: .now, updatedAt: .now, deletedAt: nil)
    }
}

struct AssetEditorView: View {
    @State private var asset: Domain.CapitalAsset
    let properties: [(id: String, name: String)]
    let repository: ProAccountingRepositoryProtocol
    @State private var cost: String
    @State private var land: String
    @State private var rate: String
    @State private var fromReturn: Bool
    @State private var ucc: String
    @State private var sold: Bool
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    init(asset: Domain.CapitalAsset, properties: [(id: String, name: String)], repository: ProAccountingRepositoryProtocol) {
        _asset = State(initialValue: asset)
        self.properties = properties
        self.repository = repository
        _cost = State(initialValue: asset.capitalCost > 0 ? Money.text(asset.capitalCost) : "")
        _land = State(initialValue: asset.landCost.map(Money.text) ?? "")
        _rate = State(initialValue: asset.customRate.map { Money.text($0 * 100) } ?? "")
        _fromReturn = State(initialValue: asset.openingUCC != nil)
        _ucc = State(initialValue: asset.openingUCC.map(Money.text) ?? "")
        _sold = State(initialValue: asset.disposedOn != nil)
    }

    private var isNew: Bool { asset.capitalCost == 0 && asset.name.isEmpty }

    var body: some View {
        Form {
            Section {
                TextField("Name, e.g. Main building", text: $asset.name)
                Picker("Property", selection: Binding(get: { asset.propertyID?.description },
                                                      set: { asset.propertyID = $0.map { .init(stringLiteral: $0) } })) {
                    Text("Not one home").tag(String?.none)
                    ForEach(properties, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            .inkFormRows()

            Section {
                Picker("Class", selection: $asset.ccaClass) {
                    ForEach(CCAClass.pickable) { item in
                        Text(item == .other ? "Other" : "\(item.title) · \(NSDecimalNumber(decimal: item.rate * 100).intValue)%").tag(item)
                    }
                }
                if asset.ccaClass == .other {
                    TextField("Rate, in %", text: $rate).keyboardType(.decimalPad)
                }
            } footer: {
                Text(asset.ccaClass.hint)
            }
            .inkFormRows()

            Section {
                TextField("Cost, fees included", text: $cost).keyboardType(.decimalPad)
                if asset.ccaClass == .class1 || asset.ccaClass == .class3 || asset.ccaClass == .class6 {
                    TextField("Land part of the price (for your records)", text: $land).keyboardType(.decimalPad)
                }
                DatePicker("Bought", selection: $asset.acquiredOn, displayedComponents: .date)
                DatePicker("In use from", selection: $asset.availableOn, in: asset.acquiredOn..., displayedComponents: .date)
            } footer: {
                Text("Only the building's cost goes here: land isn't depreciable. When it became available for use decides the first year's amount.")
            }
            .inkFormRows()

            Section {
                Toggle("Start from my last return", isOn: $fromReturn)
                if fromReturn {
                    TextField("UCC at the start of the year", text: $ucc).keyboardType(.decimalPad)
                    Stepper("That year: \(String(asset.openingYear ?? Calendar.current.component(.year, from: .now)))",
                            value: Binding(get: { asset.openingYear ?? Calendar.current.component(.year, from: .now) },
                                           set: { asset.openingYear = $0 }),
                            in: 1990...Calendar.current.component(.year, from: .now))
                }
            } footer: {
                Text("For something you've claimed CCA on before: the undepreciated capital cost (UCC) from your last T776. Otherwise Purrperty assumes the most was claimed each year.")
            }
            .inkFormRows()

            Section {
                Toggle("Sold or disposed of", isOn: $sold)
                if sold {
                    DatePicker("When", selection: Binding(get: { asset.disposedOn ?? .now }, set: { asset.disposedOn = $0 }),
                               in: asset.acquiredOn..., displayedComponents: .date)
                }
            } footer: {
                if sold { Text("Selling can mean a recapture or a terminal loss (T776 lines 9947, 9948): your accountant works that out.") }
            }
            .inkFormRows()

            if !isNew {
                Section {
                    let years = CCASchedule.years(for: draft, through: Calendar.current.component(.year, from: .now))
                    ForEach(years) { line in
                        LabeledContent(String(line.year), value: "\(AccountingView.money(line.maxCCA)) · UCC \(AccountingView.money(line.closingUCC))")
                    }
                    Button("Delete this asset", role: .destructive) {
                        Task {
                            try? await repository.deleteAsset(id: asset.id.description)
                            dismiss()
                        }
                    }
                } header: {
                    Text("Year by year (most each year)")
                }
                .inkFormRows()
            }
        }
        .inkList()
        .navigationTitle(isNew ? "Add an asset" : "Asset")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Task {
                        do {
                            _ = try await repository.save(draft)
                            dismiss()
                        } catch {
                            errorMessage = (error as? AppError)?.errorDescription ?? "That didn't save."
                        }
                    }
                }
                .disabled(AssetDraftRules.problem(draft) != nil)
            }
        }
        .alert("Can't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    /// The form as an asset.
    private var draft: Domain.CapitalAsset {
        var asset = asset
        asset.capitalCost = Money.decimal(cost) ?? 0
        asset.landCost = Money.decimal(land)
        asset.customRate = asset.ccaClass == .other ? Money.decimal(rate).map { $0 / 100 } : nil
        asset.openingUCC = fromReturn ? Money.decimal(ucc) : nil
        asset.openingYear = fromReturn ? (asset.openingYear ?? Calendar.current.component(.year, from: .now)) : nil
        if !sold { asset.disposedOn = nil; asset.proceeds = nil }
        if asset.availableOn < asset.acquiredOn { asset.availableOn = asset.acquiredOn }
        return asset
    }
}

// MARK: - Loans

struct LoansView: View {
    let viewModel: AccountingViewModel
    @State private var editing: Domain.Loan?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let report = viewModel.report
        Form {
            Section {
                LabeledContent("Interest (line 8710)", value: AccountingView.money(report.loanInterest))
                let principal = report.loans.reduce(Decimal(0)) { total, loan in
                    total + (LoanSchedule.years(for: loan, through: report.year).first { $0.year == report.year }?.principal ?? 0)
                }
                LabeledContent("Principal paid (not deductible)", value: AccountingView.money(principal))
            } header: {
                Text("\(String(report.year)) · \(report.scope.title)")
            } footer: {
                Text("Interest is already in your expenses from here; don't also add the mortgage payment as an expense.")
            }
            .inkFormRows()

            Section("Loans") {
                if report.loans.isEmpty {
                    Text("Add a mortgage or loan on a rental to count its interest.").foregroundStyle(DS.Colors.textSecondary)
                }
                ForEach(report.loans) { loan in
                    Button { editing = loan } label: {
                        let year = LoanSchedule.years(for: loan, through: report.year).first { $0.year == report.year }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(loan.lender).font(DS.Typography.brand(.subheadline, weight: .bold))
                                Spacer()
                                Text("\(AccountingView.money(LoanSchedule.payment(loan))) \(loan.frequency.title.lowercased())")
                                    .font(DS.Typography.brand(.caption, weight: .bold))
                            }
                            Text("\(Money.percent(loan.annualRate)) · balance \(AccountingView.money(year?.closingBalance ?? loan.principal)) · interest \(AccountingView.money(year?.interest ?? 0))")
                                .font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Button("Add a loan", systemImage: "plus") { editing = Self.newLoan() }
            }
            .inkFormRows()
        }
        .inkList()
        .navigationTitle("Mortgages and loans")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .sheet(item: $editing, onDismiss: { Task { await viewModel.loadPro() } }) { loan in
            NavigationStack { LoanEditorView(loan: loan, properties: viewModel.properties, repository: viewModel.pro) }
        }
    }

    static func newLoan() -> Domain.Loan {
        Domain.Loan(id: .init(), organizationID: .init(), propertyID: nil, lender: "", principal: 0, annualRate: 0.05,
                    compounding: .semiAnnual, frequency: .monthly, amortizationMonths: 300, startsOn: .now, payment: nil,
                    rentalShare: 1, createdAt: .now, updatedAt: .now, deletedAt: nil)
    }
}

struct LoanEditorView: View {
    @State private var loan: Domain.Loan
    let properties: [(id: String, name: String)]
    let repository: ProAccountingRepositoryProtocol
    @State private var principal: String
    @State private var rate: String
    @State private var payment: String
    @State private var share: Double
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    init(loan: Domain.Loan, properties: [(id: String, name: String)], repository: ProAccountingRepositoryProtocol) {
        _loan = State(initialValue: loan)
        self.properties = properties
        self.repository = repository
        _principal = State(initialValue: loan.principal > 0 ? Money.text(loan.principal) : "")
        _rate = State(initialValue: Money.text(loan.annualRate * 100))
        _payment = State(initialValue: loan.payment.map(Money.text) ?? "")
        _share = State(initialValue: NSDecimalNumber(decimal: loan.rentalShare).doubleValue)
    }

    private var isNew: Bool { loan.principal == 0 && loan.lender.isEmpty }

    var body: some View {
        Form {
            Section {
                TextField("Lender", text: $loan.lender)
                Picker("Property", selection: Binding(get: { loan.propertyID?.description },
                                                      set: { loan.propertyID = $0.map { .init(stringLiteral: $0) } })) {
                    Text("Not one home").tag(String?.none)
                    ForEach(properties, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                }
                TextField("Amount borrowed", text: $principal).keyboardType(.decimalPad)
                TextField("Rate, in %", text: $rate).keyboardType(.decimalPad)
                Picker("Compounds", selection: $loan.compounding) {
                    ForEach([Domain.Loan.Compounding.semiAnnual, .monthly]) { Text($0.title).tag($0) }
                }
            }
            .inkFormRows()

            Section {
                Picker("Payments", selection: $loan.frequency) {
                    ForEach([Domain.Loan.Frequency.monthly, .semiMonthly, .biweekly, .weekly]) { Text($0.title).tag($0) }
                }
                Stepper("Amortization: \(loan.amortizationMonths / 12) years", value: Binding(
                    get: { loan.amortizationMonths / 12 }, set: { loan.amortizationMonths = $0 * 12 }), in: 1...50)
                DatePicker("Started", selection: $loan.startsOn, displayedComponents: .date)
                TextField("Payment (blank: worked out)", text: $payment).keyboardType(.decimalPad)
            } footer: {
                Text("Worked out: \(AccountingView.money(LoanSchedule.payment(draft))) \(loan.frequency.title.lowercased()).")
            }
            .inkFormRows()

            Section {
                Slider(value: $share, in: 0.05...1, step: 0.05) { Text("Rental share") }
                Text("\(Int((share * 100).rounded()))% of the interest counts")
            } header: {
                Text("Used for the rental")
            } footer: {
                Text("If you borrowed for more than the rental (say, part for your own home), only the rental's share of the interest is deductible.")
            }
            .inkFormRows()

            if !isNew {
                Section {
                    Button("Delete this loan", role: .destructive) {
                        Task { try? await repository.deleteLoan(id: loan.id.description); dismiss() }
                    }
                }
                .inkFormRows()
            }
        }
        .inkList()
        .navigationTitle(isNew ? "Add a loan" : "Loan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Task {
                        do { _ = try await repository.save(draft); dismiss() }
                        catch { errorMessage = (error as? AppError)?.errorDescription ?? "That didn't save." }
                    }
                }
                .disabled(LoanDraftRules.problem(draft) != nil)
            }
        }
        .alert("Can't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private var draft: Domain.Loan {
        var loan = loan
        loan.principal = Money.decimal(principal) ?? 0
        loan.annualRate = (Money.decimal(rate) ?? 0) / 100
        loan.payment = Money.decimal(payment)
        loan.rentalShare = Decimal(share).rounded(3)
        return loan
    }
}

// MARK: - Parsing money typed in

enum Money {
    nonisolated static func text(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }

    nonisolated static func decimal(_ text: String) -> Decimal? {
        let cleaned = text.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? nil : Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }

    nonisolated static func percent(_ fraction: Decimal) -> String {
        (fraction * 100).formatted(.number.precision(.fractionLength(0...2))) + "%"
    }
}
