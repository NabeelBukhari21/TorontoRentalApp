//
//  NewEnvelopeView.swift
//  RentalApp (Purrperty)
//
//  Signatures — Send a PDF to sign: who signs and in what order, a note,
//  and how often to remind them. Other features (the lease builder) open
//  this prefilled with their own document.
//

import SwiftUI
import UniformTypeIdentifiers

struct NewEnvelopeView: View {

    @State private var viewModel: NewEnvelopeViewModel
    @State private var isPicking = false
    @State private var isChoosingTenant = false
    let onSent: (EnvelopeDetail) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.feedback) private var feedback

    init(container: AppContainer, prefill: EnvelopeDraft? = nil, onSent: @escaping (EnvelopeDetail) -> Void) {
        _viewModel = State(initialValue: NewEnvelopeViewModel(container: container, prefill: prefill))
        self.onSent = onSent
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { isPicking = true } label: {
                        Label(viewModel.fileName ?? "Choose a PDF", systemImage: viewModel.pdf == nil ? "doc.badge.plus" : "doc.fill")
                    }
                    TextField("Title", text: $viewModel.title)
                    TextField("A note for the signers (optional)", text: $viewModel.message, axis: .vertical)
                        .lineLimit(2...5)
                } header: {
                    Text("Document")
                }
                .inkFormRows()

                Section {
                    ForEach($viewModel.signers) { $signer in
                        SignerEditor(signer: $signer, position: (viewModel.signers.firstIndex(of: signer) ?? 0) + 1)
                    }
                    .onMove { viewModel.signers.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { viewModel.signers.remove(atOffsets: $0) }
                    Menu {
                        Button("A tenant", systemImage: "person.fill") { isChoosingTenant = true }
                        if viewModel.session != nil {
                            Button("Me", systemImage: "person.crop.circle") { viewModel.addMe() }
                        }
                        Button("Someone else", systemImage: "person.badge.plus") { viewModel.addSomeoneElse() }
                    } label: {
                        Label("Add a signer", systemImage: "plus")
                    }
                } header: {
                    Text("Signers, in order")
                } footer: {
                    Text("Each person signs after the one above. Tenants sign in their portal; anyone else gets a link by email.")
                }
                .inkFormRows()

                Section {
                    Stepper(value: $viewModel.reminderEveryDays, in: 0...14) {
                        Text(viewModel.reminderEveryDays == 0 ? "No reminders" : "Remind every \(viewModel.reminderEveryDays) day\(viewModel.reminderEveryDays == 1 ? "" : "s")")
                    }
                } footer: {
                    Text("Up to five reminders, by email, to whoever's turn it is.")
                }
                .inkFormRows()

                if let problem = viewModel.problem, viewModel.pdf != nil || !viewModel.signers.isEmpty {
                    Section {
                        Label(problem, systemImage: "exclamationmark.circle")
                            .foregroundStyle(DS.Colors.brandInk)
                    }
                    .inkFormRows()
                }
            }
            .inkList()
            .environment(\.editMode, .constant(viewModel.signers.count > 1 ? .active : .inactive))
            .navigationTitle("Send to sign")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        Task {
                            if let sent = await viewModel.send() {
                                feedback?.play(.drop)
                                dismiss()
                                onSent(sent)
                            }
                        }
                    }
                    .disabled(viewModel.problem != nil || viewModel.isSending)
                }
            }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: [.pdf]) { result in
                if case .success(let url) = result { viewModel.pick(url) }
            }
            .sheet(isPresented: $isChoosingTenant) {
                TenantPicker(tenants: viewModel.tenants) { viewModel.add($0) }
                    .task { await viewModel.loadTenants() }
            }
            .alert("Something went wrong", isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
    }
}

/// One signer: name and role; email for people without the app.
private struct SignerEditor: View {
    @Binding var signer: SignerDraft
    let position: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(position).")
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
                TextField("Name", text: $signer.name)
                    .font(DS.Typography.brand(.headline, weight: .semibold))
                Picker("Role", selection: $signer.role) {
                    ForEach([Domain.SignatureSigner.Role.landlord, .tenant, .guarantor, .witness, .other]) { role in
                        Text(role.title).tag(role)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            if signer.tenantID != nil {
                Label("Signs in their tenant portal", systemImage: "iphone")
                    .font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            } else if signer.userID != nil {
                Label("Signs in this app", systemImage: "iphone")
                    .font(DS.Typography.brand(.caption, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            } else {
                TextField("Email", text: $signer.email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }
    }
}

/// Picks a tenant to sign.
private struct TenantPicker: View {
    let tenants: [Tenant]
    let onPick: (Tenant) -> Void
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var shown: [Tenant] {
        search.isEmpty ? tenants : tenants.filter { $0.name.localizedCaseInsensitiveContains(search) || $0.unitName.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List(shown) { tenant in
                Button {
                    onPick(tenant)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tenant.name).font(DS.Typography.brand(.headline, weight: .semibold)).foregroundStyle(DS.Ink.line)
                        Text("\(tenant.unitName) · \(tenant.propertyName)").font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
                    }
                }
                .inkFormRows()
            }
            .inkList()
            .overlay { if tenants.isEmpty { ProgressView() } }
            .searchable(text: $search)
            .navigationTitle("Choose a tenant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
