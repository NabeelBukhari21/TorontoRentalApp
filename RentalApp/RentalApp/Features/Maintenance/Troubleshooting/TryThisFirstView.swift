//
//  TryThisFirstView.swift
//  RentalApp (Purrperty)
//
//  Maintenance — What Purr suggests before a tenant's request is sent:
//  the Home Guide's answer (or Purr's, from the guide), then a few safe
//  checks. Sending anyway is always one tap away.
//

import SwiftUI

struct TryThisFirstView: View {
    let tips: RepairTroubleshooting
    let onFixed: () -> Void
    let onSend: () -> Void

    var body: some View {
        Form {
            Section {
                PurrNote(mood: .dailyTip, text: "Before this goes to your landlord, a quick thing or two to try. If it doesn't help, send it.")
            }
            .inkFormRows()

            if let entry = tips.guideEntry {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(entry.title).font(DS.Typography.brand(.headline, weight: .bold))
                        Text(tips.purrText ?? entry.body).font(.subheadline)
                    }
                } header: {
                    Text("From your Home Guide")
                } footer: {
                    if tips.purrText != nil { Text("Purr wrote this from your Home Guide.") }
                }
                .inkFormRows()
            }

            if !tips.safeChecks.isEmpty {
                Section("Safe things to check") {
                    ForEach(tips.safeChecks, id: \.self) { check in
                        Label(check, systemImage: "checkmark.circle").font(.subheadline)
                    }
                }
                .inkFormRows()
            }

            Section {
                Button(action: onSend) {
                    Label("Still need help: send it", systemImage: "paperplane.fill")
                        .font(DS.Typography.brand(.headline, weight: .bold))
                }
                Button("That fixed it", systemImage: "hand.thumbsup", action: onFixed)
            } footer: {
                Text("If anything smells of gas, sparks, smokes or floods, leave and call 911 first.")
            }
            .inkFormRows()
        }
        .inkList()
        .navigationTitle("Try this first")
        .navigationBarTitleDisplayMode(.inline)
    }
}
