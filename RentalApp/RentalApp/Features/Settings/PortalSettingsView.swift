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
    /// A tab in the vendor portal; a sheet, with a way out, in the tenant's.
    let isSheet: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: PreferencesSettingsViewModel
    private let container: AppContainer

    init(session: AuthSession, container: AppContainer, isSheet: Bool = true,
         onDeleteAccount: @escaping () -> Void, onSignOut: @escaping () -> Void) {
        self.session = session
        self.container = container
        self.onDeleteAccount = onDeleteAccount
        self.onSignOut = onSignOut
        self.isSheet = isSheet
        _viewModel = State(initialValue: PreferencesSettingsViewModel(repository: container.preferences))
    }

    private var isTenant: Bool { session.role == .tenant }

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: DS.Spacing.xl) {
                    header
                    PurrPlayStage(mood: .settings, game: isTenant ? .hearts : .tools, purrSize: 210) {
                        SayBubble { Text("Make it yours, \(session.fullName.split(separator: " ").first.map(String.init) ?? "friend").") }
                    }
                    account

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
            .sakugaScreen()
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        HStack {
            Text("Settings")
                .font(DS.Typography.brand(.title, weight: .bold))
                .foregroundStyle(DS.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if isSheet { InkIconButton(symbol: "checkmark", label: "Done", isHot: true) { dismiss() } }
        }
    }

    /// Who's signed in, and where their details come from.
    private var account: some View {
        InkBannerCard(title: session.role.title) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    DSAvatar(name: session.fullName, size: .large)
                        .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 0) {
                            Text(session.fullName)
                                .font(DS.Typography.brand(.title3, weight: .bold))
                                .foregroundStyle(DS.Colors.textPrimary)
                            SakugaHint(text: isTenant
                                       ? "Your name and contact details are on your lease. To change them, message your landlord."
                                       : "The company that sends you jobs keeps your name and contact details. To change them, message them.", glyph: "i")
                                .padding(.vertical, -10)
                        }
                        Text(session.email)
                            .font(DS.Typography.brand(.subheadline))
                            .foregroundStyle(DS.Colors.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
        }
    }
}
