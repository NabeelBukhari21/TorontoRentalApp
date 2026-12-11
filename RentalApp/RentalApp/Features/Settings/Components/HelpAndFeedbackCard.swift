//
//  HelpAndFeedbackCard.swift
//  RentalApp (Purrperty)
//
//  Settings — Where people tell us what's wrong and find the legal pages.
//  Feedback opens an email to the support address with the app version
//  and device filled in, so a tester's note arrives with what we need to
//  reproduce it. Used by the staff Settings and the portal Settings.
//

import SwiftUI
import UIKit

struct HelpAndFeedbackCard: View {

    let configuration: AppConfiguration

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            SettingsSectionCard(title: "Help and feedback") {
                SettingsNavRow(icon: "envelope.fill", title: "Send feedback",
                               subtitle: "Tell us what's broken or confusing", accent: .sky) {
                    if let url = feedbackURL { openURL(url) }
                }
                SettingsRowDivider()
                SettingsNavRow(icon: "doc.text.fill", title: "Terms of Service", accent: .gold) {
                    openURL(configuration.termsURL)
                }
                SettingsRowDivider()
                SettingsNavRow(icon: "hand.raised.fill", title: "Privacy Policy", accent: .mint) {
                    openURL(configuration.privacyPolicyURL)
                }
            }
            Text("Testing with TestFlight? Take a screenshot and tap Share Beta Feedback to send it with a note.")
                .font(DS.Typography.footnote)
                .foregroundStyle(DS.Colors.textSecondary)
                .padding(.horizontal, 4)
        }
    }

    /// mailto: with a subject and the details a bug report needs.
    private var feedbackURL: URL? {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let device = UIDevice.current
        let body = """


        ---
        Purrperty \(version) (\(build)) · \(device.model) · iOS \(device.systemVersion)
        """
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = configuration.supportEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: "Purrperty feedback"),
            URLQueryItem(name: "body", value: body),
        ]
        return components.url
    }
}
