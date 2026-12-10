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

/// The tenant home owns the view model and loads it with the page.
struct TenantRentReportingSection: View {
    @Bindable var viewModel: TenantRentReportingViewModel

    var body: some View {
        Group {
            if let status = viewModel.status, status.isOffered || status.enrollment != nil {
                Section {
                    if let enrollment = status.enrollment {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("On since \(enrollment.consentedAt.formatted(.dateTime.month(.wide).year()))")
                                Text(sentText(status)).font(.caption).foregroundStyle(DS.Colors.textSecondary)
                            }
                        } icon: {
                            Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(DS.Colors.success)
                        }
                        Button("Stop reporting", role: .destructive) { viewModel.confirmingStop = true }
                            .disabled(viewModel.isWorking)
                    } else {
                        Button {
                            viewModel.isShowingConsent = true
                        } label: {
                            Label("Build credit with on-time rent", systemImage: "chart.line.uptrend.xyaxis")
                                .font(DS.Typography.brand(.headline, weight: .bold))
                        }
                    }
                } header: {
                    Text("Rent reporting")
                } footer: {
                    Text(status.enrollment == nil
                         ? "Optional and free. Only months you pay on time are sent to \(status.providerName)."
                         : "Only months you pay in full by the due date are sent. You can stop any time.")
                }
                .inkFormRows()
            }
        }
        .sheet(isPresented: $viewModel.isShowingConsent) {
            NavigationStack { RentReportingConsentView(viewModel: viewModel) }
        }
        .confirmationDialog("Stop rent reporting?", isPresented: $viewModel.confirmingStop, titleVisibility: .visible) {
            Button("Stop reporting", role: .destructive) { Task { await viewModel.stop() } }
        } message: {
            Text("Nothing more will be sent. Months already reported stay on your credit file.")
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
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                PurrNote(mood: .paymentHistory, text: "Paying rent on time is a good habit. This lets it count toward your credit.")
            }
            .inkFormRows()
            Section("How it works") {
                ForEach(RentReportingConsent.points, id: \.self) { point in
                    Label(point, systemImage: "checkmark.circle").font(.subheadline)
                }
            }
            .inkFormRows()
            Section {
                Toggle("I agree to Purrperty sending my on-time rent to FrontLobby for credit reporting", isOn: $agreed)
                Button {
                    Task { await viewModel.start() }
                } label: {
                    Text("Turn on rent reporting").font(DS.Typography.brand(.headline, weight: .bold))
                }
                .disabled(!agreed || viewModel.isWorking)
            } footer: {
                if viewModel.isDemo { Text("Demo: nothing is sent to FrontLobby.") }
            }
            .inkFormRows()
        }
        .inkList()
        .navigationTitle("Rent reporting")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
    }
}
