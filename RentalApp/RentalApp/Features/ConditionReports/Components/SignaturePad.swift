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
    @State private var hasSigned = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.feedback) private var feedback

    private var hasName: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }
    private var canSign: Bool {
        !isSigning && hasName && !strokes.isEmpty && (!requiresConsent || hasConsented)
    }

    /// The next thing to do, so a quiet button explains itself.
    private var line: String {
        if !hasName { return "Start with your full name." }
        if strokes.isEmpty { return "Draw your signature. Claws in, I promise." }
        if requiresConsent && !hasConsented { return "Lovely! Now press the paw to agree." }
        return "Ready. Hold the button to sign!"
    }

    var body: some View {
        PurrSheetPage(title: title, mood: canSign ? .clapping : .signLease, line: line) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    InkLabel(text: "Your signature")
                    Spacer()
                    if !strokes.isEmpty {
                        Button("Clear") { withAnimation(DS.Motion.snappy) { strokes = [] } }
                            .font(DS.Typography.brand(.subheadline, weight: .bold))
                            .foregroundStyle(DS.Colors.brandInk)
                            .frame(minWidth: 44, minHeight: 44)
                            .padding(.vertical, -12)
                    }
                }
                SignaturePad(strokes: $strokes)
            }
            InkField(label: "Full name") {
                TextField("Your full name", text: $name).textContentType(.name)
            }
            if allowsComments {
                InkField(label: "Comments", help: "Anything you disagree with, or that was already there.") {
                    TextField("Comments", text: $comments, prompt: Text("Optional"), axis: .vertical).lineLimit(2...6)
                }
            }
            if requiresConsent {
                InkConsent(text: "I agree to sign this electronically, and that my electronic signature is as valid as one on paper.",
                           isOn: $hasConsented)
            }
            Text(statement)
                .font(DS.Typography.brand(.footnote))
                .foregroundStyle(DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } footer: {
            HoldToSignButton(isEnabled: canSign, isWorking: isSigning, action: sign)
        }
        .overlay { if hasSigned { SignedCelebration() } }
        .interactiveDismissDisabled(isSigning)
        .onAppear { if name.isEmpty { name = suggestedName } }
    }

    private func sign() {
        guard canSign, let png = SignaturePad.png(of: strokes) else { return }
        isSigning = true
        Task {
            let note = comments.trimmingCharacters(in: .whitespacesAndNewlines)
            if await onSign(name.trimmingCharacters(in: .whitespaces), note.isEmpty ? nil : note, png) {
                feedback?.play(.celebrate)
                withAnimation(.easeOut(duration: 0.15)) { hasSigned = true }
                try? await Task.sleep(for: .seconds(1.9))
                dismiss()
            }
            isSigning = false
        }
    }
}
