//
//  TenantRewardsViews.swift
//  RentalApp (Purrperty)
//
//  Tenant portal — Rewards: the on-time streak, the next milestone and the
//  badges earned so far. A new badge gets one toast. Just for fun: no
//  perks are offered or implied.
//

import SwiftUI

struct TenantRewardsSection: View {
    let rewards: TenantRewards
    let tenantID: String
    @State private var showingAll = false
    @AppStorage("tenantRewards.seen") private var seenStore = ""
    @Environment(\.toasts) private var toasts

    var body: some View {
        Section {
            HStack(alignment: .center, spacing: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(rewards.currentStreak == 1 ? "1 month" : "\(rewards.currentStreak) months")
                        .font(DS.Typography.brand(.title, weight: .bold))
                    Text("on time in a row").font(.subheadline).foregroundStyle(DS.Colors.textSecondary)
                }
                Spacer()
                PurrMascot(mood: rewards.currentStreak >= 3 ? .victoryLap : rewards.currentStreak > 0 ? .celebrate : .rentDue, size: 72)
            }
            if let next = rewards.nextMilestone {
                VStack(alignment: .leading, spacing: 6) {
                    HPGauge(value: Double(rewards.currentStreak) / Double(next.target), height: 16, ticks: false)
                        .accessibilityLabel("\(rewards.currentStreak) of \(next.target) months toward \(next.title)")
                    Text("\(next.target - rewards.currentStreak) more for “\(next.title)”")
                        .font(.caption).foregroundStyle(DS.Colors.textSecondary)
                }
            }
            Button {
                showingAll = true
            } label: {
                HStack(spacing: 8) {
                    ForEach(rewards.badges) { badge in
                        BadgeCoin(badge: badge, size: 34)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(DS.Colors.textSecondary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Badges: \(rewards.earned.count) of \(rewards.badges.count) earned")
        } header: {
            Text("Rewards")
        } footer: {
            Text("Badges celebrate paying rent on time. They're just for you.")
        }
        .inkFormRows()
        .sheet(isPresented: $showingAll) {
            NavigationStack { TenantBadgesView(rewards: rewards) }.tint(DS.Colors.brand)
        }
        .onAppear(perform: announceNewBadges)
        .onChange(of: rewards.earned.map(\.id)) { _, _ in announceNewBadges() }
    }

    /// One toast per newly earned badge. The first time, everything already
    /// earned is noted quietly.
    private func announceNewBadges() {
        let key = "\(tenantID):"
        let mine = seenStore.split(separator: "|").filter { $0.hasPrefix(key) }.map { String($0.dropFirst(key.count)) }
        let earned = rewards.earned.map(\.id.rawValue)
        let isFirstLook = !seenStore.split(separator: "|").contains { $0 == "\(key)*" }
        if !isFirstLook, let fresh = rewards.earned.first(where: { !mine.contains($0.id.rawValue) }) {
            toasts.success("New badge: \(fresh.title)", mood: .celebrate)
        }
        let others = seenStore.split(separator: "|").filter { !$0.hasPrefix(key) }.map(String.init)
        seenStore = (others + ["\(key)*"] + earned.map { key + $0 }).joined(separator: "|")
    }
}

/// A badge as a round coin: coloured when earned, outlined while still to earn.
struct BadgeCoin: View {
    let badge: TenantRewards.Badge
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle().fill(badge.isEarned ? DS.Ink.gold : DS.Colors.surfaceRaised)
            Circle().strokeBorder(DS.Ink.line, lineWidth: badge.isEarned ? 2 : 1.5)
            Image(systemName: badge.symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(badge.isEarned ? DS.Ink.line : DS.Colors.textTertiary)
        }
        .frame(width: size, height: size)
        .opacity(badge.isEarned ? 1 : 0.55)
        .accessibilityHidden(true)
    }
}

struct TenantBadgesView: View {
    let rewards: TenantRewards
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                LabeledContent("On time in a row", value: rewards.currentStreak.formatted())
                LabeledContent("Longest run", value: rewards.longestStreak.formatted())
                LabeledContent("On-time months", value: rewards.onTimeMonths.formatted())
            }
            .inkFormRows()
            Section("Badges") {
                ForEach(rewards.badges) { badge in
                    HStack(spacing: 14) {
                        BadgeCoin(badge: badge, size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(badge.title).font(DS.Typography.brand(.headline, weight: .bold))
                            Text(badge.detail).font(.subheadline).foregroundStyle(DS.Colors.textSecondary)
                            if let day = badge.earnedOn {
                                Text("Earned \(day.formatted(.dateTime.month(.wide).year()))").font(.caption).foregroundStyle(DS.Colors.success)
                            } else {
                                ProgressView(value: badge.progress).tint(DS.Colors.brand)
                                    .accessibilityLabel("\(Int(badge.progress * 100)) percent there")
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .inkFormRows()
        }
        .inkList()
        .navigationTitle("Badges")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}
