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

/// Four-stage workflow with animated connectors. Tap a stage to move the ticket.
struct TicketWorkflowView: View {

    let currentStatus: TicketStatus
    var onSelect: (TicketStatus) -> Void = { _ in }

    @State private var pulseCurrent = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(TicketStatus.allCases) { status in
                stageNode(status)

                if status != .done {
                    connector(after: status)
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                pulseCurrent = true
            }
        }
    }

    private func stageNode(_ status: TicketStatus) -> some View {
        let isDone = status.rawValue < currentStatus.rawValue
        let isCurrent = status == currentStatus

        return Button {
            onSelect(status)
        } label: {
            VStack(spacing: DS.Spacing.sm) {
                ZStack {
                    // Pulse halo on current stage.
                    if isCurrent {
                        Circle()
                            .fill(status.kind.color.opacity(0.25))
                            .frame(width: 42, height: 42)
                            .scaleEffect(pulseCurrent ? 1.25 : 0.9)
                    }

                    Circle()
                        .fill(
                            isDone || isCurrent
                                ? AnyShapeStyle(DS.Gradients.brand)
                                : AnyShapeStyle(DS.Colors.surfaceSecondary)
                        )
                        .frame(width: 34, height: 34)
                        .overlay(
                            Circle().strokeBorder(
                                isCurrent ? status.kind.color.opacity(0.7) : DS.Colors.outline,
                                lineWidth: isCurrent ? 1.5 : 1
                            )
                        )

                    Image(systemName: isDone ? "checkmark" : status.icon)
                        .font(DS.Typography.brandFixed(12, weight: .bold))
                        .foregroundStyle(
                            isDone || isCurrent ? DS.Colors.textOnBrand : DS.Colors.textTertiary
                        )
                        .contentTransition(.symbolEffect(.replace))
                }

                Text(status.title)
                    .font(DS.Typography.brandFixed(9.5, weight: .semibold))
                    .foregroundStyle(isCurrent ? DS.Colors.textPrimary : DS.Colors.textTertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .buttonStyle(DSPressStyle(scale: 0.9))
    }

    private func connector(after status: TicketStatus) -> some View {
        let isFilled = status.rawValue < currentStatus.rawValue

        return Capsule()
            .fill(
                isFilled
                    ? AnyShapeStyle(DS.Gradients.brand)
                    : AnyShapeStyle(DS.Colors.outline)
            )
            .frame(height: 3)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.bottom, DS.Spacing.lg) // optical alignment with circles
            .animation(DS.Motion.smooth, value: isFilled)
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
