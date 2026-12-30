//
//  ListingViews.swift
//  RentalApp (Purrperty)
//
//  Listings — The listings page, and the editor: photos, words (written
//  from the facts, or by Purr with Premium), a Human Rights Code check as
//  you type, the details, and where it goes (a link, the feed, a posting
//  kit for sites without one).
//

import SwiftUI
import PhotosUI

// MARK: - List

struct ListingListView: View {

    @State private var viewModel: ListingListViewModel

    init(container: AppContainer) {
        _viewModel = State(initialValue: ListingListViewModel(repository: container.lifecycle.listings))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 3).padding(DS.Spacing.lg).frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded(let all):
                if all.isEmpty {
                    DSEmptyState(icon: "megaphone", title: "No listings yet",
                                 message: "Open a vacant unit and tap Advertise. Purr writes it from the unit's details and checks the wording.",
                                 mood: .vacancy)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                            section("Live", viewModel.live, lift: .hot)
                            section("Drafts and paused", viewModel.drafts, lift: .soft)
                            section("Rented", viewModel.rented, lift: .flat)
                        }
                        .padding(DS.Spacing.lg)
                        .padding(.bottom, DS.Spacing.huge)
                    }
                }
            }
        }
        .background(DS.Colors.background)
        .navigationTitle("Listings")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            InkToolbarItem {
                headerLink("Showings", symbol: "calendar", to: .showings(listingID: nil))
                headerLink("Inquiries", symbol: "tray.full.fill", to: .leads(listingID: nil))
                headerLink("Applications", symbol: "doc.text.fill", to: .applications(listingID: nil))
            }
        }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    private func headerLink(_ title: String, symbol: String, to route: AppRoute) -> some View {
        NavigationLink(value: route) { InkIcon(symbol: symbol, size: 38) }
            .buttonStyle(SquishStyle(scale: 0.9))
            .accessibilityLabel(title)
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Domain.Listing], lift: InkLift) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text(title)
                    .font(DS.Typography.brand(.title3, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(items) { listing in
                    InkLinkCard(value: AppRoute.listing(listingID: listing.id.description), lift: lift) {
                        ListingCard(listing: listing)
                    }
                }
            }
        }
    }
}

struct ListingCard: View {
    let listing: Domain.Listing

    /// A draft nobody has written yet still says what it's for.
    static func placeholderTitle(_ listing: Domain.Listing) -> String {
        let size = listing.bedrooms == 0 ? "Studio" : "\(listing.bedrooms)-bedroom"
        return "\(size) · not written yet"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(listing.title.isEmpty ? Self.placeholderTitle(listing) : listing.title)
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                    .lineLimit(2)
                Spacer(minLength: 0)
                InkChip(text: listing.status.title, style: listing.status == .live ? .mint : listing.status == .leased ? .gold : .plain)
            }
            HStack(spacing: DS.Spacing.md) {
                Label(listing.rent.formatted(.currency(code: "CAD").precision(.fractionLength(0))), systemImage: "dollarsign.circle")
                if let days = listing.daysOnMarket() {
                    Label("\(days) day\(days == 1 ? "" : "s") listed", systemImage: "calendar")
                }
                if listing.viewCount > 0 { Label("\(listing.viewCount)", systemImage: "eye") }
                if !listing.photos.isEmpty { Label("\(listing.photos.count)", systemImage: "photo") }
            }
            .font(DS.Typography.brand(.caption, weight: .semibold))
            .foregroundStyle(DS.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Editor

struct ListingEditorView: View {

    @State private var viewModel: ListingEditorViewModel
    @State private var pick: [PhotosPickerItem] = []
    @State private var isShowingKit = false
    @Environment(\.container) private var container

    init(listingID: String, container: AppContainer) {
        _viewModel = State(initialValue: ListingEditorViewModel(listingID: listingID, container: container))
    }

    var body: some View {
        Group {
            if let error = viewModel.loadError {
                DSErrorView(error: error) { await viewModel.load() }
            } else if viewModel.listing != nil {
                form
            } else {
                DSListSkeleton(rows: 5).padding(DS.Spacing.lg).frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .background(DS.Colors.background)
        .navigationTitle("Listing")
        .navigationSubtitle(viewModel.placeName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if viewModel.isSaving || viewModel.isUploading { ProgressView() }
            }
        }
        .sheet(item: $viewModel.shared) { ShareLinkSheet(link: $0) }
        .sheet(isPresented: $isShowingKit) { PostingKitSheet(viewModel: viewModel) }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task { await viewModel.load() }
        .onDisappear { viewModel.saveOnLeave() }
    }

    @ViewBuilder
    private var form: some View {
        if let binding = Binding($viewModel.listing) {
            Form {
                Section {
                    statusHeader(binding.wrappedValue)
                        .listRowBackground(Color.clear)
                }

                Section {
                    photos(binding.wrappedValue)
                } header: {
                    Text("Photos")
                } footer: {
                    Text("The first photo is the cover. Show every room; landlords with 8+ photos get more serious inquiries.")
                }
                .inkFormRows()

                Section {
                    TextField("Title", text: binding.title)
                        .font(DS.Typography.brand(.headline, weight: .semibold))
                        .onChange(of: binding.wrappedValue.title) { viewModel.edited() }
                    TextField("Description", text: binding.description, axis: .vertical)
                        .lineLimit(5...16)
                        .onChange(of: binding.wrappedValue.description) { viewModel.edited() }
                    writeButton
                    ForEach(viewModel.issues) { WordingIssueRow(issue: $0) }
                } header: {
                    Text("Words")
                } footer: {
                    Text(viewModel.isHoldingBack
                         ? "Not saved: this listing is live, so the ad keeps its last words until the red flag is fixed."
                         : viewModel.issues.isEmpty
                         ? "Purr checks the wording against Ontario's Human Rights Code as you type. It's a helper, not legal advice."
                         : "Describe the home, not who should live there. Listings with a red flag can't be published.")
                        .foregroundStyle(viewModel.isHoldingBack ? DS.Colors.brandInk : DS.Colors.textSecondary)
                }
                .inkFormRows()

                Section("Details") {
                    LabeledContent("Rent") {
                        TextField("0", value: binding.rent, format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    DatePicker("Available", selection: Binding(
                        get: { binding.wrappedValue.availableOn ?? .now },
                        set: { binding.wrappedValue.availableOn = $0; viewModel.edited() }
                    ), displayedComponents: .date)
                    Stepper("\(binding.wrappedValue.bedrooms == 0 ? "Studio" : "\(binding.wrappedValue.bedrooms) bedroom")",
                            value: binding.bedrooms, in: 0...8)
                    TextField("Features, separated by commas", text: Binding(
                        get: { binding.wrappedValue.features.joined(separator: ", ") },
                        set: { binding.wrappedValue.features = Self.list($0) }), axis: .vertical)
                    TextField("Included in rent (e.g. Water, Heat)", text: Binding(
                        get: { binding.wrappedValue.utilitiesIncluded.joined(separator: ", ") },
                        set: { binding.wrappedValue.utilitiesIncluded = Self.list($0) }))
                    TextField("Parking", text: Binding(get: { binding.wrappedValue.parking ?? "" },
                                                        set: { binding.wrappedValue.parking = $0.isEmpty ? nil : $0 }))
                    TextField("Pets (e.g. Pets welcome)", text: Binding(get: { binding.wrappedValue.petsNote ?? "" },
                                                                          set: { binding.wrappedValue.petsNote = $0.isEmpty ? nil : $0 }))
                    Toggle("Show the unit number", isOn: binding.showUnitNumber)
                }
                .onChange(of: binding.wrappedValue.rent) { viewModel.edited() }
                .onChange(of: binding.wrappedValue.bedrooms) { viewModel.edited() }
                .onChange(of: binding.wrappedValue.features) { viewModel.edited() }
                .onChange(of: binding.wrappedValue.utilitiesIncluded) { viewModel.edited() }
                .onChange(of: binding.wrappedValue.parking) { viewModel.edited() }
                .onChange(of: binding.wrappedValue.petsNote) { viewModel.edited() }
                .onChange(of: binding.wrappedValue.showUnitNumber) { viewModel.edited() }
                .inkFormRows()

                Section {
                    DatePicker("Need someone by", selection: Binding(
                        get: { binding.wrappedValue.needsMoveInBy ?? binding.wrappedValue.availableOn ?? .now },
                        set: { binding.wrappedValue.needsMoveInBy = $0; viewModel.edited() }), displayedComponents: .date)
                    Toggle("Smoking allowed", isOn: Binding(
                        get: { binding.wrappedValue.allowsSmoking ?? false },
                        set: { binding.wrappedValue.allowsSmoking = $0; viewModel.edited() }))
                    Stepper(binding.wrappedValue.maxOccupants.map { "Occupancy limit: \($0)" } ?? "Occupancy limit: not set",
                            value: Binding(get: { binding.wrappedValue.maxOccupants ?? 0 },
                                           set: { binding.wrappedValue.maxOccupants = $0 == 0 ? nil : $0; viewModel.edited() }),
                            in: 0...12)
                    NavigationLink(value: AppRoute.leads(listingID: binding.wrappedValue.id.description)) {
                        Label("Inquiries", systemImage: "tray.full")
                    }
                    NavigationLink(value: AppRoute.showings(listingID: binding.wrappedValue.id.description)) {
                        Label("Showings", systemImage: "calendar.badge.clock")
                    }
                    NavigationLink(value: AppRoute.applications(listingID: binding.wrappedValue.id.description)) {
                        Label("Applications", systemImage: "doc.text.magnifyingglass")
                    }
                } header: {
                    Text("What you need")
                } footer: {
                    Text("Shown next to each inquiry's answers. The occupancy limit comes from fire and building codes, not a preference about families.")
                }
                .inkFormRows()

                ApplicationSettingsSection(listing: binding) { viewModel.edited() }

                Section {
                    Toggle("Include in the listing feed", isOn: binding.inFeed)
                        .onChange(of: binding.wrappedValue.inFeed) { viewModel.edited() }
                    Button("Share the listing page", systemImage: "link") { Task { await viewModel.shareLink() } }
                        .disabled(binding.wrappedValue.status != .live)
                    Button("Posting kit for Kijiji, Facebook and others", systemImage: "doc.on.clipboard") { isShowingKit = true }
                } header: {
                    Text("Where it goes")
                } footer: {
                    Text(binding.wrappedValue.status == .live
                         ? "Rental sites that read a feed pick it up on their own. Sites that don't get the posting kit."
                         : "Publish first, then share it.")
                }
                .inkFormRows()

                Section { actions(binding.wrappedValue).listRowBackground(Color.clear) }
            }
            .inkList()
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private static func list(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: Pieces

    private func statusHeader(_ listing: Domain.Listing) -> some View {
        HStack(spacing: DS.Spacing.md) {
            PurrMascot(mood: listing.status == .live ? .celebrate : .vacancy, size: 64)
            VStack(alignment: .leading, spacing: 4) {
                InkChip(text: listing.status.title, style: listing.status == .live ? .mint : .plain)
                Text(listing.daysOnMarket().map { "Live for \($0) day\($0 == 1 ? "" : "s") · \(listing.viewCount) views" }
                     ?? (listing.status == .leased ? "Rented. Nice work." : "Not published yet."))
                    .font(DS.Typography.brand(.subheadline, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
    }

    private func photos(_ listing: Domain.Listing) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(listing.photos) { photo in
                    ListingPhotoThumb(photo: photo, viewModel: viewModel)
                        .contextMenu {
                            Button(role: .destructive) { viewModel.removePhoto(photo) } label: { Label("Remove", systemImage: "trash") }
                        }
                }
                PhotosPicker(selection: $pick, maxSelectionCount: 12, matching: .images) {
                    Image(systemName: "camera.fill")
                        .font(DS.Typography.brandFixed(20, weight: .bold))
                        .foregroundStyle(DS.Ink.line)
                        .frame(width: 92, height: 92)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Ink.paper))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(DS.Ink.line, style: StrokeStyle(lineWidth: 2, dash: [5, 4])))
                }
                .accessibilityLabel("Add photos")
                .onChange(of: pick) { _, items in
                    guard !items.isEmpty else { return }
                    Task {
                        for item in items {
                            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                                await viewModel.addPhoto(image)
                            }
                        }
                        pick = []
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var writeButton: some View {
        if viewModel.writerUsesAI {
            Button {
                container.premium.require(.aiWriting) { Task { await viewModel.write() } }
            } label: {
                Label(viewModel.isWriting ? "Purr is writing…" : "Write it with Purr", systemImage: "sparkles")
            }
            .disabled(viewModel.isWriting)
        } else {
            Button {
                Task { await viewModel.write() }
            } label: {
                Label(viewModel.isWriting ? "Writing…" : "Write it from the details", systemImage: "text.badge.plus")
            }
            .disabled(viewModel.isWriting)
        }
    }

    @ViewBuilder
    private func actions(_ listing: Domain.Listing) -> some View {
        VStack(spacing: DS.Spacing.sm) {
            switch listing.status {
            case .draft, .paused, .unknown:
                DSButton(title: listing.status == .paused ? "Put it back up" : "Publish", icon: "megaphone.fill", isFullWidth: true) {
                    Task { await viewModel.setStatus(.live) }
                }
                .disabled(!viewModel.canPublish)
                if let blocker = viewModel.publishBlocker {
                    Text(blocker)
                        .font(DS.Typography.brand(.caption, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
            case .live:
                DSButton(title: "Mark as rented", icon: "key.fill", isFullWidth: true) { Task { await viewModel.setStatus(.leased) } }
                DSButton(title: "Pause", variant: .ghost, isFullWidth: true) { Task { await viewModel.setStatus(.paused) } }
            case .leased:
                EmptyView()
            }
        }
    }
}

// MARK: - Pieces

private struct ListingPhotoThumb: View {
    let photo: Domain.Listing.Photo
    let viewModel: ListingEditorViewModel
    @State private var url: URL?

    var body: some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { DS.Ink.tone }
            .frame(width: 92, height: 92)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.Ink.line, lineWidth: 2))
            .task { url = await viewModel.photoURL(photo) }
            .accessibilityLabel(photo.caption ?? "Listing photo")
    }
}

private struct WordingIssueRow: View {
    let issue: ListingWordingIssue

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: issue.blocksPublishing ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(issue.blocksPublishing ? DS.Colors.brandInk : DS.Colors.accentGoldInk)
                Text(issue.title).font(DS.Typography.brand(.headline, weight: .bold))
                Spacer(minLength: 0)
                InkChip(text: issue.blocksPublishing ? "Remove" : "Check", style: issue.blocksPublishing ? .hot : .gold)
            }
            Text("\u{201C}\(issue.matched)\u{201D}")
                .font(DS.Typography.brand(.caption, weight: .semibold))
                .foregroundStyle(DS.Colors.textSecondary)
            Text(issue.explanation).font(DS.Typography.brand(.subheadline, weight: .medium))
            if let suggestion = issue.suggestion {
                Label(suggestion, systemImage: "lightbulb.fill")
                    .font(DS.Typography.brand(.caption, weight: .semibold))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The ad for sites that don't take a feed, and the feed for those that do.
private struct PostingKitSheet: View {
    let viewModel: ListingEditorViewModel
    @State private var didCopy = false
    @State private var photoURLs: [URL] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                    Text("Kijiji, Facebook Marketplace and Craigslist don't take listing feeds, so copy the ad and photos and post them yourself. It takes two minutes.")
                        .font(DS.Typography.brand(.subheadline, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                    Text(viewModel.postingText)
                        .font(DS.Typography.brand(.body, weight: .medium))
                        .textSelection(.enabled)
                        .padding(DS.Spacing.md)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .inkPanel(radius: 14, lift: .soft)
                    DSButton(title: didCopy ? "Copied" : "Copy the ad", icon: didCopy ? "checkmark" : "doc.on.doc", isFullWidth: true) {
                        UIPasteboard.general.string = viewModel.postingText
                        didCopy = true
                    }
                    if !photoURLs.isEmpty {
                        ShareLink(items: photoURLs) {
                            Label("Save or share the \(photoURLs.count) photos", systemImage: "photo.on.rectangle")
                                .font(DS.Typography.brand(.headline, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DS.Spacing.md)
                                .foregroundStyle(DS.Ink.line)
                                .inkPanel(radius: 16, lift: .soft)
                        }
                    }

                    Divider()
                    Text("Listing feed")
                        .font(DS.Typography.brand(.title3, weight: .bold))
                    Text("Rental sites that read a feed (ask them for \u{201C}feed\u{201D} or \u{201C}XML/JSON import\u{201D}) take this address and keep your live listings in sync. Making a new one turns the old one off.")
                        .font(DS.Typography.brand(.subheadline, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                    if let url = viewModel.feedURL {
                        Text(url.absoluteString).font(.caption.monospaced()).textSelection(.enabled)
                        ShareLink(item: url) { Label("Share the feed address", systemImage: "square.and.arrow.up") }
                    } else if viewModel.feedUnavailable {
                        Text("The feed starts working once Purrperty is connected to its server.")
                            .font(DS.Typography.brand(.caption, weight: .semibold))
                            .foregroundStyle(DS.Colors.textSecondary)
                    } else {
                        DSButton(title: "Make a feed address", icon: "dot.radiowaves.left.and.right", variant: .secondary, isFullWidth: true) {
                            Task { await viewModel.makeFeed() }
                        }
                    }
                }
                .padding(DS.Spacing.lg)
            }
            .navigationTitle("Posting kit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task {
                var urls: [URL] = []
                for photo in viewModel.listing?.photos ?? [] {
                    if let url = await viewModel.photoURL(photo), url.isFileURL { urls.append(url) }
                }
                photoURLs = urls
            }
        }
    }
}
