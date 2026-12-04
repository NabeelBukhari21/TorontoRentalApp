//
//  NewMaintenanceRequestView.swift
//  RentalApp (Purrperty)
//
//  Maintenance — The new-request form: where, what, how urgent, photos
//  and access. A system form in a sheet, with Cancel and Add in the
//  standard places, like Reminders or Calendar.
//

import SwiftUI
import PhotosUI

struct NewMaintenanceRequestView: View {

    @State private var viewModel: NewMaintenanceRequestViewModel
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var videoItem: PhotosPickerItem?
    @State private var showsDiscardPrompt = false
    @FocusState private var focus: Field?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.toasts) private var toasts

    private enum Field { case title, details }

    init(container: AppContainer, fixedLocation: RequestLocation? = nil, prefill: RepairPrefill? = nil) {
        _viewModel = State(initialValue: NewMaintenanceRequestViewModel(
            maintenance: container.maintenance,
            properties: container.properties,
            sync: container.sync,
            analytics: container.analytics,
            fixedLocation: fixedLocation,
            prefill: prefill,
            troubleshooter: fixedLocation == nil ? nil
                : RepairTroubleshooter(guide: container.lifecycle.homeGuide, remote: container.lifecycle.homeGuideRemote)
        ))
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            Form {
                locationSection
                .inkFormRows()
                problemSection
                .inkFormRows()
                prioritySection
                .inkFormRows()
                photosSection
                .inkFormRows()
                videoSection
                .inkFormRows()
                accessSection
                .inkFormRows()

                if let error = viewModel.errorMessage {
                    Section {
                        Label(error, symbol: .caution)
                            .foregroundStyle(.red)
                    }
                }
            }
            .inkList()
            .navigationTitle("New Request")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .task { await viewModel.load() }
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
                NavigationStack {
                    TryThisFirstView(tips: tips, onFixed: {
                        viewModel.troubleshooting = nil
                        toasts.success("Glad that sorted it", mood: .resolved)
                        dismiss()
                    }, onSend: {
                        viewModel.troubleshooting = nil
                        send()
                    })
                }
                .presentationDetents([.large])
                .tint(DS.Colors.brand)
            }
            .interactiveDismissDisabled(viewModel.hasChanges)
            .confirmationDialog("Discard this request?", isPresented: $showsDiscardPrompt, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", systemImage: AppSymbol.close.rawValue) {
                if viewModel.hasChanges { showsDiscardPrompt = true } else { dismiss() }
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            if viewModel.isSubmitting {
                ProgressView()
            } else {
                Button("Add", systemImage: AppSymbol.done.rawValue) { submit() }
                    .disabled(!viewModel.canSubmit)
            }
        }
    }

    // MARK: Where

    @ViewBuilder
    private var locationSection: some View {
        if let fixed = viewModel.fixedLocation {
            Section("Where") {
                LabeledContent("Home", value: "\(fixed.unitName), \(fixed.propertyName)")
            }
        } else {
            pickerLocationSection
        }
    }

    private var pickerLocationSection: some View {
        Section {
            Picker("Property", selection: propertySelection) {
                if viewModel.draft.propertyID == nil {
                    Text("Choose").tag(String?.none)
                }
                ForEach(viewModel.propertyOptions) { property in
                    Text(property.name).tag(String?.some(property.id))
                }
            }
            .disabled(viewModel.isLoadingProperties)

            if viewModel.draft.propertyID != nil {
                Picker("Unit", selection: unitSelection) {
                    Text("Common area").tag(String?.none)
                    ForEach(viewModel.unitOptions) { unit in
                        Text(unit.displayName).tag(String?.some(unit.id))
                    }
                }
                .disabled(viewModel.isLoadingUnits)

                if viewModel.draft.unitID != nil {
                    LabeledContent("Tenant", value: viewModel.draft.tenantName ?? "Vacant")
                }
            }
        } header: {
            Text("Where")
        }
    }

    // MARK: What

    private var problemSection: some View {
        @Bindable var viewModel = viewModel

        return Section {
            TextField("What's wrong?", text: $viewModel.draft.title)
                .focused($focus, equals: .title)
                .submitLabel(.next)
                .onSubmit { focus = .details }

            TextField("Details", text: $viewModel.draft.details, prompt: Text("Details (optional)"), axis: .vertical)
                .lineLimit(3...8)
                .focused($focus, equals: .details)

            Picker("Category", selection: $viewModel.draft.category) {
                ForEach(TicketCategory.allCases, id: \.self) { category in
                    Label(category.rawValue, systemImage: category.icon).tag(category)
                }
            }
        } header: {
            Text("Problem")
        } footer: {
            Text("For example, \"Kitchen sink leaking\".")
        }
    }

    // MARK: Urgency

    private var prioritySection: some View {
        @Bindable var viewModel = viewModel

        return Section {
            SakugaTabs(values: TicketPriority.allCases, title: \.title, selection: $viewModel.draft.priority)
                .padding(.vertical, 18)
                .padding(.trailing, 5)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        } header: {
            Text("Priority")
        } footer: {
            Text(priorityFooter)
        }
    }

    private var priorityFooter: String {
        if viewModel.isTenantReporting, viewModel.draft.priority == .urgent {
            return "No heat, no water, an active leak or anything unsafe. If anyone is in danger, call 911 first."
        }
        switch viewModel.draft.priority {
        case .urgent: return "No heat, no water, an active leak or anything unsafe."
        case .high:   return "Needs fixing within a day or two."
        case .medium: return "Needs fixing this week."
        case .low:    return "Whenever it's convenient."
        }
    }

    // MARK: Photos

    private var photosSection: some View {
        // Read on the main actor; PhotosPicker's label closure isn't.
        let isPreparing = viewModel.isPreparingPhotos

        return Section {
            if !viewModel.draft.photos.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(Array(viewModel.draft.photos.enumerated()), id: \.offset) { index, data in
                            AttachedPhoto(data: data, number: index + 1) {
                                withAnimation { viewModel.removePhoto(at: index) }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
            }

            PhotosPicker(
                selection: $pickerItems,
                maxSelectionCount: max(viewModel.remainingPhotoSlots, 1),
                matching: .images
            ) {
                HStack {
                    Label("Add Photos", systemImage: "photo.badge.plus")
                    if isPreparing {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(viewModel.remainingPhotoSlots == 0 || viewModel.isPreparingPhotos)
        } header: {
            Text("Photos")
        } footer: {
            Text("Up to \(MaintenanceRequestDraft.maxPhotos). A clear photo helps the vendor bring the right part.")
        }
    }

    // MARK: Video

    private var videoSection: some View {
        let isPreparing = viewModel.isPreparingVideo
        let pickTitle = viewModel.draft.video == nil ? "Add a Video" : "Replace Video"
        return Section {
            if viewModel.draft.video != nil {
                HStack {
                    Label("Video added", systemImage: "video.fill")
                    if let seconds = viewModel.videoSeconds {
                        Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    Spacer()
                    Button("Remove video", systemImage: "xmark.circle.fill") { withAnimation { viewModel.removeVideo() } }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(DS.Colors.textSecondary)
                }
            }
            PhotosPicker(selection: $videoItem, matching: .videos) {
                HStack {
                    Label(pickTitle, systemImage: "video.badge.plus")
                    if isPreparing {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(isPreparing)
        } header: {
            Text("Video")
        } footer: {
            Text("Up to a minute. Good for a leak, a noise or an error code.")
        }
    }

    // MARK: Access

    private var accessSection: some View {
        @Bindable var viewModel = viewModel

        return Section {
            Toggle(viewModel.isTenantReporting ? "OK to enter if I'm not home" : "Tenant allows entry",
                   isOn: $viewModel.draft.access.permissionToEnter.animation())
            if viewModel.draft.access.permissionToEnter {
                Picker("Best time", selection: $viewModel.draft.access.window) {
                    ForEach(AccessWindow.allCases) { window in
                        Text(window.rawValue).tag(window)
                    }
                }
            }
        } header: {
            Text("Access")
        } footer: {
            Text(accessFooter)
        }
    }

    private var accessFooter: String {
        switch (viewModel.isTenantReporting, viewModel.draft.access.permissionToEnter) {
        case (true, true):  "Someone may come in during this time to do the work."
        case (true, false): "Your landlord will give you 24 hours' written notice before anyone enters, unless it's an emergency."
        case (false, true): "The vendor can let themselves in during this time."
        case (false, false): "Without permission, give 24 hours' written notice before entering, unless it's an emergency."
        }
    }

    // MARK: Bindings

    private var propertySelection: Binding<String?> {
        Binding(
            get: { viewModel.draft.propertyID },
            set: { id in Task { await viewModel.selectProperty(id: id) } }
        )
    }

    private var unitSelection: Binding<String?> {
        Binding(
            get: { viewModel.draft.unitID },
            set: { viewModel.selectUnit(id: $0) }
        )
    }

    // MARK: Actions

    private func attach(_ items: [PhotosPickerItem]) async {
        var originals: [Data] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) {
                originals.append(data)
            }
        }
        pickerItems = []
        await viewModel.attachPhotos(originals)
    }

    private func submit() {
        focus = nil
        Task {
            if await viewModel.shouldTryFirst() { return }
            send()
        }
    }

    private func send() {
        Task {
            if let ticket = await viewModel.submit() {
                toasts.success("Request added: \(ticket.title)", mood: .requestSubmitted)
                dismiss()
            }
        }
    }
}

// MARK: - Attached Photo

/// A thumbnail with a remove button. Equatable on its data, so typing in
/// the form doesn't decode every photo again.
private struct AttachedPhoto: View, Equatable {

    let data: Data
    let number: Int
    let onRemove: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.data == rhs.data && lhs.number == rhs.number
    }

    var body: some View {
        Group {
            if let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.secondary.opacity(0.2)
            }
        }
        .frame(width: 84, height: 84)
        .clipShape(.rect(cornerRadius: 12))
        .overlay(alignment: .topTrailing) {
            Button("Remove photo \(number)", systemImage: "xmark.circle.fill", action: onRemove)
                .labelStyle(.iconOnly)
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .black.opacity(0.6))
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44, alignment: .topTrailing)
                .padding(2)
                .buttonStyle(.plain)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Photo \(number)")
    }
}

// MARK: - Previews

#Preview("New request") {
    NewMaintenanceRequestView(container: .preview)
}

// MARK: - Picked video

/// A video from Photos, copied to a temporary file the form owns.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory.appending(path: "request-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}
