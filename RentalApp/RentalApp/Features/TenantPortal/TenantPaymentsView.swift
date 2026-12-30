//
//  TenantPaymentsView.swift
//  RentalApp (Purrperty)
//
//  Tenant Portal — Rent: what's owed and the button that pays it, two or
//  three big ways to make it easier, then what's happened, a receipt one
//  tap away on every payment. The landlord records payments as they
//  arrive; nothing here changes the ledger.
//

import SwiftUI
import UIKit

struct TenantPaymentsView: View {

    let viewModel: TenantPortalViewModel
    @Bindable var payOnline: TenantPayOnlineViewModel
    @Bindable var rentReporting: TenantRentReportingViewModel

    @State private var showsAll = false
    @State private var didCopy = false
    @Environment(\.feedback) private var feedback

    /// Enough to see the last payment or two without a wall of rows.
    private static let recent = 4

    private var owing: Int { max(0, viewModel.ledger?.balance ?? 0) }

    var body: some View {
        MangaTabPage(title: "Rent", mood: owing > 0 ? .rentOverdue : .paymentHistory, mark: owing > 0 ? .sweat : .sparkles,
                     game: .coins, isRoomy: true, onRefresh: {
            await viewModel.load()
            await payOnline.load()
        }) {
            if owing > 0 {
                ShoutBubble { Text("\(owing.formatted(.cad)) to go!") }
            } else {
                SayBubble { Text(viewModel.ledger == nil ? "No rent to count yet." : "All paid! Catch this coin.") }
            }
        } content: {
            if let ledger = viewModel.ledger {
                balance(ledger)
                ways(ledger)
                activity(ledger)
            }
        }
        .modifier(TenantPayOnlineSheets(viewModel: payOnline) { Task { await viewModel.load() } })
        .modifier(TenantRentReportingSheets(viewModel: rentReporting))
    }

    // MARK: Balance

    private func balance(_ ledger: TenantLedger) -> some View {
        InkBannerCard(title: owing > 0 ? "You owe" : "Next rent", lift: owing > 0 ? .hot : .ink) {
            if owing == 0, let due = viewModel.nextRentDue { Text(due.formatted(.dateTime.month(.abbreviated).day())) }
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(owing > 0 ? owing : ledger.monthlyRent, format: .cad)
                        .font(DS.Typography.brandFixed(44, weight: .bold))
                        .foregroundStyle(owing > 0 ? DS.Colors.brandInk : DS.Colors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    if owing == 0 { PaidSeal(size: 84) }
                }
                if let processing = payOnline.processing {
                    InkChip(text: "\(processing.amount.formatted(.currency(code: "CAD").precision(.fractionLength(0)))) on its way", symbol: "hourglass", style: .gold)
                } else if let options = payOnline.options, options.acceptsOnline, options.owing > 0 {
                    SakugaButton(title: "Pay \(options.owing.formatted(.currency(code: "CAD").precision(.fractionLength(0))))",
                                 isFullWidth: true, isLoading: payOnline.isWorking) {
                        Task { await payOnline.pay() }
                    }
                    HStack(spacing: 0) {
                        SakugaHint(text: "You pay just the rent, on Stripe's secure page. It's your choice: e-Transfer works as always.", glyph: "i")
                            .padding(.leading, -9)
                        Text(payOnline.isDemo ? "No fee. Demo: no real money moves." : "No fee for you")
                            .font(DS.Typography.brand(.subheadline))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    .padding(.vertical, -8)
                }
            }
        }
    }

    // MARK: Ways

    private func ways(_ ledger: TenantLedger) -> some View {
        InkTileGrid() {
            if let email = viewModel.account?.landlord.eTransferEmail {
                InkTile(symbol: didCopy ? "checkmark" : "arrow.left.arrow.right", accent: .sky,
                        title: didCopy ? "Email copied" : "e-Transfer", detail: didCopy ? email : "Copy the email") {
                    UIPasteboard.general.string = email
                    feedback?.play(.tick)
                    withAnimation(DS.Motion.bouncy) { didCopy = true }
                }
                .accessibilityHint("Copies \(email)")
            }
            if let options = payOnline.options, options.acceptsOnline {
                if let autopay = options.autopay {
                    InkTile(symbol: "arrow.triangle.2.circlepath", accent: .mint, title: "AutoPay is on",
                            detail: autopay.description ?? autopay.method.title) { payOnline.confirmingStop = true }
                } else if options.allowAutopay {
                    InkTile(symbol: "arrow.triangle.2.circlepath", accent: .mint, title: "AutoPay", detail: "Never be late") {
                        Task { await payOnline.setUpAutopay() }
                    }
                    .disabled(payOnline.isWorking)
                }
            }
            if let status = rentReporting.status, status.isOffered || status.enrollment != nil {
                if status.enrollment != nil {
                    InkTile(symbol: "chart.line.uptrend.xyaxis", accent: .gold, title: "Building credit",
                            detail: status.monthsSent == 1 ? "1 month sent" : "\(status.monthsSent) months sent") { rentReporting.confirmingStop = true }
                } else {
                    InkTile(symbol: "chart.line.uptrend.xyaxis", accent: .gold, title: "Build credit", detail: "Free, with your rent") {
                        rentReporting.isShowingConsent = true
                    }
                }
            }
        }
    }

    // MARK: Activity

    private func activity(_ ledger: TenantLedger) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            InkLabel(text: "What's happened", info: "Tap a payment for its receipt. In Ontario a rent receipt is free whenever you ask. Your landlord also holds a \(ledger.depositHeld.formatted(.cad)) deposit for your last month.")
            ForEach(showsAll ? ledger.entries : Array(ledger.entries.prefix(Self.recent))) { entry in
                if entry.isPayment {
                    ShareLink(item: receipt(for: entry, in: ledger)) { row(entry) }
                        .buttonStyle(SquishStyle(scale: 0.98))
                        .accessibilityHint("Shares the receipt")
                } else {
                    row(entry)
                }
            }
            if ledger.entries.count > Self.recent {
                InkPick(title: showsAll ? "Show less" : "Show all \(ledger.entries.count)") {
                    withAnimation(DS.Motion.smooth) { showsAll.toggle() }
                }
            }
        }
    }

    private func row(_ entry: LedgerEntry) -> some View {
        HStack(spacing: 12) {
            IconTile(symbol: entry.isPayment ? "checkmark" : "house.fill", accent: entry.isPayment ? .mint : .gold, size: 40, lifts: false)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .multilineTextAlignment(.leading)
                Text(entry.date.formatted(.dateTime.month(.abbreviated).day().year()))
                    .font(DS.Typography.brand(.subheadline))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            Spacer(minLength: 0)
            Text(entry.amount < 0 ? "−\((-entry.amount).formatted(.cad))" : entry.amount.formatted(.cad))
                .font(DS.Typography.brand(.headline, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(entry.isPayment ? DS.Colors.success : DS.Colors.textPrimary)
            if entry.isPayment {
                Image(systemName: "doc.text.fill")
                    .font(DS.Typography.brandFixed(15, weight: .bold))
                    .foregroundStyle(DS.Colors.brandInk)
            }
        }
        .padding(12)
        .inkPanel(radius: 18)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func receipt(for entry: LedgerEntry, in ledger: TenantLedger) -> String {
        ledger.receipt(for: entry, issuedBy: viewModel.account?.landlord.name ?? "your landlord")
    }
}

// MARK: - Messages

/// The tenant's thread with their landlord, or how to reach them when
/// there isn't one yet.
struct TenantMessagesView: View {

    let viewModel: TenantPortalViewModel
    @Environment(\.container) private var container
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let conversationID = viewModel.account?.conversationID, let account = viewModel.account {
            ChatView(
                conversationID: conversationID,
                perspective: .counterpart(otherName: account.landlord.name, context: "Your landlord"),
                container: container
            )
        } else if let landlord = viewModel.account?.landlord {
            PurrBarePage(mood: .inboxEmpty, game: .letters, line: "No letters yet. Send the first?",
                         detail: "Email \(landlord.name) and they can start a chat here.",
                         actionTitle: "Email \(landlord.name)") {
                if let url = URL(string: "mailto:\(landlord.email)") { openURL(url) }
            }
            .navigationTitle("Messages")
        }
    }
}
