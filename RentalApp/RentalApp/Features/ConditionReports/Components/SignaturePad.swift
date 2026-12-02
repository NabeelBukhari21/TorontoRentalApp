//
//  SignaturePad.swift
//  RentalApp (Purrperty)
//
//  Condition Reports — Sign with a finger, and the sheet that wraps it:
//  your typed name, the drawn signature, and a plain statement of what
//  signing means. The drawing becomes a PNG that's stored with the report.
//

import SwiftUI

/// Strokes drawn with a finger, on paper with an ink edge.
struct SignaturePad: View {

    @Binding var strokes: [[CGPoint]]
    @State private var current: [CGPoint] = []

    static let size = CGSize(width: 340, height: 150)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(DS.Ink.paper)
            // The line people sign on.
            Rectangle()
                .fill(DS.Ink.tone)
                .frame(height: 2)
                .padding(.horizontal, 20)
                .offset(y: 38)
            if strokes.isEmpty && current.isEmpty {
                Text("Sign here")
                    .font(DS.Typography.brand(.headline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textTertiary)
            }
            SignatureStrokes(strokes: strokes + [current])
                .stroke(DS.Ink.line, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .frame(height: Self.size.height)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 2.5))
        .contentShape(Rectangle())
        // Wins over the sheet's scrolling while someone signs.
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { current.append($0.location) }
                .onEnded { _ in
                    if current.count > 1 { strokes.append(current) }
                    current = []
                }
        )
        .accessibilityElement()
        .accessibilityLabel("Signature pad")
        .accessibilityValue(strokes.isEmpty ? "Empty" : "Signed")
    }

    /// The signature as a PNG, black ink on white, cropped to the ink.
    /// Sized from the strokes themselves, not the pad, so a layout that
    /// hasn't settled can't distort it.
    @MainActor
    static func png(of strokes: [[CGPoint]]) -> Data? {
        let points = strokes.flatMap { $0 }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return nil }
        let pad: CGFloat = 8
        let size = CGSize(width: max(maxX - minX, 1) + pad * 2, height: max(maxY - minY, 1) + pad * 2)
        let shifted = strokes.map { $0.map { CGPoint(x: $0.x - minX + pad, y: $0.y - minY + pad) } }
        let view = SignatureStrokes(strokes: shifted)
            .stroke(Color.black, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            .frame(width: size.width, height: size.height)
            .background(Color.white)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.uiImage?.pngData()
    }
}

struct SignatureStrokes: Shape {
    let strokes: [[CGPoint]]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for stroke in strokes where stroke.count > 1 {
            path.move(to: stroke[0])
            for point in stroke.dropFirst() { path.addLine(to: point) }
        }
        return path
    }
}

// MARK: - Sign sheet

/// Name, signature, and what signing means.
struct SignReportSheet: View {

    let title: String
    /// What the person is agreeing to, in plain words.
    let statement: String
    var suggestedName: String = ""
    /// Tenants may add comments (e.g. damage that was already there).
    var allowsComments = false
    /// Signing a document: the person must agree to sign electronically.
    var requiresConsent = false
    let onSign: (_ name: String, _ comments: String?, _ signature: Data) async -> Bool

    @State private var name = ""
    @State private var comments = ""
    @State private var strokes: [[CGPoint]] = []
    @State private var isSigning = false
    @State private var hasConsented = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.feedback) private var feedback

    private var canSign: Bool {
        !isSigning && !name.trimmingCharacters(in: .whitespaces).isEmpty && !strokes.isEmpty
            && (!requiresConsent || hasConsented)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                    Text(statement)
                        .font(DS.Typography.brand(.subheadline, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)

                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text("FULL NAME").dsOverline()
                        TextField("Your full name", text: $name)
                            .textContentType(.name)
                            .font(DS.Typography.brand(.body, weight: .medium))
                            .padding(.horizontal, DS.Spacing.lg)
                            .frame(height: 52)
                            .inkPanel(radius: 14, lift: .soft, line: 2.5, drop: CGSize(width: 3, height: 4))
                    }

                    if allowsComments {
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Text("COMMENTS").dsOverline()
                            TextField("Anything you disagree with, or that was already there", text: $comments, axis: .vertical)
                                .lineLimit(3...6)
                                .font(DS.Typography.brand(.body, weight: .medium))
                                .padding(DS.Spacing.md)
                                .inkPanel(radius: 14, lift: .soft, line: 2.5, drop: CGSize(width: 3, height: 4))
                        }
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        HStack {
                            Text("SIGNATURE").dsOverline()
                            Spacer()
                            if !strokes.isEmpty {
                                Button("Clear") { strokes = [] }
                                    .font(DS.Typography.brand(.caption, weight: .bold))
                                    .foregroundStyle(DS.Colors.brandInk)
                            }
                        }
                        SignaturePad(strokes: $strokes)
                    }

                    if requiresConsent {
                        Toggle(isOn: $hasConsented) {
                            Text("I agree to sign this electronically, and that my electronic signature is as valid as one on paper.")
                                .font(DS.Typography.brand(.subheadline, weight: .medium))
                                .foregroundStyle(DS.Ink.line)
                        }
                        .tint(DS.Colors.brand)
                    }

                    DSButton(title: isSigning ? "Signing…" : "Sign", icon: "signature", isFullWidth: true, isLoading: isSigning) {
                        sign()
                    }
                    .disabled(!canSign)
                }
                .padding(DS.Spacing.lg)
            }
            .background(DS.Colors.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { if name.isEmpty { name = suggestedName } }
        }
    }

    private func sign() {
        guard canSign, let png = SignaturePad.png(of: strokes) else { return }
        isSigning = true
        Task {
            let note = comments.trimmingCharacters(in: .whitespacesAndNewlines)
            if await onSign(name.trimmingCharacters(in: .whitespaces), note.isEmpty ? nil : note, png) {
                feedback?.play(.stamp)
                dismiss()
            }
            isSigning = false
        }
    }
}
