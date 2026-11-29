//
//  TenantComponents.swift
//  RentalApp (Purrperty)
//
//  Tenants — Shared components: list row, obsidian lease card,
//  and timeline rows.
//

import SwiftUI

// MARK: - Tenant Row

struct TenantRow: View {

    let tenant: Tenant
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.md) {
                DSAvatar(
                    name: tenant.name,
                    size: .medium,
                    status: tenant.status.kind == .success ? .success
                        : (tenant.status == .overdue ? .danger : .info)
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DS.Spacing.xs) {
                        Text(tenant.name)
                            .font(DS.Typography.headline)
                            .foregroundStyle(DS.Colors.textPrimary)
                            .lineLimit(1)

                        if tenant.isPremium {
                            Image(systemName: "crown.fill")
                                .font(DS.Typography.brandFixed(10, weight: .bold))
                                .foregroundStyle(DS.Colors.brand)
                        }
                    }

                    Text("\(tenant.unitName) · \(tenant.propertyName)")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .lineLimit(1)

                    // Lease progress micro-bar.
                    HStack(spacing: DS.Spacing.sm) {
                        DSProgressBar(
                            value: tenant.leaseProgress,
                            gradient: tenant.isRenewalDue ? DS.Gradients.warm : DS.Gradients.brand,
                            height: 3
                        )
                        .frame(width: 72)

                        Text("ends \(tenant.leaseEnd)")
                            .font(DS.Typography.brandFixed(10, weight: .medium))
                            .foregroundStyle(DS.Colors.textTertiary)
                    }
                }

                Spacer(minLength: DS.Spacing.sm)

                VStack(alignment: .trailing, spacing: DS.Spacing.xs) {
                    Text("$\(tenant.rent)")
                        .font(DS.Typography.subheadline.monospacedDigit())
                        .foregroundStyle(DS.Colors.textPrimary)

                    DSBadge(text: tenant.status.rawValue, kind: tenant.status.kind)
                }

                Image(systemName: DS.Icons.chevronRight)
                    .font(DS.Typography.brandFixed(12, weight: .semibold))
                    .foregroundStyle(DS.Colors.textTertiary)
            }
            .padding(DS.Spacing.lg)
            .background(DS.Colors.surfaceRaised,
                in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                    .strokeBorder(
                        tenant.isPremium
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [DS.Colors.brand.opacity(0.55), DS.Colors.brand.opacity(0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                              )
                            : AnyShapeStyle(DS.Gradients.cardHairline),
                        lineWidth: 1
                    )
            )
            .dsShadow(DS.Shadows.soft)
        }
        .buttonStyle(DSPressStyle())
    }
}

// MARK: - Lease Card (signature obsidian surface)

struct TenantLeaseCard: View {

    let tenant: Tenant

    @State private var barVisible = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.lg) {
            HStack {
                Text("LEASE")
                    .font(DS.Typography.brandFixed(10, weight: .semibold))
                    .kerning(1.2)
                    .foregroundStyle(DS.Colors.textOnBrand)

                Spacer()

                if tenant.isPremium {
                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: "crown.fill")
                            .font(DS.Typography.brandFixed(9, weight: .bold))
                        Text("Premium")
                            .font(DS.Typography.brandFixed(10.5, weight: .semibold))
                    }
                    .foregroundStyle(DS.Colors.onHighlight)
                    .padding(.horizontal, DS.Spacing.sm)
                    .padding(.vertical, 3)
                    .background(
                        DS.Gradients.highlight,
                        in: Capsule()
                    )
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
                Text("$\(tenant.rent)")
                    .font(DS.Typography.brandFixed(34, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(DS.Colors.textOnBrand)

                Text("/month")
                    .font(DS.Typography.brandFixed(13, weight: .medium))
                    .foregroundStyle(DS.Colors.textOnBrand)
            }

            // Term progress.
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DS.Colors.textOnBrand.opacity(0.25))

                        Capsule()
                            .fill(
                                DS.Gradients.warm
                            )
                            .frame(width: proxy.size.width * (barVisible ? tenant.leaseProgress : 0))
                    }
                }
                .frame(height: 6)

                HStack {
                    termLabel(tenant.leaseStart, alignment: .leading)
                    Spacer()
                    Text("\(Int(tenant.leaseProgress * 100))% elapsed")
                        .font(DS.Typography.brandFixed(10.5, weight: .semibold))
                        .foregroundStyle(DS.Colors.textOnBrand)
                    Spacer()
                    termLabel(tenant.leaseEnd, alignment: .trailing)
                }
            }

            // Footer facts.
            HStack(spacing: DS.Spacing.xl) {
                leaseFact(label: "Deposit", value: "$\(tenant.deposit)")
                leaseFact(label: "On-time", value: "\(tenant.onTimeRate)%")
                leaseFact(label: "Status", value: tenant.status.rawValue)
                Spacer(minLength: 0)
            }
        }
        .padding(DS.Spacing.xl)
        .dsHeroSurface()
        .onAppear {
            withAnimation(DS.Motion.entrance.delay(0.3)) {
                barVisible = true
            }
        }
    }

    private func termLabel(_ text: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 1) {
            Text(text)
                .font(DS.Typography.brandFixed(12, weight: .semibold))
                .foregroundStyle(DS.Colors.textOnBrand)
        }
    }

    private func leaseFact(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(DS.Typography.brandFixed(10, weight: .medium))
                .foregroundStyle(DS.Colors.textOnBrand)
            Text(value)
                .font(DS.Typography.brandFixed(13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DS.Colors.textOnBrand)
        }
    }
}

// MARK: - Timeline Row

struct TenantTimelineRow: View {

    let event: TenantEvent
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: DS.Spacing.md) {
            // Dot + connector.
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(event.kind.tint)
                        .frame(width: 30, height: 30)

                    Image(systemName: event.icon)
                        .font(DS.Typography.brandFixed(11, weight: .semibold))
                        .foregroundStyle(event.kind.color)
                }

                if !isLast {
                    Rectangle()
                        .fill(DS.Colors.outline)
                        .frame(width: 1.5)
                        .frame(minHeight: 26)
                }
            }

            // Content.
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(event.title)
                        .font(DS.Typography.subheadline)
                        .foregroundStyle(DS.Colors.textPrimary)

                    Spacer()

                    Text(event.date)
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Colors.textTertiary)
                }

                Text(event.detail)
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .lineLimit(2)
            }
            .padding(.bottom, isLast ? 0 : DS.Spacing.md)
        }
    }
}

// MARK: - Previews

#Preview("Tenant Components") {
    ZStack {
        DSAmbientBackground()

        ScrollView {
            VStack(spacing: DS.Spacing.lg) {
                TenantRow(tenant: TenantMockData.tenants[0]) {}
                TenantLeaseCard(tenant: TenantMockData.tenants[0])

                DSCard(style: .raised) {
                    VStack(spacing: 0) {
                        let events = TenantMockData.timeline(for: TenantMockData.tenants[0])
                        ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                            TenantTimelineRow(event: event, isLast: index == events.count - 1)
                        }
                    }
                }
            }
            .padding(DS.Spacing.xl)
        }
    }
}
