//
//  RentReportingViews.swift
//  RentalApp (Purrperty)
//
//  Payments — Rent reporting. The landlord offers it (connects FrontLobby);
//  each tenant decides for themself in their portal, after reading exactly
//  what's shared, and can stop any time. Positive only: Purrperty sends
//  only months paid in full by the due date.
//

import SwiftUI
import Observation

// MARK: - Landlord

@MainActor
@Observable
final class RentReportingSetupViewModel {
    private(set) var overview: RentReportingOverview = .off
    private(set) var isLoaded = false
    private(set) var isWorking = false
    var account = ""
    var errorMessage: String?
    private let repository: RentReportingRepositoryProtocol
    let isDemo: Bool

    init(container: AppContainer) {
        repository = container.lifecycle.rentReporting
        isDemo = !container.lifecycle.isLive
    }

    func load() async {
        do { overview = try await repository.overview() } catch { errorMessage = message(error) }
        isLoaded = true
    }

    func connect() async {
        await work { try await self.repository.connect(account: self.account) }
    }

    func disconnect() async {
        await work { try await self.repository.disconnect() }
    }

    private func work(_ action: @escaping () async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do { try await action(); overview = try await repository.overview() } catch { errorMessage = message(error) }
    }

    private func message(_ error: Error) -> String {
        (error as? AppError)?.errorDescription ?? "That didn't save. Try again."
    }
}

struct RentReportingSetupView: View {
    @State private var viewModel: RentReportingSetupViewModel
    @State private var confirmingDisconnect = false
    @Environment(\.dismiss) private var dismiss

    init(container: AppContainer) {
        _viewModel = State(initialValue: RentReportingSetupViewModel(container: container))
    }

    var body: some View {
        Form {
            Section {
                PurrNote(mood: .paymentHistory,
                         text: "On-time rent can help your tenants build credit. They choose it themselves, and only on-time months are sent.")
            }
            .inkFormRows()

            if viewModel.overview.isConnected {
                Section {
                    LabeledContent("FrontLobby account", value: viewModel.overview.account ?? "Connected")
                    LabeledContent("Months reported", value: viewModel.overview.monthsSent.formatted())
                    Button("Stop offering it", role: .destructive) { confirmingDisconnect = true }
                        .disabled(viewModel.isWorking)
                } header: {
                    Text("Offered to your tenants")
                } footer: {
                    Text(viewModel.isDemo ? "Demo: nothing is sent to FrontLobby." : "Reports go out once a day, for months that are paid in full by the due date.")
                }
                .inkFormRows()

                Section {
                    if viewModel.overview.enrolled.isEmpty {
                        Text("No one yet. Tenants turn it on in their portal.").foregroundStyle(DS.Colors.textSecondary)
                    }
                    ForEach(viewModel.overview.enrolled) { tenant in
                        LabeledContent(tenant.name, value: "since \(tenant.since.formatted(.dateTime.month(.abbreviated).year()))")
                    }
                } header: {
                    Text("Tenants who opted in")
                } footer: {
                    Text("Only tenants can turn it on or off.")
                }
                .inkFormRows()
            } else {
                Section {
                    TextField("FrontLobby account id or email", text: $viewModel.account)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                } header: {
                    Text("Connect FrontLobby")
                } footer: {
                    Text("FrontLobby reports to Equifax, TransUnion and Landlord Credit Bureau. You need a FrontLobby landlord account. Purrperty only ever sends on-time months, never late or missed rent.")
                }
                .inkFormRows()

                // A real button, not a row that reads like another field.
                Section {
                    DSButton(title: "Offer rent reporting", icon: "chart.line.uptrend.xyaxis",
                             isFullWidth: true, isLoading: viewModel.isWorking) {
                        Task { await viewModel.connect() }
                    }
                    .disabled(viewModel.isWorking || viewModel.account.trimmingCharacters(in: .whitespaces).count < 2)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
        }
        .inkList()
        .navigationTitle("Rent reporting")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .task { await viewModel.load() }
        .confirmationDialog("Stop offering rent reporting?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
            Button("Stop offering it", role: .destructive) { Task { await viewModel.disconnect() } }
        } message: {
            Text("Nothing more will be sent for your tenants. Months already reported stay on their credit files.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }
}

// MARK: - Tenant

@MainActor
@Observable
final class TenantRentReportingViewModel {
    private(set) var status: TenantRentReporting?
    private(set) var isWorking = false
    var isShowingConsent = false
    var confirmingStop = false
    var errorMessage: String?
    private let repository: RentReportingRepositoryProtocol
    let isDemo: Bool

    init(container: AppContainer) {
        repository = container.lifecycle.rentReporting
        isDemo = !container.lifecycle.isLive
    }

    func load() async {
        status = try? await repository.myStatus()
    }

    func start() async {
        await work { try await self.repository.start(consentVersion: RentReportingConsent.version) }
        if errorMessage == nil { isShowingConsent = false }
    }

    func stop() async {
        await work { try await self.repository.stop() }
    }

    private func work(_ action: @escaping () async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do { try await action(); status = try await repository.myStatus() }
        catch { errorMessage = (error as? AppError)?.errorDescription ?? "That didn't work. Try again." }
    }
}

/// The consent, and stopping, for the tenant's Rent page.
struct TenantRentReportingSheets: ViewModifier {
    @Bindable var viewModel: TenantRentReportingViewModel

    func body(content: Content) -> some View {
        content
        .sheet(isPresented: $viewModel.isShowingConsent) {
            RentReportingConsentView(viewModel: viewModel)
        }
        .confirmationDialog("Stop rent reporting?", isPresented: $viewModel.confirmingStop, titleVisibility: .visible) {
            Button("Stop reporting", role: .destructive) { Task { await viewModel.stop() } }
        } message: {
            Text((viewModel.status.map(sentText) ?? "") + " Nothing more will be sent. Months already reported stay on your credit file.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil && !viewModel.isShowingConsent },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }

    private func sentText(_ status: TenantRentReporting) -> String {
        let demo = viewModel.isDemo ? " (Demo: nothing is sent.)" : ""
        guard status.monthsSent > 0, let last = status.lastMonthSent else {
            return "Your first on-time month will be sent after its due date.\(demo)"
        }
        let months = status.monthsSent == 1 ? "1 month" : "\(status.monthsSent) months"
        return "\(months) reported, most recently \(last.formatted(.dateTime.month(.wide).year())).\(demo)"
    }
}

/// What's shared, in plain words, then the tenant's own yes.
struct RentReportingConsentView: View {
    @Bindable var viewModel: TenantRentReportingViewModel
    @State private var agreed = false

    var body: some View {
        PurrSheet(title: "Build credit", mood: .paymentHistory, line: "Your on-time rent can count toward your credit!",
                  actionTitle: "Turn It On", canSubmit: agreed, isWorking: viewModel.isWorking,
                  action: { Task { await viewModel.start() } }) {
            // The whole of what they're agreeing to stays in view.
            VStack(alignment: .leading, spacing: 14) {
                ForEach(RentReportingConsent.points, id: \.self) { point in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "pawprint.fill")
                            .font(DS.Typography.brandFixed(13, weight: .bold))
                            .foregroundStyle(DS.Colors.brandInk)
                            .accessibilityHidden(true)
                        Text(point)
                            .font(DS.Typography.brand(.subheadline))
                            .foregroundStyle(DS.Colors.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .inkPanel(radius: 18)
            InkConsent(text: "I agree to Purrperty sending my on-time rent to FrontLobby for credit reporting", isOn: $agreed)
            if viewModel.isDemo { InkHelp(text: "Demo: nothing is sent to FrontLobby.") }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }
}
