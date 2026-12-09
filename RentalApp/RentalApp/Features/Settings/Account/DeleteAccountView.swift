//
//  DeleteAccountView.swift
//  RentalApp (Purrperty)
//
//  Features/Settings — Delete your account, from inside the app (App Store
//  Guideline 5.1.1(v)). Reachable from Settings for staff and from the
//  Account menu in the tenant and vendor portals.
//
//  The server says what goes (AccountDeletionPreview); the screen lists it
//  in plain words and asks for the word DELETE, so a stray tap can't.
//

import Observation
import OSLog
import SwiftUI

@MainActor
@Observable
final class DeleteAccountViewModel {

    enum Phase: Equatable {
        case loading
        case ready(AccountDeletionPreview)
        case failed(AppError)
    }

    private(set) var phase: Phase = .loading
    private(set) var isDeleting = false
    private(set) var deleteError: String?
    var typed = ""

    private let session: SessionViewModel

    init(session: SessionViewModel) {
        self.session = session
    }

    var canDelete: Bool {
        guard case .ready = phase else { return false }
        return !isDeleting
            && typed.trimmingCharacters(in: .whitespaces).uppercased() == AccountDeletionPreview.confirmationWord
    }

    func load() async {
        phase = .loading
        do {
            phase = .ready(try await session.accountDeletionPreview())
        } catch {
            AppLog.app.failure("Couldn't load account deletion preview", error: error)
            phase = .failed(AppError.from(error))
        }
    }

    /// Returns true once the account is gone (the session has moved on).
    func delete() async -> Bool {
        guard canDelete else { return false }
        isDeleting = true
        deleteError = nil
        defer { isDeleting = false }
        do {
            try await session.deleteAccount()
            return true
        } catch {
            AppLog.app.failure("Account deletion failed", error: error)
            deleteError = AppError.from(error).errorDescription ?? "Your account couldn't be deleted. Try again."
            return false
        }
    }
}

struct DeleteAccountView: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(\.feedback) private var feedback
    @State private var viewModel: DeleteAccountViewModel
    @FocusState private var fieldFocused: Bool

    init(session: SessionViewModel) {
        _viewModel = State(initialValue: DeleteAccountViewModel(session: session))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                    PurrMascot(mood: .deleteAccount, size: 120)
                        .frame(maxWidth: .infinity)

                    switch viewModel.phase {
                    case .loading:
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.xl)
                    case .failed(let error):
                        DSErrorView(error: error, retry: { await viewModel.load() }, mood: .error)
                    case .ready(let preview):
                        consequences(preview)
                        confirmation
                    }
                }
                .padding(DS.Spacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Delete Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(viewModel.isDeleting)
                }
            }
            .interactiveDismissDisabled(viewModel.isDeleting)
            .task { await viewModel.load() }
        }
        .tint(DS.Colors.brand)
    }

    private func consequences(_ preview: AccountDeletionPreview) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text("What happens")
                    .font(DS.Typography.headline)
                    .foregroundStyle(DS.Colors.textPrimary)
                ForEach(preview.consequences, id: \.self) { line in
                    Label {
                        Text(line)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Colors.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundStyle(DS.Colors.danger)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var confirmation: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Text("Type \(AccountDeletionPreview.confirmationWord) to confirm")
                .font(DS.Typography.subheadline)
                .foregroundStyle(DS.Colors.textSecondary)
            TextField(AccountDeletionPreview.confirmationWord, text: $viewModel.typed)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($fieldFocused)
                .submitLabel(.done)
                .padding(DS.Spacing.md)
                .background(DS.Colors.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
                .accessibilityLabel("Type \(AccountDeletionPreview.confirmationWord) to confirm")

            if let error = viewModel.deleteError {
                Text(error)
                    .font(DS.Typography.footnote)
                    .foregroundStyle(DS.Colors.danger)
            }

            DSButton(title: "Delete My Account", icon: "trash", variant: .destructive,
                     isFullWidth: true, isLoading: viewModel.isDeleting) {
                fieldFocused = false
                Task {
                    if await viewModel.delete() == false {
                        feedback?.play(.error)
                    }
                }
            }
            .disabled(!viewModel.canDelete)
        }
    }
}
