//
//  MaintenanceComponents.swift
//  RentalApp (Purrperty)
//
//  Maintenance — Shared components: the priority badge, photo
//  thumbnails, and the workflow stage visualization. (Inbox cards live
//  in `MaintenanceInbox`.)
//

import SwiftUI

// MARK: - Priority Badge

struct TicketPriorityBadge: View {

    let priority: TicketPriority

    @State private var pulses = false

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: priority.icon)
                .font(DS.Typography.brandFixed(9, weight: .bold))

            Text(priority.title)
                .font(DS.Typography.brandFixed(11, weight: .bold))
        }
        .foregroundStyle(priority.color)
        .padding(.horizontal, DS.Spacing.sm)
        .padding(.vertical, 3.5)
        .background(priority.color.opacity(0.13), in: Capsule())
        .overlay(
            Capsule().strokeBorder(
                priority.color.opacity(priority == .urgent && pulses ? 0.7 : 0.25),
                lineWidth: 1
            )
        )
        .onAppear {
            guard priority == .urgent else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulses = true
            }
        }
    }
}

// MARK: - Photo Thumbnail (placeholder)

struct TicketPhotoThumb: View {

    let index: Int
    let paletteIndex: Int
    var size: CGFloat = 92

    var body: some View {
        ZStack {
            PropertyPalettes.gradient(paletteIndex + index)

            LinearGradient(
                colors: [.clear, DS.Colors.mediaBackground.opacity(0.35)],
                startPoint: .top,
                endPoint: .bottom
            )

            Image(systemName: DS.Icons.camera)
                .font(DS.Typography.brandFixed(18, weight: .medium))
                .foregroundStyle(DS.Colors.onFixedColor)

            VStack {
                Spacer()
                HStack {
                    Text("IMG_0\(index + 1)")
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(DS.Colors.onFixedColor)
                    Spacer()
                }
                .padding(6)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                .strokeBorder(DS.Colors.highlightLine, lineWidth: 1)
        )
    }
}

// MARK: - Workflow Visualization

/// Four-stage workflow drawn as inked panels. Tap a stage to move the ticket.
/// Nothing moves while idle; the current stage stands up off the page.
struct TicketWorkflowView: View {

    let currentStatus: TicketStatus
    var onSelect: (TicketStatus) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(TicketStatus.allCases) { status in
                stageNode(status)

                if status != .done {
                    connector(after: status)
                }
            }
        }
    }

    private func stageNode(_ status: TicketStatus) -> some View {
        let isDone = status.rawValue < currentStatus.rawValue
        let isCurrent = status == currentStatus
        let size: CGFloat = isCurrent ? 40 : 34

        return Button {
            onSelect(status)
        } label: {
            VStack(spacing: DS.Spacing.sm) {
                ZStack {
                    if isCurrent {
                        Circle()
                            .fill(DS.Ink.line)
                            .frame(width: size, height: size)
                            .offset(x: 3, y: 4)
                    }
                    Circle()
                        .fill(isDone || isCurrent ? AnyShapeStyle(DS.Colors.brand) : AnyShapeStyle(DS.Ink.paper))
                        .frame(width: size, height: size)
                        .overlay(
                            Circle().strokeBorder(
                                isDone || isCurrent ? DS.Ink.line : DS.Ink.tone,
                                lineWidth: isCurrent ? 3 : 2.5
                            )
                        )

                    Image(systemName: isDone ? "checkmark" : status.icon)
                        .font(DS.Typography.brandFixed(isCurrent ? 15 : 12, weight: .bold))
                        .foregroundStyle(isDone || isCurrent ? DS.Colors.textOnBrand : DS.Colors.textSecondary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 44, height: 44)

                Text(status.title)
                    .font(DS.Typography.brandFixed(10, weight: isCurrent ? .bold : .semibold))
                    .foregroundStyle(isCurrent ? DS.Ink.line : DS.Colors.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .animation(DS.Motion.bouncy, value: currentStatus)
        }
        .buttonStyle(DSPressStyle(scale: 0.9))
        .accessibilityLabel(status.title)
        .accessibilityValue(isCurrent ? "Current" : (isDone ? "Done" : ""))
    }

    private func connector(after status: TicketStatus) -> some View {
        let isFilled = status.rawValue < currentStatus.rawValue

        return Group {
            if isFilled {
                Capsule().fill(DS.Ink.line).frame(height: 3)
            } else {
                Line()
                    .stroke(DS.Ink.tone, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [5, 6]))
                    .frame(height: 3)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 2)
        .padding(.bottom, DS.Spacing.lg + 2) // optical alignment with circles
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: rect.minX, y: rect.midY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}

// MARK: - Previews

#Preview("Maintenance Components") {
    ZStack {
        DSAmbientBackground()

        ScrollView {
            VStack(spacing: DS.Spacing.lg) {
                DSCard(style: .raised) {
                    TicketWorkflowView(currentStatus: .inProgress)
                }

                HStack {
                    TicketPhotoThumb(index: 0, paletteIndex: 1)
                    TicketPhotoThumb(index: 1, paletteIndex: 1)
                    TicketPhotoThumb(index: 2, paletteIndex: 1)
                }
            }
            .padding(DS.Spacing.xl)
        }
    }
}
