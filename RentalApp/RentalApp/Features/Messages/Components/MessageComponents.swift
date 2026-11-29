//
//  MessageComponents.swift
//  RentalApp (Purrperty)
//
//  Messages — Bubbles, typing indicator, attachments, receipts and
//  date separators.
//

import SwiftUI

// MARK: - Chat Bubble

struct ChatBubble: View {

    let message: ChatMessage
    var senderName: String = ""

    var body: some View {
        HStack(alignment: .bottom, spacing: DS.Spacing.sm) {
            if message.isMine { Spacer(minLength: 48) }

            if !message.isMine {
                DSAvatar(name: senderName, size: .small)
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2))
            }

            VStack(alignment: message.isMine ? .trailing : .leading, spacing: 3) {
                // Attachment.
                if let attachment = message.attachment {
                    ChatAttachmentView(attachment: attachment, isMine: message.isMine)
                }

                // Text: a shout when it's urgent, a speech bubble otherwise.
                if !message.text.isEmpty {
                    if isShout {
                        ShoutBubble { Text(message.text) }
                            .padding(.vertical, 4)
                    } else {
                        Text(message.text)
                            .font(DS.Typography.brandFixed(15, weight: .medium))
                            .foregroundStyle(message.isMine ? DS.Colors.textOnBrand : DS.Colors.textPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(ChatSpeechShape(isMine: message.isMine).fill(message.isMine ? DS.Colors.brand : DS.Ink.paper))
                            .overlay(ChatSpeechShape(isMine: message.isMine).stroke(DS.Ink.line, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round)))
                            .padding(.bottom, 8)
                    }
                }

                // Time + receipt.
                HStack(spacing: 3) {
                    Text(message.time)
                        .font(DS.Typography.brandFixed(9.5, weight: .medium))
                        .foregroundStyle(DS.Colors.textTertiary)

                    if message.isMine {
                        MessageReceipt(status: message.status)
                    }
                }
            }

            if !message.isMine { Spacer(minLength: 48) }
        }
        .frame(maxWidth: .infinity, alignment: message.isMine ? .trailing : .leading)
        .transition(
            .asymmetric(
                insertion: .scale(scale: 0.8, anchor: message.isMine ? .bottomTrailing : .bottomLeading)
                    .combined(with: .opacity),
                removal: .opacity
            )
        )
    }

    /// A tenant's urgent message is drawn as a shout.
    private var isShout: Bool { !message.isMine && ChatCues.isUrgent(message.text) }
}

// MARK: - Receipt

struct MessageReceipt: View {

    let status: MessageStatus

    var body: some View {
        Group {
            switch status {
            case .sending:
                Image(systemName: "clock")
                    .foregroundStyle(DS.Colors.textTertiary)
            case .sent:
                Image(systemName: "checkmark")
                    .foregroundStyle(DS.Colors.textTertiary)
            case .read:
                HStack(spacing: -3) {
                    Image(systemName: "checkmark")
                    Image(systemName: "checkmark")
                }
                .foregroundStyle(DS.Colors.brand)
            }
        }
        .font(DS.Typography.brandFixed(8.5, weight: .bold))
        .contentTransition(.symbolEffect(.replace))
    }
}

// MARK: - Attachment View

struct ChatAttachmentView: View {

    let attachment: ChatAttachment
    let isMine: Bool

    var body: some View {
        switch attachment {
        case .photo(let paletteIndex):
            ZStack(alignment: .bottomTrailing) {
                PropertyPalettes.gradient(paletteIndex)

                Canvas { context, size in
                    // Simple "photo" texture — soft light blobs.
                    for i in 0..<4 {
                        let x = size.width * (0.2 + Double(i) * 0.22)
                        let y = size.height * (i % 2 == 0 ? 0.3 : 0.6)
                        let rect = CGRect(x: x, y: y, width: 26, height: 26)
                        context.fill(
                            Path(ellipseIn: rect),
                            with: .color(DS.Colors.onFixedColor.opacity(0.18))
                        )
                    }
                }

                Image(systemName: DS.Icons.camera)
                    .font(DS.Typography.brandFixed(20, weight: .medium))
                    .foregroundStyle(DS.Colors.onFixedColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Text("Photo")
                    .font(DS.Typography.brandFixed(9, weight: .semibold))
                    .foregroundStyle(DS.Colors.onFixedColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(DS.Colors.mediaBackground.opacity(0.35), in: Capsule())
                    .padding(6)
            }
            .frame(width: 190, height: 130)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                    .strokeBorder(DS.Colors.highlightLine, lineWidth: 1)
            )
            .dsShadow(DS.Shadows.soft)

        case .document(let name, let size):
            HStack(spacing: DS.Spacing.sm) {
                Image(systemName: "doc.fill")
                    .font(DS.Typography.brandFixed(16, weight: .semibold))
                    .foregroundStyle(isMine ? DS.Colors.onHighlight : DS.Colors.brandInk)
                    .frame(width: 36, height: 36)
                    .background(
                        isMine ? DS.Colors.onHighlight.opacity(0.2) : DS.Colors.brand.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(DS.Typography.brandFixed(12.5, weight: .semibold))
                        .foregroundStyle(isMine ? DS.Colors.onHighlight : DS.Colors.textPrimary)
                        .lineLimit(1)

                    Text(size)
                        .font(DS.Typography.brandFixed(10.5, weight: .medium))
                        .foregroundStyle(isMine ? DS.Colors.onHighlight : DS.Colors.textTertiary)
                }

                Image(systemName: "arrow.down.circle.fill")
                    .font(DS.Typography.brandFixed(18, weight: .regular))
                    .foregroundStyle(isMine ? DS.Colors.onHighlight : DS.Colors.brandInk)
            }
            .padding(DS.Spacing.sm + 2)
            .background(
                isMine
                    ? AnyShapeStyle(
                        DS.Gradients.highlight
                      )
                    : AnyShapeStyle(DS.Colors.surfaceRaised),
                in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                    .strokeBorder(isMine ? Color.clear : DS.Colors.outline, lineWidth: 1)
            )
            .frame(maxWidth: 240)
        }
    }
}

// MARK: - Typing Indicator

struct TypingIndicatorBubble: View {

    let senderName: String

    @State private var phase = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .bottom, spacing: DS.Spacing.sm) {
            DSAvatar(name: senderName, size: .small)
                .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2))

            ThinkBubble {
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(DS.Ink.line)
                            .frame(width: 7, height: 7)
                            .offset(y: phase ? -3 : 2)
                            .animation(
                                reduceMotion ? nil : .easeInOut(duration: 0.5)
                                    .repeatForever(autoreverses: true)
                                    .delay(Double(index) * 0.16),
                                value: phase
                            )
                    }
                }
                .padding(.vertical, 4)
            }
            .padding(.leading, 14)
            .padding(.bottom, 14)
            .accessibilityLabel("\(senderName) is typing")

            // Purr types along while you wait.
            PurrMascot(mood: .typing, size: 48, isInteractive: false)
                .padding(.vertical, -4)

            Spacer(minLength: 48)
        }
        .transition(.scale(scale: 0.7, anchor: .bottomLeading).combined(with: .opacity))
        .onAppear { phase = true }
    }
}

// MARK: - Date Separator

struct ChatDateSeparator: View {

    let text: String

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            line
            Text(text)
                .font(DS.Typography.brandFixed(10.5, weight: .semibold))
                .foregroundStyle(DS.Colors.textTertiary)
                .fixedSize()
            line
        }
        .padding(.vertical, DS.Spacing.sm)
    }

    private var line: some View {
        LinearGradient(
            colors: [.clear, DS.Colors.outline],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(height: 0.5)
    }
}

// MARK: - Previews

#Preview("Message Components") {
    ZStack {
        DSAmbientBackground()

        ScrollView {
            VStack(spacing: DS.Spacing.md) {
                ChatDateSeparator(text: "Today")

                ChatBubble(
                    message: ChatMessage(text: "Hi! There's water pooling under my sink 😰", isMine: false, time: "9:41 AM"),
                    senderName: "Sarah Chen"
                )
                ChatBubble(
                    message: ChatMessage(text: "A plumber is booked for today.", isMine: true, time: "9:55 AM", status: .read)
                )
                ChatBubble(
                    message: ChatMessage(text: "", isMine: false, time: "9:42 AM", attachment: .photo(paletteIndex: 1)),
                    senderName: "Sarah Chen"
                )

                TypingIndicatorBubble(senderName: "Sarah Chen")
            }
            .padding(DS.Spacing.xl)
        }
    }
}
