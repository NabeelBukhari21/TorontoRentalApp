//
//  PortalSettingsView.swift
//  RentalApp (Purrperty)
//
//  Settings — The tenant's and the vendor's own settings: who they're
//  signed in as, the alerts that matter to them, and how the app looks.
//  Built from the staff settings pieces; notification wording fits the
//  role, and Home's staff-only options are left out.
//

import SwiftUI

@MainActor
struct PortalSettingsView: View {

    let session: AuthSession
    let onDeleteAccount: () -> Void
    let onSignOut: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: PreferencesSettingsViewModel
    private let container: AppContainer

    init(session: AuthSession, container: AppContainer,
         onDeleteAccount: @escaping () -> Void, onSignOut: @escaping () -> Void) {
        self.session = session
        self.container = container
        self.onDeleteAccount = onDeleteAccount
        self.onSignOut = onSignOut
        _viewModel = State(initialValue: PreferencesSettingsViewModel(repository: container.preferences))
    }

    private var isTenant: Bool { session.role == .tenant }

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: DS.Spacing.lg) {
                    // Who's signed in.
                    HStack(spacing: DS.Spacing.md) {
                        DSAvatar(name: session.fullName, size: .large)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(session.fullName)
                                .font(DS.Typography.brand(.title3, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                            Text(session.email)
                                .font(DS.Typography.footnote)
                                .foregroundStyle(DS.Colors.textSecondary)
                            InkChip(text: session.role.title)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(DS.Spacing.lg)
                    .inkPanel()

                    Text(isTenant
                         ? "Your name and contact details are on your lease. To change them, message your landlord."
                         : "Your name and contact details come from the company that sends you jobs. To change them, message them.")
                        .font(DS.Typography.footnote)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)

                    // Alerts, worded for the role.
                    SettingsSectionCard(title: "Notifications") {
                        SettingsToggleRow(
                            icon: DS.Icons.maintenance,
                            title: isTenant ? "Repairs" : "New jobs",
                            subtitle: isTenant ? "Updates on what you reported, and visits" : "Jobs sent to you, and changes to visits",
                            accent: .cherry, isOn: $viewModel.notifyUrgentMaintenance
                        )
                        SettingsRowDivider()
                        if isTenant {
                            SettingsToggleRow(
                                icon: DS.Icons.payment, title: "Rent",
                                subtitle: "Reminders before rent is due, and receipts",
                                accent: .mint, isOn: $viewModel.notifyPayments
                            )
                            SettingsRowDivider()
                        }
                        SettingsToggleRow(
                            icon: DS.Icons.messages, title: "Messages",
                            accent: .sky, isOn: $viewModel.notifyMessages
                        )
                        if isTenant {
                            SettingsRowDivider()
                            SettingsToggleRow(
                                icon: DS.Icons.lease, title: "Lease and signatures",
                                subtitle: "Documents to sign, renewals, insurance reminders",
                                isOn: $viewModel.notifyLeaseEvents
                            )
                        }
                    }

                    Text("Appearance").dsOverline()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                    SettingsAppearancePage(container: container, showsHomeOptions: false)

                    HelpAndFeedbackCard(configuration: container.configuration)

                    // Account.
                    VStack(spacing: DS.Spacing.md) {
                        DSButton(title: "Sign Out", icon: "rectangle.portrait.and.arrow.right",
                                 variant: .secondary, isFullWidth: true) {
                            dismiss()
                            onSignOut()
                        }
                        Button("Delete Account", role: .destructive) {
                            dismiss()
                            onDeleteAccount()
                        }
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .frame(minHeight: 44)
                    }
                    .padding(.top, DS.Spacing.sm)
                }
                .padding(DS.Spacing.lg)
                .padding(.bottom, DS.Spacing.huge)
            }
            .background(DS.Colors.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
