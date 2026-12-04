//
//  RequestVideoView.swift
//  RentalApp (Purrperty)
//
//  Maintenance — The request's video, inline. It never plays on its own:
//  the viewer presses play.
//

import SwiftUI
import AVKit

struct RequestVideoView: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
            .accessibilityLabel("Video of the problem")
            .onAppear { if player == nil { player = AVPlayer(url: url) } }
            .onDisappear { player?.pause() }
    }
}
