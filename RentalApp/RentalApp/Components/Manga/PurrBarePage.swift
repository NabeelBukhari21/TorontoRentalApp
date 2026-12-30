//
//  PurrBarePage.swift
//  RentalApp (Purrperty)
//
//  Components/Manga — A page with nothing on it yet. Instead of a small
//  Purr over a grey sentence: a big one to play with, what lands here, and
//  the one button that starts it.
//

import SwiftUI

struct PurrBarePage: View {
    let mood: PurrMood
    let game: PurrGame
    /// What Purr says.
    let line: String
    let detail: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                PurrPlayStage(mood: mood, game: game, purrSize: 270) {
                    SayBubble { Text(line) }
                }
                .padding(.top, 20)
                SakugaButton(title: actionTitle, symbol: "plus", isFullWidth: true, action: action)
                Text(detail)
                    .font(DS.Typography.brand(.callout))
                    .foregroundStyle(DS.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 28)
        }
        .background(DS.Colors.background)
    }
}
