//
//  AccountingViews.swift
//  RentalApp (Purrperty)
//
//  Accounting — The year at a glance: what was earned (and what's still
//  owed), what it cost, and what's left, by month and by T776 line. Add an
//  expense by typing it or scanning the receipt; repairs come in on their
//  own. Export CSV for a spreadsheet or an accountant. The T776 summary is
//  Premium.
//

import SwiftUI
import Charts
import QuickLook

struct AccountingView: View {

    @State private var viewModel: AccountingViewModel
    @State private var editing: EditingExpense?
    @State private var isShowingT776 = false
    private let container: AppContainer

    /// The form's subject: a new expense or one already saved.
    struct EditingExpense: Identifiable {
        let id = UUID()
        var draft: ExpenseDraft
        var startsWithScan = false
    }

    init(container: AppContainer) {
        self.container = container
        _viewModel = State(initialValue: AccountingViewModel(container: container))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 4).padding(DS.Spacing.lg).frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded:
                content
            }
        }
        .background(DS.Colors.background)
        .navigationTitle("Money and taxes")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            InkToolbarItem {
                Menu {
                    Button("Scan a receipt", systemImage: "doc.viewfinder") {
                        editing = EditingExpense(draft: ExpenseDraft(), startsWithScan: true)
                    }
                    Button("Type it in", systemImage: "square.and.pencil") { editing = EditingExpense(draft: ExpenseDraft()) }
                } label: {
                    InkIcon(symbol: "plus", isHot: true, size: 38)
                }
                .accessibilityLabel("Add an expense")
            }
        }
        .sheet(item: $editing) { item in
            NavigationStack {
                ExpenseEditorView(draft: item.draft, startsWithScan: item.startsWithScan,
                                  properties: viewModel.properties, viewModel: viewModel)
            }
        }
        .sheet(isPresented: $isShowingT776) {
            NavigationStack { T776SummaryView(viewModel: viewModel) }
        }
        .quickLookPreview($viewModel.previewURL)
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    private var content: some View {
        let report = viewModel.report
        return ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                filters
                if isBare(report) {
                    // Zeros and a blank chart say nothing: an empty jar to fill does.
                    EmptyJarStage()
                        // Its rays pass behind the filters.
                        .zIndex(-1)
                    SakugaButton(title: "Add an Expense", symbol: "plus", isFullWidth: true) {
                        editing = EditingExpense(draft: ExpenseDraft())
                    }
                    Text("Rent you collect and repairs you pay for land here on their own.")
                        .font(DS.Typography.brand(.subheadline))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    t776Card(showsPurr: false)
                    ProToolsSection(viewModel: viewModel)
                } else {
                    summary(report)
                    chart(report)
                    t776Card(showsPurr: true)
                    ProToolsSection(viewModel: viewModel)
                    linesCard(report)
                    expensesList(report)
                    exports
                }
            }
            .padding(DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.huge)
        }
    }

    /// Nothing earned, owed or spent in the year picked.
    private func isBare(_ report: AccountingReport) -> Bool {
        report.grossIncome == 0 && report.totalExpenses == 0 && report.capitalSpent == 0 && report.expenses.isEmpty
    }

    // MARK: Pieces

    private var filters: some View {
        HStack(spacing: DS.Spacing.sm) {
            Menu {
                Picker("Year", selection: $viewModel.year) {
                    ForEach(viewModel.years, id: \.self) { Text(String($0)).tag($0) }
                }
            } label: {
                chip(String(viewModel.year), symbol: "calendar")
            }
            Menu {
                Button("All properties") { viewModel.scope = .all }
                ForEach(viewModel.properties, id: \.id) { property in
                    Button(property.name) { viewModel.scope = .property(id: property.id, name: property.name) }
                }
                Button("Shared costs") { viewModel.scope = .shared }
            } label: {
                chip(viewModel.scope.title, symbol: "building.2")
            }
            Spacer(minLength: 0)
        }
    }

    private func chip(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(DS.Typography.brand(.subheadline, weight: .bold))
            .lineLimit(1)
            .foregroundStyle(DS.Ink.line)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .inkPanel(radius: 12, lift: .soft, line: 2, drop: CGSize(width: 2, height: 3))
    }

    private func summary(_ report: AccountingReport) -> some View {
        InkBannerCard(title: "\(report.year) · \(report.scope.title)") {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Text(report.netBeforeAdjustments.formatted(.currency(code: "CAD").precision(.fractionLength(0))))
                    .font(DS.Typography.brandFixed(40, weight: .bold))
                    .foregroundStyle(report.netBeforeAdjustments < 0 ? DS.Colors.danger : DS.Ink.line)
                    .contentTransition(.numericText())
                Text("Net income before adjustments")
                    .font(DS.Typography.brand(.caption, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)
                HStack(spacing: DS.Spacing.lg) {
                    figure("Earned", report.grossIncome)
                    figure("Expenses", report.totalExpenses)
                }
                if report.uncollected > 0 {
                    Label("\(Self.money(report.uncollected)) earned but not collected yet. It still counts as income for the year (T4036).",
                          systemImage: "hourglass")
                        .font(DS.Typography.brand(.caption, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                if report.capitalSpent > 0 {
                    Label("\(Self.money(report.capitalSpent)) on improvements isn't in expenses: it's claimed over years as CCA.",
                          systemImage: "hammer")
                        .font(DS.Typography.brand(.caption, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
            }
        }
    }

    private func figure(_ title: String, _ value: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).kerning(1)
                .font(DS.Typography.brand(.caption2, weight: .bold))
                .foregroundStyle(DS.Colors.textSecondary)
            Text(Self.money(value))
                .font(DS.Typography.brand(.headline, weight: .bold))
                .foregroundStyle(DS.Ink.line)
        }
        .accessibilityElement(children: .combine)
    }

    private func chart(_ report: AccountingReport) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text("By month")
                .font(DS.Typography.brand(.title3, weight: .bold))
            Chart {
                ForEach(report.months) { month in
                    BarMark(x: .value("Month", Self.firstDay(month.month, of: report.year), unit: .month),
                            y: .value("Amount", NSDecimalNumber(decimal: month.earned).doubleValue))
                        .foregroundStyle(by: .value("Kind", "Earned"))
                        .position(by: .value("Kind", "Earned"))
                    BarMark(x: .value("Month", Self.firstDay(month.month, of: report.year), unit: .month),
                            y: .value("Amount", NSDecimalNumber(decimal: month.expenses).doubleValue))
                        .foregroundStyle(by: .value("Kind", "Expenses"))
                        .position(by: .value("Kind", "Expenses"))
                }
            }
            .chartForegroundStyleScale(["Earned": DS.Colors.brand, "Expenses": DS.Ink.gold])
            .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow), centered: true) } }
            .chartYAxis { AxisMarks { value in
                AxisGridLine()
                AxisValueLabel { if let amount = value.as(Double.self) { Text(amount, format: .currency(code: "CAD").notation(.compactName)) } }
            } }
            .frame(height: 180)
            .accessibilityLabel("Earned and expenses by month, \(report.year)")
        }
        .padding(16)
        .inkPanel(radius: 18, lift: .soft)
    }

    private func t776Card(showsPurr: Bool) -> some View {
        Button {
            viewModel.premium.require(.accountingReports) { isShowingT776 = true }
        } label: {
            HStack(spacing: DS.Spacing.md) {
                if showsPurr {
                    PurrMascot(mood: .receipt, size: 52)
                } else {
                    IconTile(symbol: "doc.text.fill", accent: .gold, size: 46)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("T776 summary").font(DS.Typography.brand(.headline, weight: .bold))
                        InkChip(text: "Premium", style: .gold)
                    }
                    Text("Your year on the lines of CRA's Statement of Real Estate Rentals, ready to copy into your return.")
                        .font(DS.Typography.brand(.caption, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(DS.Colors.textSecondary)
            }
            .foregroundStyle(DS.Ink.line)
            .padding(14)
            .inkPanel(radius: 18, lift: .hot)
        }
        .buttonStyle(DSPressStyle(scale: 0.98))
    }

    private func linesCard(_ report: AccountingReport) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text("Where it went")
                .font(DS.Typography.brand(.title3, weight: .bold))
            if report.expenseLines.isEmpty {
                Text("No expenses yet this year.")
                    .font(DS.Typography.brand(.subheadline, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            ForEach(report.expenseLines) { line in
                HStack {
                    Image(systemName: line.category.symbol).frame(width: 24).foregroundStyle(DS.Colors.brandInk)
                    Text(line.category.title).font(DS.Typography.brand(.subheadline, weight: .semibold))
                    Spacer()
                    Text(Self.money(line.total)).font(DS.Typography.brand(.subheadline, weight: .bold))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .inkPanel(radius: 18, lift: .soft)
    }

    private func expensesList(_ report: AccountingReport) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text("Expenses")
                .font(DS.Typography.brand(.title3, weight: .bold))
            if report.expenses.isEmpty {
                DSEmptyState(icon: "receipt", title: "Nothing here yet",
                             message: "Scan a receipt or type one in. Repairs with a cost come in on their own.", mood: .receipt)
            }
            ForEach(report.expenses.prefix(60)) { expense in
                Button { editing = EditingExpense(draft: ExpenseDraft(expense)) } label: {
                    ExpenseRow(expense: expense, propertyName: viewModel.propertyName(expense))
                }
                .buttonStyle(DSPressStyle(scale: 0.98))
                .contextMenu {
                    if expense.receiptPath != nil {
                        Button("See the receipt", systemImage: "doc.text.image") { Task { await viewModel.openReceipt(expense) } }
                    }
                    if expense.source != .repair {
                        Button("Delete", systemImage: "trash", role: .destructive) { Task { await viewModel.delete(expense) } }
                    }
                }
            }
            if report.expenses.count > 60 {
                Text("The CSV has all \(report.expenses.count).")
                    .font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
    }

    private var exports: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text("Export")
                .font(DS.Typography.brand(.title3, weight: .bold))
            if let url = viewModel.exportFile(.monthly) {
                ShareLink(item: url) { exportLabel("Profit and loss by month (CSV)") }
            }
            if let url = viewModel.exportFile(.entries) {
                ShareLink(item: url) { exportLabel("Every entry, with T776 lines (CSV)") }
            }
            Text("For your records or your accountant. This isn't tax advice: check anything unusual with a professional.")
                .font(DS.Typography.brand(.caption, weight: .medium))
                .foregroundStyle(DS.Colors.textSecondary)
        }
    }

    private func exportLabel(_ text: String) -> some View {
        Label(text, systemImage: "square.and.arrow.up")
            .font(DS.Typography.brand(.subheadline, weight: .bold))
            .foregroundStyle(DS.Colors.brandInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .inkPanel(radius: 14, lift: .soft, line: 2, drop: CGSize(width: 2, height: 3))
    }

    static func money(_ value: Decimal) -> String {
        value.formatted(.currency(code: "CAD").precision(.fractionLength(0)))
    }

    static func firstDay(_ month: Int, of year: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: 1)) ?? .now
    }
}

// MARK: - Row

struct ExpenseRow: View {
    let expense: Domain.Expense
    let propertyName: String

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            Image(systemName: expense.category.symbol)
                .font(DS.Typography.brandFixed(16, weight: .bold))
                .foregroundStyle(DS.Colors.textOnBrand)
                .frame(width: 36, height: 36)
                .background(Circle().fill(expense.category == .capital ? DS.Ink.gold : DS.Colors.brand))
                .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2))
            VStack(alignment: .leading, spacing: 2) {
                Text(expense.vendor ?? expense.category.title)
                    .font(DS.Typography.brand(.subheadline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                    .lineLimit(1)
                Text([expense.spentOn.formatted(.dateTime.month(.abbreviated).day()), propertyName,
                      expense.source == .repair ? "repair" : nil, expense.receiptPath != nil ? "receipt" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(AccountingView.money(expense.amount))
                .font(DS.Typography.brand(.subheadline, weight: .bold))
                .foregroundStyle(DS.Ink.line)
        }
        .padding(12)
        .inkPanel(radius: 16, lift: .soft, line: 2, drop: CGSize(width: 3, height: 4))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - T776 (Premium)

struct T776SummaryView: View {
    let viewModel: AccountingViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let report = viewModel.report
        Form {
            Section {
                line("8141", "Gross rents", report.grossRents)
                line("8230", "Other income", report.otherIncome)
                line("8299", "Total gross rental income", report.grossIncome, bold: true)
            } header: {
                Text("Income")
            } footer: {
                Text("On the accrual method CRA expects for most landlords: rent counts in the year it's earned, collected or not (T4036, chapter 2).")
            }
            .inkFormRows()

            Section {
                ForEach(report.expenseLines) { item in
                    line(item.category.t776Line ?? "", item.category.title, item.total)
                }
                line("", "Total expenses", report.totalExpenses, bold: true)
            } header: {
                Text("Expenses")
            } footer: {
                Text("Leave out any personal part (line 9949), like the share of a home you also live in.")
            }
            .inkFormRows()

            Section {
                line("9369", "Net income (loss) before adjustments", report.netBeforeAdjustments, bold: true)
                if !report.assets.isEmpty {
                    line("9936", "Total CCA claim for the year (up to)", report.cca.allowed)
                    line("", "Net income (loss) after CCA", report.netAfterCCA, bold: true)
                }
                if report.capitalSpent > 0 {
                    line("", "Spent on improvements (capital)", report.capitalSpent)
                }
            } footer: {
                Text(report.assets.isEmpty
                     ? "Improvements go into capital cost allowance (line 9936), worked out over years. Co-owners each report their share. Not tax advice: an accountant can confirm anything unusual."
                     : "CCA is the most you can claim, capped so it doesn't create a rental loss; claiming less is allowed. Co-owners each report their share. Not tax advice: an accountant confirms the claim.")
            }
            .inkFormRows()

            if !report.expenses.isEmpty, report.salesTaxPaid > 0 {
                Section {
                    line("", "GST/HST paid on expenses", report.salesTaxPaid)
                } footer: {
                    Text("Only if you're registered for GST/HST: residential rent is exempt, so most landlords can't claim it back.")
                }
                .inkFormRows()
            }
        }
        .inkList()
        .navigationTitle("T776 \(String(report.year))")
        .navigationSubtitle(report.scope.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }

    private func line(_ number: String, _ label: String, _ amount: Decimal, bold: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            if !number.isEmpty {
                Text(number)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(width: 44, alignment: .leading)
            }
            Text(label).font(DS.Typography.brand(.subheadline, weight: bold ? .bold : .medium))
            Spacer()
            Text(amount.formatted(.currency(code: "CAD")))
                .font(DS.Typography.brand(.subheadline, weight: .bold))
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}
