//
//  CreateTenantView.swift
//  RentalApp (Purrperty)
//
//  Tenants — Create flow, presented as a bottom sheet.
//  Live avatar preview, validated fields, lease term pickers,
//  simulated save with success animation.
//

import SwiftUI

// MARK: - View

struct CreateTenantView: View {

    @State private var viewModel: CreateTenantViewModel
    @Environment(\.dismiss) private var dismiss
    /// Called with the new tenant's id when they tap Done.
    private let onSaved: ((String) -> Void)?
    private let doneTitle: String

    /// Builds against the app's shared graph.
    init() {
        self.init(container: .shared)
    }

    /// `prefill` starts the form from what's known (an approved application);
    /// `onSaved` lets the caller carry on, e.g. into the lease builder.
    init(container: AppContainer, prefill: TenantPrefill? = nil, doneTitle: String = "Done",
         onSaved: ((String) -> Void)? = nil) {
        _viewModel = State(initialValue: CreateTenantViewModel(repository: container.tenants, sync: container.sync, prefill: prefill))
        self.onSaved = onSaved
        self.doneTitle = doneTitle
    }

    var body: some View {
        DSModalCard(title: "New Tenant", subtitle: "Add a tenant to your portfolio") {
            if viewModel.isSaved {
                savedContent
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                formContent
                    .transition(.opacity)
            }
        }
        .animation(DS.Motion.smooth, value: viewModel.isSaved)
        .task { await viewModel.load() }
    }

    // MARK: Form

    private var formContent: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: DS.Spacing.lg) {

                // Live avatar preview.
                VStack(spacing: DS.Spacing.sm) {
                    DSAvatar(name: viewModel.name.isEmpty ? "New Tenant" : viewModel.name, size: .large)
                        .animation(DS.Motion.smooth, value: viewModel.name)

                    Text(viewModel.name.isEmpty ? "New Tenant" : viewModel.name)
                        .font(DS.Typography.headline)
                        .foregroundStyle(DS.Colors.textPrimary)
                        .contentTransition(.opacity)
                }
                .padding(.top, DS.Spacing.sm)

                DSTextField(
                    label: "Full name",
                    placeholder: "e.g. Maya Rodriguez",
                    text: $viewModel.name,
                    icon: "person.fill"
                )

                DSTextField(
                    label: "Email",
                    placeholder: "tenant@email.com",
                    text: $viewModel.email,
                    icon: "envelope.fill",
                    keyboardType: .emailAddress
                )

                DSTextField(
                    label: "Phone",
                    placeholder: "(416) 555-0100",
                    text: $viewModel.phone,
                    icon: "phone.fill",
                    keyboardType: .phonePad
                )

                DSDropdown(
                    label: "Property",
                    options: viewModel.propertyNames,
                    selection: $viewModel.property,
                    placeholder: "Choose a property"
                ) { $0 }

                // Only vacant units: a tenant moves into an empty home.
                DSDropdown(
                    label: "Unit",
                    options: viewModel.unitsInProperty,
                    selection: $viewModel.unit,
                    placeholder: viewModel.property == nil ? "Choose a property first" : "Choose a vacant unit"
                ) { unit in
                    "\(unit.unitName) · \(unit.bedrooms == 0 ? "Studio" : "\(unit.bedrooms) bd")"
                }
                .disabled(viewModel.property == nil)

                DSTextField(
                    label: "Monthly rent",
                    placeholder: "Asking rent",
                    text: $viewModel.rent,
                    icon: DS.Icons.payment,
                    keyboardType: .numberPad
                )

                // Lease term.
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Text("Lease term")
                        .font(DS.Typography.subheadline)
                        .foregroundStyle(DS.Colors.textSecondary)

                    HStack(spacing: DS.Spacing.md) {
                        datePicker(label: "Starts", selection: $viewModel.leaseStart)
                        datePicker(label: "Ends", selection: $viewModel.leaseEnd)
                    }
                }

                if let error = viewModel.saveError {
                    Label(error.errorDescription ?? "Couldn't add the tenant.", systemImage: "exclamationmark.triangle.fill")
                        .font(DS.Typography.footnote)
                        .foregroundStyle(DS.Colors.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                DSButton(
                    title: "Add Tenant",
                    icon: "person.badge.plus",
                    variant: .primary,
                    size: .large,
                    isFullWidth: true,
                    isLoading: viewModel.isSaving
                ) {
                    Task { await viewModel.save() }
                }
                .disabled(!viewModel.canSave)
                .animation(DS.Motion.gentle, value: viewModel.canSave)
                .padding(.top, DS.Spacing.sm)
            }
            .padding(.horizontal, DS.Spacing.xl)
            .padding(.bottom, DS.Spacing.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func datePicker(label: String, selection: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(label)
                .font(DS.Typography.caption)
                .foregroundStyle(DS.Colors.textTertiary)

            DatePicker("", selection: selection, displayedComponents: .date)
                .labelsHidden()
                .tint(DS.Colors.brand)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                .fill(DS.Colors.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                .strokeBorder(DS.Colors.outline, lineWidth: 1)
        )
    }

    // MARK: Saved

    private var savedContent: some View {
        VStack(spacing: DS.Spacing.xl) {
            Spacer()

            PurrMascot(mood: .keysReady, size: 150)

            VStack(spacing: DS.Spacing.xs) {
                Text("\(viewModel.name) added")
                    .font(DS.Typography.title3)
                    .foregroundStyle(DS.Colors.textPrimary)

                Text(viewModel.unit.map { "Moving into \($0.unitName), \($0.propertyName)" } ?? "")
                    .font(DS.Typography.footnote)
                    .foregroundStyle(DS.Colors.textSecondary)
            }

            DSButton(title: doneTitle, variant: .primary, size: .large, isFullWidth: true) {
                if let id = viewModel.savedTenantID { onSaved?(id) }
                dismiss()
            }
            .padding(.horizontal, DS.Spacing.xl)

            Spacer()
        }
        .padding(DS.Spacing.xl)
    }
}

// MARK: - Previews

#Preview("Create Tenant") {
    CreateTenantView()
}
