//
//  HomeGuideEditorView.swift
//  RentalApp (Purrperty)
//
//  Home Guide — The landlord writes the guide for a building or one unit,
//  and answers what tenants asked that it didn't cover.
//

import SwiftUI

struct HomeGuideEditorView: View {

    @State private var viewModel: HomeGuideEditorViewModel
    @Environment(\.container) private var container

    init(propertyID: String, unitID: String?, container: AppContainer) {
        _viewModel = State(initialValue: HomeGuideEditorViewModel(
            propertyID: propertyID,
            unitID: unitID,
            repository: container.lifecycle.homeGuide,
            properties: container.properties
        ))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 4)
                    .padding(DS.Spacing.lg)
                    .frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded(let guide):
                content(guide)
            }
        }
        .background(DS.Colors.background)
        .navigationTitle("Home Guide")
        .navigationSubtitle(viewModel.placeName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { viewModel.newEntry() } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add to the guide")
            }
        }
        .sheet(item: $viewModel.draft) { draft in
            HomeGuideEntryForm(draft: draft, unitID: viewModel.unitID) { saved in
                await viewModel.save(saved)
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task { await viewModel.load() }
    }

    private func content(_ guide: HomeGuide) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                summary(guide).dsEntrance(index: 0)
                if !viewModel.questions.isEmpty {
                    questions.dsEntrance(index: 1)
                }
                if !viewModel.missingTemplates.isEmpty {
                    templates(isEmpty: guide.isEmpty).dsEntrance(index: 2)
                }
                ForEach(guide.sections, id: \.section) { group in
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        HomeGuideSectionHeader(section: group.section)
                        ForEach(group.entries) { entry in
                            // A tap gesture, not a Button: the card's own Show and
                            // Copy buttons must win over "edit".
                            HomeGuideEntryCard(entry: entry, showsScope: viewModel.unitID != nil)
                                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .onTapGesture { viewModel.edit(entry) }
                                .accessibilityAction(named: "Edit") { viewModel.edit(entry) }
                                .contextMenu {
                                Button { viewModel.edit(entry) } label: { Label("Edit", systemImage: "pencil") }
                                Button(role: .destructive) {
                                    Task { await viewModel.delete(entry) }
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    }
                }
            }
            .padding(DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.huge)
        }
        .refreshable { await viewModel.load() }
    }

    // MARK: Summary

    private func summary(_ guide: HomeGuide) -> some View {
        InkBannerCard(title: viewModel.unitID == nil ? "Building guide" : "Home guide", lift: .ink) {
            InkChip(text: "\(guide.entries.count) \(guide.entries.count == 1 ? "entry" : "entries")", style: .gold)
        } content: {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Text(viewModel.unitID == nil
                     ? "Everyone in the building sees this in their portal."
                     : "This unit's tenants see these entries and the building's. Purr answers their questions from it.")
                    .font(DS.Typography.brand(.subheadline, weight: .medium))
                    .foregroundStyle(DS.Colors.textSecondary)
                if viewModel.privateCount > 0 {
                    Label("\(viewModel.privateCount) private: hidden until tapped, and never sent to AI.", systemImage: "lock.fill")
                        .font(DS.Typography.brand(.caption, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
            }
        }
    }

    // MARK: Questions

    private var questions: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack(spacing: DS.Spacing.sm) {
                Text("Tenants asked")
                    .font(DS.Typography.brand(.title3, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                InkChip(text: "\(viewModel.questions.count)", style: .hot)
            }
            Text("The guide didn't have these. Add the answer once, and Purr can answer it next time.")
                .font(DS.Typography.brand(.subheadline, weight: .medium))
                .foregroundStyle(DS.Colors.textSecondary)
            ForEach(viewModel.questions) { question in
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Text("“\(question.question)”")
                        .font(DS.Typography.brand(.headline, weight: .semibold))
                        .foregroundStyle(DS.Ink.line)
                    Text(question.createdAt.formatted(.relative(presentation: .named)))
                        .font(DS.Typography.brand(.caption, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                    HStack(spacing: DS.Spacing.sm) {
                        DSButton(title: "Answer in guide", icon: "plus", size: .small) {
                            viewModel.answer(question)
                        }
                        DSButton(title: "Dismiss", variant: .ghost, size: .small) {
                            Task { await viewModel.dismiss(question) }
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .inkPanel(radius: 16, lift: .hot)
            }
        }
    }

    // MARK: Templates

    private func templates(isEmpty: Bool) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            if isEmpty {
                MascotGuide(mood: .help, message: "Start with the basics. Tenants ask about these first.", mascotSize: 80)
            } else {
                Text("Add the basics")
                    .font(DS.Typography.brand(.title3, weight: .bold))
                    .foregroundStyle(DS.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(viewModel.missingTemplates) { template in
                Button { viewModel.newEntry(template) } label: {
                    HStack(spacing: DS.Spacing.md) {
                        Image(systemName: template.section.symbol)
                            .font(DS.Typography.brandFixed(14, weight: .bold))
                            .foregroundStyle(DS.Ink.line)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(DS.Ink.paper))
                            .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2))
                        Text(template.title)
                            .font(DS.Typography.brand(.headline, weight: .semibold))
                            .foregroundStyle(DS.Ink.line)
                        Spacer(minLength: 0)
                        Image(systemName: "plus")
                            .font(DS.Typography.brandFixed(13, weight: .heavy))
                            .foregroundStyle(DS.Colors.brandInk)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(DS.Ink.paper))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(DS.Ink.line, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [7, 6]))
                    )
                }
                .buttonStyle(DSPressStyle(scale: 0.98))
                .accessibilityLabel("Add \(template.title)")
            }
        }
    }
}

/// The draft's own id: nil for a new entry, which is fine for one sheet.
extension HomeGuideEntryDraft: Identifiable {}

// MARK: - Form

/// Writes one entry.
struct HomeGuideEntryForm: View {

    @State private var draft: HomeGuideEntryDraft
    /// The unit whose guide this is, if any: offers "Only this unit".
    let unitID: String?
    let onSave: (HomeGuideEntryDraft) async -> Bool

    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(draft: HomeGuideEntryDraft, unitID: String?, onSave: @escaping (HomeGuideEntryDraft) async -> Bool) {
        _draft = State(initialValue: draft)
        self.unitID = unitID
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Section", selection: $draft.section) {
                        ForEach(Domain.HomeGuideEntry.Section.ordered) { section in
                            Label(section.title, systemImage: section.symbol).tag(section)
                        }
                    }
                }
                .inkFormRows()

                Section {
                    TextField("Title", text: $draft.title)
                        .font(DS.Typography.brand(.headline, weight: .semibold))
                    TextField("What tenants should know", text: $draft.body, axis: .vertical)
                        .lineLimit(4...12)
                } header: {
                    Text("Entry")
                } footer: {
                    if let problem = draft.problem, !draft.title.isEmpty {
                        Text(problem).foregroundStyle(DS.Colors.danger)
                    }
                }
                .inkFormRows()

                Section {
                    Toggle(isOn: $draft.isPrivate) {
                        Label("Private", systemImage: "lock.fill")
                    }
                } footer: {
                    Text("For passwords and door codes. Tenants see it hidden until they tap it, and it's never sent to AI.")
                }
                .inkFormRows()

                if let unitID {
                    Section {
                        Picker("Who sees it", selection: Binding(
                            get: { draft.unitID == nil },
                            set: { shared in draft.unitID = shared ? nil : unitID }
                        )) {
                            Text("Everyone in the building").tag(true)
                            Text("Only this unit").tag(false)
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } header: {
                        Text("Who sees it")
                    }
                    .inkFormRows()
                }
            }
            .inkList()
            .navigationTitle(draft.id == nil ? "Add to guide" : "Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        isSaving = true
                        Task {
                            if await onSave(draft) { dismiss() }
                            isSaving = false
                        }
                    }
                    .disabled(draft.problem != nil || isSaving)
                }
            }
        }
    }
}
