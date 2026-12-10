//
//  DesignKitGallery.swift
//  RentalApp (Purrperty)
//
//  Diagnostics — Every shared building block on one scrolling page, drawn
//  by the real components, so the design kit can be reviewed and
//  screenshotted in one place. DEBUG builds only; reached from
//  Settings ▸ Appearance ▸ "Design kit".
//

#if DEBUG
import SwiftUI

struct DesignKitGallery: View {

    @Environment(\.dismiss) private var dismiss

    @State private var tab = 0
    @State private var toggleOn = true
    @State private var toggleOff = false
    @State private var slider = 0.6
    @State private var rating = 4
    @State private var checked = true
    @State private var radio = 1
    @State private var text = ""
    @State private var search = ""
    @State private var field = ""
    @State private var toastShown = false
    @State private var tipOpen = false
    @State private var holding = false
    @State private var tabSelection: AppTab = .dashboard
    @State private var tabBarModel = TabBarModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    panels
                    bubbles
                    marks
                    gauges
                    lettering
                    controls
                    buttons
                    badges
                    fields
                    purr
                    states
                    tabBar
                }
                .padding(20)
                .padding(.bottom, 60)
            }
            .background(DS.Colors.background)
            .navigationTitle("Design kit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .sakugaScreen()
    }

    // MARK: Sections

    private var panels: some View {
        section("Panels", "inkPanel(lift:) · InkBannerCard") {
            HStack(spacing: 14) {
                ForEach([("Soft", InkLift.soft), ("Hot", .hot), ("Ink", .ink), ("Flat", .flat)], id: \.0) { name, lift in
                    Text(name)
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .inkPanel(lift: lift)
                }
            }
            InkBannerCard(title: "Rent · December") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("CA$96,050").font(DS.Typography.brandFixed(40, weight: .bold))
                    HPGauge(value: 0.82)
                }
            }
            ZStack {
                Screentone()
                FocusLines()
                Text("Screentone + FocusLines")
                    .font(DS.Typography.brand(.caption, weight: .semibold))
            }
            .frame(height: 120)
            .inkPanel(lift: .soft)
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
    }

    private var bubbles: some View {
        section("Bubbles", "Say = fact · Shout = urgent · Think = Purr's guess · Narration = time") {
            WideRow(alignment: .top, spacing: 16) {
                SayBubble { Text("Rent's all in.") }
                ShoutBubble { Text("No heat!") }
            }
            WideRow(alignment: .top, spacing: 16) {
                ThinkBubble { Text("Book Mike?") }
                NarrationBox(text: "Meanwhile, at Ashgrove…")
            }
            NarrationBox(text: "Thu, Dec 10", isGold: false)
            MascotSpeechBubble(message: "MascotSpeechBubble: Purr's older bubble, used by MascotGuide.", typesOut: false)
        }
    }

    private var marks: some View {
        section("Emotion marks", "EmotionMarkView") {
            WideRow(spacing: 18) {
                ForEach([EmotionMark.sweat, .anger, .sparkles, .exclaim, .sleepy, .question, .scribble], id: \.label) { mark in
                    VStack(spacing: 6) {
                        EmotionMarkView(mark: mark, size: 30).frame(width: 36, height: 36)
                        Text(mark.label).font(.caption2)
                    }
                }
            }
        }
    }

    private var gauges: some View {
        section("Gauges and progress", "HPGauge · ChargeGauge · SakugaProgress · DSProgressBar · DSProgressRing") {
            HPGauge(value: 0.47)
            ChargeGauge(total: 10, filled: 5)
            SakugaProgress(value: 0.66)
            DSProgressBar(value: 0.4)
            WideRow(spacing: 24) {
                DSProgressRing(value: 0.57, size: 72, label: "57%")
                PowerCounter(amount: 96_050, format: { "$\($0.formatted())" }, size: 34)
            }
        }
    }

    private var lettering: some View {
        section("Lettering and stamps", "SFXText · PawStamp") {
            WideRow(spacing: 24) {
                SFXText(text: "PAID!")
                SFXText(text: "DONE!", fill: .white)
                SFXText(text: "SENT!", fill: DS.Colors.brand)
            }
            .padding(.vertical, 8)
            PawStamp()
        }
    }

    private var controls: some View {
        section("Controls", "SakugaTabs · SakugaToggle · SakugaSlider · SakugaRating · SakugaCheckbox · SakugaRadio") {
            SakugaTabs(titles: ["All", "Owing", "Upcoming", "Paid"], selection: $tab)
            WideRow(spacing: 24) {
                SakugaToggle(isOn: $toggleOn, label: "On", scale: 0.6)
                SakugaToggle(isOn: $toggleOff, label: "Off", scale: 0.6)
            }
            SakugaSlider(value: $slider, label: "Proactiveness")
            SakugaRating(score: $rating)
            SakugaCheckbox(title: "Remind me before it ends", isOn: $checked)
            SakugaRadio(options: ["Fixed term", "Month-to-month"], selection: $radio)
            SakugaTooltip(hint: "SakugaTooltip: tap for a hint.", isOpen: $tipOpen)
        }
    }

    private var buttons: some View {
        section("Buttons", "SakugaButton · DSButton · StageButton · InkIconButton · ChargeHoldButton · SlideToFinish · PawHoldButton") {
            SakugaButton(title: "Sign in", impact: .full, symbol: "chevron.forward")
            WideRow {
                SakugaButton(title: "Dark", kind: .dark, impact: .light)
                SakugaButton(title: "Plain", kind: .plain, impact: .light)
            }
            WideRow {
                DSButton(title: "Primary") {}
                DSButton(title: "Secondary", variant: .secondary) {}
                DSButton(title: "Soft", variant: .soft) {}
            }
            WideRow {
                DSButton(title: "Ghost", variant: .ghost) {}
                DSButton(title: "Delete", variant: .destructive) {}
            }
            StageButton(title: "Continue", isProminent: true) {}
            WideRow(spacing: 16) {
                InkIconButton(symbol: "plus", label: "Add", isHot: true) {}
                InkIconButton(symbol: "ellipsis", label: "More") {}
                ChargeHoldButton(symbol: "checkmark.message.fill", label: "Hold to mark all read") {}
            }
            SlideToFinish(title: "Slide to finish") {}
            PawHoldButton(isHolding: $holding) {}
                .frame(maxWidth: .infinity)
        }
    }

    private var badges: some View {
        section("Chips, badges, avatars, icon tiles", "InkChip · DSBadge · DSChip · DSAvatar · IconTile") {
            WideRow {
                InkChip(text: "Plain")
                InkChip(text: "Urgent", symbol: "exclamationmark", style: .hot)
                InkChip(text: "Premium", style: .gold)
                InkChip(text: "Paid", style: .mint)
            }
            WideRow {
                ForEach(DSStatusKind.allCases, id: \.self) { kind in
                    DSBadge(text: "\(kind)".capitalized, kind: kind)
                }
            }
            WideRow {
                DSChip(title: "2026", icon: "tag", isSelected: true) {}
                DSChip(title: "Signed", icon: "tag") {}
            }
            WideRow(spacing: 14) {
                DSAvatar(name: "Claire Volkov", status: .success)
                DSAvatar(name: "Samuel Gupta", size: .large)
                ForEach(DSAccent.allCases, id: \.self) { accent in
                    IconTile(symbol: "house.fill", accent: accent, size: 44)
                }
            }
        }
    }

    private var fields: some View {
        section("Fields", "DSSearchBar · DSTextField · SakugaInput") {
            DSSearchBar(text: $search, placeholder: "Search properties…")
            DSTextField(label: "Email", placeholder: "tenant@email.com", text: $field, icon: "envelope")
            DSTextField(label: "Monthly rent", placeholder: "Asking rent", text: $field, errorMessage: "Enter an amount")
            SakugaInput(prompt: "SakugaInput", text: $text)
        }
    }

    private var purr: some View {
        section("Purr", "PurrMascot(mood:size:) · DSEmptyState · DSErrorView") {
            WideRow {
                PurrMascot(mood: .dashboard, size: 90, isInteractive: false)
                PurrMascot(mood: .celebrate, size: 90, isInteractive: false)
                PurrMascot(mood: .error, size: 90, isInteractive: false)
            }
            DSEmptyState(icon: "wrench.and.screwdriver", title: "Nothing broken", message: "New requests from tenants show up here.", mood: .noRequests)
            DSErrorView(error: .network, retry: {})
        }
    }

    private var states: some View {
        section("Loading and feedback", "DSSkeletonCard · DSToastView · SakugaToast · DSStatCard") {
            DSSkeletonCard()
            DSStatCard(title: "Occupancy", value: "47%", icon: "chart.pie.fill", trend: "+2%")
            DSToastView(toast: Toast(message: "Rent recorded", style: .success),
                        isUndoing: false, onUndo: {}, onRetry: {}, onDismiss: {})
            DSToastView(toast: Toast(message: "Couldn't save. Check your connection.", style: .failure),
                        isUndoing: false, onUndo: {}, onRetry: {}, onDismiss: {})
            Button("Show SakugaToast") { toastShown = true }
            SakugaToast(message: "Saved!", isShown: $toastShown)
        }
    }

    private var tabBar: some View {
        section("Paw tab bar", "PawTabBar: shared by every staff tab") {
            PawTabBar(selection: $tabSelection, model: tabBarModel)
                .frame(height: 110)
        }
    }

    // MARK: Layout

    /// A row that scrolls sideways instead of widening the page.
    private struct WideRow<Content: View>: View {
        var alignment: VerticalAlignment = .center
        var spacing: CGFloat? = nil
        @ViewBuilder var content: () -> Content

        var body: some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: alignment, spacing: spacing) { content() }
                    .padding(.vertical, 8)
                    .padding(.trailing, 10)
            }
        }
    }

    private func section<Content: View>(_ title: String, _ subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(DS.Typography.brand(.title2, weight: .bold))
                Text(subtitle).font(.caption).foregroundStyle(DS.Colors.textSecondary)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
