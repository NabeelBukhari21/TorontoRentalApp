//
//  TenantReportView.swift
//  RentalApp (Purrperty)
//
//  Tenant Portal — Reporting something broken, in three quick picture
//  steps: what kind of thing, what's wrong with it, and how bad. Most of
//  it is one tap; typing is only for what the pictures can't say. The same
//  view model and rules as the staff form.
//

import PhotosUI
import SwiftUI

struct TenantReportView: View {

    private enum Step: Int, CaseIterable { case what, wrong, bad }

    @State private var viewModel: NewMaintenanceRequestViewModel
    @State private var step: Step = .what
    @State private var hasPickedKind = false
    @State private var hasPickedPriority = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var videoItem: PhotosPickerItem?
    @State private var showsDiscardPrompt = false
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.toasts) private var toasts
    @Environment(\.feedback) private var feedback

    init(location: RequestLocation, container: AppContainer) {
        _viewModel = State(initialValue: NewMaintenanceRequestViewModel(
            maintenance: container.maintenance,
            properties: container.properties,
            sync: container.sync,
            analytics: container.analytics,
            fixedLocation: location,
            troubleshooter: RepairTroubleshooter(guide: container.lifecycle.homeGuide, remote: container.lifecycle.homeGuideRemote)
        ))
    }

    var body: some View {
        PurrSheetPage(title: title, mood: mood, line: line, onClose: close) {
            Group {
                switch step {
                case .what: kinds
                case .wrong: problem
                case .bad: urgency
                }
            }
            .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
            if let error = viewModel.errorMessage { InkHelp(text: error, isProblem: true) }
        } footer: {
            footer
        }
        .animation(DS.Motion.smooth, value: step)
        .interactiveDismissDisabled(viewModel.hasChanges)
        .confirmationDialog("Stop reporting this?", isPresented: $showsDiscardPrompt, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep going", role: .cancel) {}
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await attach(items) }
        }
        .onChange(of: videoItem) { _, item in
            guard let item else { return }
            Task {
                await viewModel.attachVideo { try await item.loadTransferable(type: PickedMovie.self)?.url }
                videoItem = nil
            }
        }
        .sheet(item: $viewModel.troubleshooting) { tips in
            TryThisFirstView(tips: tips, onFixed: {
                viewModel.troubleshooting = nil
                toasts.success("Glad that sorted it", mood: .resolved)
                dismiss()
            }, onSend: {
                viewModel.troubleshooting = nil
                send()
            })
        }
    }

    // MARK: Purr

    private var title: String {
        switch step {
        case .what: "What's broken?"
        case .wrong: "What's wrong?"
        case .bad: "How bad is it?"
        }
    }

    private var mood: PurrMood {
        switch step {
        case .what: .maintenanceHome
        case .wrong: .describeIssue
        case .bad: viewModel.draft.priority == .urgent && hasPickedPriority ? .urgentIssue : .assistantThinking
        }
    }

    private var line: String {
        switch step {
        case .what: "Uh oh! Tap the one it's most like."
        case .wrong: "Tell me what it's doing."
        case .bad:
            viewModel.draft.priority == .urgent && hasPickedPriority
                ? "Anyone in danger? Call 911 first!" : "Last bit. When does it need fixing?"
        }
    }

    // MARK: 1. What

    private var kinds: some View {
        InkTileGrid {
            ForEach(TicketCategory.allCases, id: \.self) { tile($0) }
        }
    }

    private func tile(_ kind: TicketCategory) -> some View {
        InkTile(symbol: kind.icon, accent: kind.accent, title: kind.tenantTitle, detail: kind.tenantExamples,
                isOn: hasPickedKind && viewModel.draft.category == kind) {
            feedback?.play(.select(1))
            if viewModel.draft.category != kind, viewModel.draft.category.commonProblems.contains(viewModel.draft.title) {
                viewModel.draft.title = ""
            }
            viewModel.draft.category = kind
            hasPickedKind = true
            step = .wrong
        }
    }

    // MARK: 2. What's wrong

    private var problem: some View {
        @Bindable var viewModel = viewModel
        let common = viewModel.draft.category.commonProblems
        // Read on the main actor; PhotosPicker's label closure isn't.
        let photoTitle = viewModel.isPreparingPhotos ? "Adding…" : viewModel.draft.photos.isEmpty ? "Photo" : "\(viewModel.draft.photos.count) added"
        let videoTitle = viewModel.isPreparingVideo ? "Adding…" : viewModel.draft.video == nil ? "Video" : "Video added"
        let hasPhotos = !viewModel.draft.photos.isEmpty, hasVideo = viewModel.draft.video != nil

        return VStack(alignment: .leading, spacing: 20) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                ForEach(common, id: \.self) { text in
                    InkPick(title: text, isOn: viewModel.draft.title == text) {
                        feedback?.play(.select(2))
                        viewModel.draft.title = viewModel.draft.title == text ? "" : text
                    }
                }
            }
            if !common.contains(viewModel.draft.title) {
                InkField(label: "Or say it yourself", help: "A few words, like \u{201C}Kitchen sink leaking\u{201D}.") {
                    TextField("What's wrong", text: $viewModel.draft.title, prompt: Text("It's making a noise"))
                        .focused($isTyping)
                        .submitLabel(.done)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                InkLabel(text: "Show it", info: "A clear photo helps them bring the right part. A video, up to a minute, is good for a leak or a noise.")
                HStack(spacing: 16) {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: max(viewModel.remainingPhotoSlots, 1), matching: .images) {
                        InkTileFace(symbol: hasPhotos ? "checkmark" : "camera.fill", accent: hasPhotos ? .mint : .sky, title: photoTitle)
                    }
                    .disabled(viewModel.remainingPhotoSlots == 0 || viewModel.isPreparingPhotos)
                    PhotosPicker(selection: $videoItem, matching: .videos) {
                        InkTileFace(symbol: hasVideo ? "checkmark" : "video.fill", accent: hasVideo ? .mint : .gold, title: videoTitle)
                    }
                    .disabled(viewModel.isPreparingVideo)
                }
                if hasPhotos || hasVideo {
                    Button("Remove them") {
                        withAnimation(DS.Motion.smooth) {
                            viewModel.draft.photos = []
                            viewModel.removeVideo()
                        }
                    }
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.brandInk)
                    .frame(minHeight: 44)
                }
            }
            InkField(label: "Anything else?", help: "Optional. When it started, or what you've tried.") {
                TextField("Anything else", text: $viewModel.draft.details, prompt: Text("Optional"), axis: .vertical)
                    .lineLimit(2...6)
                    .focused($isTyping)
            }
        }
    }

    // MARK: 3. How bad

    private var urgency: some View {
        @Bindable var viewModel = viewModel
        return VStack(alignment: .leading, spacing: 22) {
            InkTileGrid() {
                ForEach(TicketPriority.allCases) { priority in
                    InkTile(symbol: priority.tenantSymbol, accent: priority.accent, title: priority.tenantTitle, detail: priority.tenantDetail,
                            isOn: hasPickedPriority && viewModel.draft.priority == priority) {
                        feedback?.play(.select(3))
                        withAnimation(DS.Motion.bouncy) {
                            viewModel.draft.priority = priority
                            hasPickedPriority = true
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                InkLabel(text: "Can they come in if you're out?",
                         info: "If not, your landlord gives you 24 hours' written notice before anyone enters, unless it's an emergency.")
                HStack(spacing: 16) {
                    InkTile(symbol: "key.fill", accent: .mint, title: "Yes, come in", isOn: viewModel.draft.access.permissionToEnter) {
                        withAnimation(DS.Motion.bouncy) { viewModel.draft.access.permissionToEnter = true }
                    }
                    InkTile(symbol: "bell.fill", accent: .gold, title: "Tell me first", isOn: !viewModel.draft.access.permissionToEnter) {
                        withAnimation(DS.Motion.bouncy) { viewModel.draft.access.permissionToEnter = false }
                    }
                }
                if viewModel.draft.access.permissionToEnter {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(AccessWindow.allCases) { window in
                            InkPick(title: window.rawValue, isOn: viewModel.draft.access.window == window) { viewModel.draft.access.window = window }
                        }
                    }
                    .padding(.top, 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 14) {
            if step != .what {
                InkIconButton(symbol: "chevron.left", label: "Back", size: 52) {
                    isTyping = false
                    step = Step(rawValue: step.rawValue - 1) ?? .what
                }
            }
            switch step {
            case .what:
                // Tapping a picture moves on by itself; this is only for
                // coming back.
                SakugaButton(title: "Next", impact: .light, isFullWidth: true) { step = .wrong }
                    .disabled(!hasPickedKind)
            case .wrong:
                SakugaButton(title: "Next", impact: .light, isFullWidth: true) {
                    isTyping = false
                    step = .bad
                }
                .disabled(!viewModel.canSubmit)
            case .bad:
                SakugaButton(title: "Send It", isFullWidth: true, isLoading: viewModel.isSubmitting || viewModel.isCheckingFirst, action: submit)
                    .disabled(!viewModel.canSubmit || !hasPickedPriority)
            }
        }
    }

    private func close() {
        if viewModel.hasChanges { showsDiscardPrompt = true } else { dismiss() }
    }

    private func attach(_ items: [PhotosPickerItem]) async {
        var originals: [Data] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) { originals.append(data) }
        }
        pickerItems = []
        await viewModel.attachPhotos(originals)
    }

    private func submit() {
        Task {
            if await viewModel.shouldTryFirst() { return }
            send()
        }
    }

    private func send() {
        Task {
            if await viewModel.submit() != nil {
                feedback?.play(.celebrate)
                toasts.success("Sent! Your landlord has it.", mood: .requestSubmitted)
                dismiss()
            }
        }
    }
}

// MARK: - Plain words

private extension TicketCategory {
    var tenantTitle: String {
        switch self {
        case .plumbing: "Water"
        case .electrical: "Power"
        case .hvac: "Heat and air"
        case .appliance: "Appliance"
        case .general: "Something else"
        }
    }

    var tenantExamples: String {
        switch self {
        case .plumbing: "Leaks, drains, toilet"
        case .electrical: "Lights, outlets"
        case .hvac: "Too cold, too hot"
        case .appliance: "Fridge, stove"
        case .general: "Doors, bugs, walls"
        }
    }

    /// What it usually is, one tap each.
    var commonProblems: [String] {
        switch self {
        case .plumbing: ["Tap is leaking", "Drain is blocked", "Toilet won't flush", "No hot water"]
        case .electrical: ["Light won't work", "Outlet is dead", "Breaker keeps tripping", "No power"]
        case .hvac: ["No heat", "Too hot", "Strange noise", "Thermostat is broken"]
        case .appliance: ["Fridge isn't cold", "Stove won't work", "Washer won't drain", "Dishwasher leaks"]
        case .general: ["Mice or bugs", "Door won't lock", "Window is broken", "Stain or mould"]
        }
    }
}

private extension TicketPriority {
    var tenantTitle: String {
        switch self {
        case .urgent: "Right now!"
        case .high: "In a day or two"
        case .medium: "This week"
        case .low: "No rush"
        }
    }

    var tenantDetail: String {
        switch self {
        case .urgent: "Flood, no heat, unsafe"
        case .high: "Hard to live with"
        case .medium: "Annoying"
        case .low: "Whenever"
        }
    }

    var tenantSymbol: String {
        switch self {
        case .urgent: "flame.fill"
        case .high: "exclamationmark"
        case .medium: "calendar"
        case .low: "leaf.fill"
        }
    }
}
