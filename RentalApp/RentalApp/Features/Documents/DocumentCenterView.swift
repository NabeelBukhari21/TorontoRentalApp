//
//  DocumentCenterView.swift
//  RentalApp (Purrperty)
//
//  Documents — The document center: drop zone with live uploads,
//  folders, search, type filters, tags, and animated grid ⇄ list
//  layouts with a PDF preview sheet.
//

import SwiftUI
import QuickLook
import UniformTypeIdentifiers

struct DocumentCenterView: View {

    @Environment(\.container) private var container
    @State private var viewModel: DocumentsViewModel

    /// Builds against the app's shared graph.
    init() {
        self.init(container: .shared)
    }

    init(container: AppContainer) {
        _viewModel = State(initialValue: DocumentsViewModel(repository: container.documents))
    }

    @Namespace private var layoutNamespace
    @State private var isImporting = false
    private let gridColumns = [
        GridItem(.flexible(), spacing: DS.Spacing.md),
        GridItem(.flexible(), spacing: DS.Spacing.md)
    ]

    // MARK: Body

    var body: some View {
        ZStack {
            DSAmbientBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: DS.Spacing.lg) {

                    if isBare {
                        PurrPlayStage(mood: .documentsEmpty, game: .papers, purrSize: 240) {
                            SayBubble { Text("No papers yet. Drop some, I'll file them!") }
                        }
                    }

                    // Drop zone: the one way in, by drag or by tap.
                    DocDropZone(isTargeted: viewModel.isDropTargeted) {
                        isImporting = true
                    }
                    .dropDestination(for: URL.self) { urls, _ in
                        Task { await viewModel.importFiles(urls) }
                        return !urls.isEmpty
                    } isTargeted: { targeted in
                        withAnimation(DS.Motion.bouncy) {
                            viewModel.isDropTargeted = targeted
                        }
                    }
                    .dsEntrance(index: 0)

                    // Active uploads.
                    if !viewModel.uploads.isEmpty {
                        VStack(spacing: DS.Spacing.sm) {
                            ForEach(viewModel.uploads) { upload in
                                DocUploadRow(upload: upload)
                            }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    // Folders.
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.sm) {
                            ForEach(Array(viewModel.folders.enumerated()), id: \.element.id) { index, folder in
                                DocFolderCard(
                                    folder: folder,
                                    count: viewModel.fileCount(in: folder.id),
                                    isSelected: viewModel.selectedFolderID == folder.id
                                ) {
                                    withAnimation(DS.Motion.smooth) {
                                        viewModel.selectedFolderID = viewModel.selectedFolderID == folder.id ? nil : folder.id
                                    }
                                }
                                .dsEntrance(index: 1 + index)
                            }
                        }
                        .padding(.horizontal, 1)
                        .padding(.vertical, 3)
                    }
                    .scrollClipDisabled()

                    // Search and filters only once there are files to sort.
                    if viewModel.totalFileCount > 0 {
                        // Search + layout toggle.
                        HStack(spacing: DS.Spacing.md) {
                            DSSearchBar(text: $viewModel.searchText, placeholder: "Search files, tags…")

                            layoutToggle
                        }
                        .dsEntrance(index: 6)

                        // Type filter tabs.
                        SakugaTabs(values: [nil] + DocFileType.allCases.map(Optional.some),
                                   title: { $0?.rawValue ?? "All" },
                                   selection: Binding(get: { viewModel.typeFilter },
                                                      set: { type in withAnimation(DS.Motion.smooth) { viewModel.typeFilter = type } }))
                            .padding(.top, 14).padding(.trailing, 5)
                        .dsEntrance(index: 7)

                        // Tag chips.
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: DS.Spacing.sm) {
                                ForEach(viewModel.allTags, id: \.self) { tag in
                                    DocTagChip(tag: tag, isSelected: viewModel.selectedTags.contains(tag)) {
                                        withAnimation(DS.Motion.smooth) {
                                            viewModel.toggleTag(tag)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 1)
                        }
                        .dsEntrance(index: 8)
                    }

                    // Files.
                    filesContent
                }
                .padding(DS.Spacing.lg)
                .padding(.bottom, DS.Spacing.huge)
                .animation(DS.Motion.smooth, value: viewModel.filteredFiles.map(\.id))
                .animation(DS.Motion.smooth, value: viewModel.uploads.map(\.id))
            }
        }
        .navigationTitle("Documents")
        .navigationSubtitle(viewModel.totalFileCount == 0
            ? "No files yet"
            : "\(viewModel.totalFileCount) files · \(viewModel.folders.count) folders")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            InkToolbarItem {
                NavigationLink(value: AppRoute.signatures) { InkIcon(symbol: "signature", size: 38) }
                    .buttonStyle(SquishStyle(scale: 0.9))
                    .accessibilityLabel("Signatures")
            }
        }
        .task { await viewModel.load() }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .documents) {
                await viewModel.refresh()
            }
        }
        .refreshable { await viewModel.refresh() }
        // Real files: the system picker in, Quick Look out (which shares
        // and saves to Files on its own).
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await viewModel.importFiles(urls) }
            }
        }
        .quickLookPreview($viewModel.previewURL)
        .alert("Import failed", isPresented: Binding(get: { viewModel.importError != nil }, set: { if !$0 { viewModel.importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.importError ?? "")
        }
    }

    // MARK: Layout Toggle

    private var layoutToggle: some View {
        HStack(spacing: 2) {
            toggleButton(icon: "square.grid.2x2.fill", active: viewModel.isGrid) {
                withAnimation(DS.Motion.smooth) { viewModel.isGrid = true }
            }
            toggleButton(icon: "list.bullet", active: !viewModel.isGrid) {
                withAnimation(DS.Motion.smooth) { viewModel.isGrid = false }
            }
        }
        .padding(3)
        .background(DS.Colors.surfaceRaised, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                .strokeBorder(DS.Colors.outline, lineWidth: 1)
        )
    }

    private func toggleButton(icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(DS.Typography.brandFixed(14, weight: .semibold))
                .foregroundStyle(active ? DS.Colors.textOnBrand : DS.Colors.textSecondary)
                .frame(width: 40, height: 38)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                            .fill(DS.Gradients.brand)
                            .matchedGeometryEffect(id: "doc.layout.pill", in: layoutNamespace)
                    }
                }
        }
        .buttonStyle(DSPressStyle(scale: 0.92))
    }

    // MARK: Files Content

    /// True when a search, folder, type or tag is hiding files.
    private var isNarrowed: Bool {
        !viewModel.searchText.trimmingCharacters(in: .whitespaces).isEmpty
            || viewModel.selectedFolderID != nil || viewModel.typeFilter != nil || !viewModel.selectedTags.isEmpty
    }

    /// Loaded, and not one file.
    private var isBare: Bool {
        !viewModel.isLoading && viewModel.error == nil && viewModel.totalFileCount == 0 && !isNarrowed
    }

    @ViewBuilder
    private var filesContent: some View {
        if viewModel.isLoading {
            DSCardSkeleton(cards: 3)
        } else if let error = viewModel.error {
            DSErrorView(error: error) { await viewModel.retry() }
        } else if isBare {
            // Purr and the drop zone, above, say it all.
            EmptyView()
        } else if viewModel.isEmpty {
            DSEmptyState(
                icon: DS.Icons.documents,
                title: "No documents found",
                message: "Try a different search or filter.",
                mood: .noResults,
                isCompact: true
            )
            .padding(.top, DS.Spacing.xl)
        } else if viewModel.isGrid {
            LazyVGrid(columns: gridColumns, spacing: DS.Spacing.md) {
                ForEach(Array(viewModel.filteredFiles.enumerated()), id: \.element.id) { index, file in
                    DocFileGridCard(
                        file: file,
                        onOpen: { viewModel.open(file) },
                        onFavorite: { Task { await viewModel.toggleFavorite(file.id) } }
                    )
                    .matchedGeometryEffect(id: file.id, in: layoutNamespace)
                    .dsEntrance(index: min(9 + index, 16))
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
        } else {
            LazyVStack(spacing: DS.Spacing.sm) {
                ForEach(Array(viewModel.filteredFiles.enumerated()), id: \.element.id) { index, file in
                    DocFileListRow(
                        file: file,
                        onOpen: { viewModel.open(file) },
                        onFavorite: { Task { await viewModel.toggleFavorite(file.id) } }
                    )
                    .matchedGeometryEffect(id: file.id, in: layoutNamespace)
                    .dsEntrance(index: min(9 + index, 16))
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
            }
        }
    }

}

// MARK: - Previews

#Preview("Document Center") {
    NavigationStack {
        DocumentCenterView()
    }
    .environment(AppRouter())
}
