//
//  PhotoViewer.swift
//  RentalApp (Purrperty)
//
//  Media — A full-screen look at photos: swipe between them, double-tap
//  to zoom, close to go back. Used wherever a row of thumbnails opens.
//

import SwiftUI
import UIKit

/// Which photo to open, for `.fullScreenCover(item:)`.
struct PhotoSelection: Identifiable, Equatable {
    let index: Int
    var id: Int { index }
}

struct PhotoViewer: View {

    let images: [UIImage]
    @State var index: Int

    @Environment(\.dismiss) private var dismiss
    @State private var zoomed = false

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            TabView(selection: $index) {
                ForEach(Array(images.enumerated()), id: \.offset) { offset, image in
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoomed && offset == index ? 2 : 1)
                        .onTapGesture(count: 2) {
                            withAnimation(DS.Motion.smooth) { zoomed.toggle() }
                        }
                        .tag(offset)
                        .accessibilityLabel("Photo \(offset + 1) of \(images.count)")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: images.count > 1 ? .always : .never))
            .onChange(of: index) { zoomed = false }

            HStack {
                Text("\(index + 1) of \(images.count)")
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .padding(.horizontal, DS.Spacing.lg)
        }
    }
}
