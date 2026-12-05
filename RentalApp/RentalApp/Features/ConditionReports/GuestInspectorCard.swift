//
//  GuestInspectorCard.swift
//  RentalApp (Purrperty)
//
//  Condition reports — Send an open report to someone outside the team
//  (Premium). They get a one-time web link, fill in each room's condition,
//  and the report comes back here to review, add photos and sign.
//

import SwiftUI

struct GuestInspectorCard: View {
    let reportID: String
    @Environment(\.container) private var container
    @State private var link: SharedLink?
    @State private var working = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack {
                Text("Guest inspector").font(DS.Typography.brand(.headline, weight: .bold))
                Spacer()
                InkChip(text: "Premium", style: .gold)
            }
            Text("Someone outside your team can fill in this report from a link that works once, for 7 days. You review, add photos and sign it after.")
                .font(.subheadline).foregroundStyle(DS.Colors.textSecondary)
            if let link {
                if link.isLive {
                    ShareLink(item: link.url, message: Text("Here's the condition report to fill in. The link works once.")) {
                        Label("Send the link", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Label("Demo: the link works once the backend is connected.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(DS.Colors.textSecondary)
                }
            } else {
                Button {
                    container.premium.require(.guestInspectors) { Task { await makeLink() } }
                } label: {
                    Label("Make a guest link", systemImage: "link.badge.plus")
                }
                .disabled(working)
            }
            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(DS.Colors.brandInk)
            }
        }
        .padding(DS.Spacing.lg)
        .inkPanel(radius: 18, lift: .soft)
    }

    private func makeLink() async {
        working = true
        defer { working = false }
        do { link = try await container.team.guestInspectionLink(reportID: reportID) }
        catch { errorMessage = (error as? AppError)?.errorDescription ?? "Couldn't make the link." }
    }
}
