//
//  ShowingViews.swift
//  RentalApp (Purrperty)
//
//  Showings — Viewing times by day, who's coming, check-in and no-shows.
//  People book from the listing's public page; staff can book a lead who
//  called. In a home someone lives in, Purrperty checks RTA s.26(3) and
//  drafts the message to the tenant.
//

import SwiftUI

// MARK: - Showings

struct ShowingsView: View {

    @State private var viewModel: ShowingsViewModel
    @State private var isAdding = false
    @State private var open: Domain.ShowingSlot?
    @State private var telling: TenantToTell?

    init(listingID: String?, container: AppContainer) {
        _viewModel = State(initialValue: ShowingsViewModel(listingID: listingID, container: container))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                DSListSkeleton(rows: 4).padding(DS.Spacing.lg).frame(maxHeight: .infinity, alignment: .top)
            case .failed(let error):
                DSErrorView(error: error) { await viewModel.load() }
            case .loaded:
                content
            }
        }
        .background(DS.Colors.background)
        .navigationTitle("Showings")
        .navigationSubtitle(viewModel.listing?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { isAdding = true } label: { Image(systemName: "calendar.badge.plus") }
                    .accessibilityLabel("Add viewing times")
                    .disabled(viewModel.openListings.isEmpty)
            }
        }
        .sheet(isPresented: $isAdding) {
            NavigationStack { NewShowingView(viewModel: viewModel) }
        }
        .sheet(item: $open) { slot in
            NavigationStack { ShowingDetailView(slotID: slot.id, viewModel: viewModel) }
        }
        .sheet(item: $telling) { item in
            NavigationStack { TellTenantView(item: item, viewModel: viewModel) }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(viewModel.errorMessage ?? "") }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                ForEach(viewModel.tenantsToTell, id: \.listing.id) { group in
                    TellTenantCard(name: group.occupancy.tenantName, count: group.slots.count,
                                   listing: viewModel.listingID == nil ? group.listing.title : nil) {
                        telling = TenantToTell(listing: group.listing, occupancy: group.occupancy, slots: group.slots)
                    }
                }
                if viewModel.slots.isEmpty {
                    DSEmptyState(icon: "calendar.badge.clock", title: "No viewing times yet",
                                 message: "Add a few times. People pick one on your listing's page, and you'll see who's coming here.",
                                 mood: .scheduledVisit,
                                 actionTitle: viewModel.openListings.isEmpty ? nil : "Add times",
                                 action: { isAdding = true })
                }
                section("Today", viewModel.today, lift: .hot)
                section("Coming up", viewModel.upcoming, lift: .soft)
                section("Recent", viewModel.recent, lift: .soft)
            }
            .padding(DS.Spacing.lg)
            .padding(.bottom, DS.Spacing.huge)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ slots: [Domain.ShowingSlot], lift: InkLift) -> some View {
        if !slots.isEmpty {
            Text(title)
                .font(DS.Typography.brand(.title3, weight: .bold))
                .foregroundStyle(DS.Ink.line)
                .accessibilityAddTraits(.isHeader)
            ForEach(slots) { slot in
                Button { open = slot } label: {
                    ShowingCard(slot: slot, taken: viewModel.taken(slot), outcome: viewModel.outcome(slot),
                                listing: viewModel.listingID == nil ? viewModel.listing(for: slot)?.title : nil,
                                lift: slot.status == .open && slot.endsAt > .now ? lift : .soft)
                }
                .buttonStyle(DSPressStyle(scale: 0.98))
            }
        }
    }
}

/// One listing's tenant who still needs to hear about viewing times.
struct TenantToTell: Identifiable {
    let listing: Domain.Listing
    let occupancy: ShowingOccupancy
    let slots: [Domain.ShowingSlot]
    var id: Domain.Identifier<Domain.Listing> { listing.id }
}

private struct TellTenantCard: View {
    let name: String
    let count: Int
    let listing: String?
    let action: () -> Void

    var body: some View {
        InkBannerCard(title: "Before anyone comes", lift: .hot) {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(name) lives here. Let them know when people are coming (RTA s.26(3)).")
                    .font(DS.Typography.brand(.subheadline, weight: .semibold))
                    .foregroundStyle(DS.Colors.textPrimary)
                if let listing {
                    Text(listing).font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
                }
                Button(action: action) {
                    Label(count == 1 ? "Write the message" : "Write the message (\(count) times)", systemImage: "text.bubble.fill")
                        .font(DS.Typography.brand(.subheadline, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(DS.Ink.line)
                        .inkPanel(radius: 12, lift: .soft, line: 2, drop: CGSize(width: 2, height: 3))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct ShowingCard: View {
    let slot: Domain.ShowingSlot
    let taken: Int
    let outcome: (came: Int, missed: Int)
    let listing: String?
    let lift: InkLift

    private var isPast: Bool { slot.endsAt <= .now }

    /// "2 came · 1 no-show", or "Nobody booked".
    private var outcomeText: String {
        var parts: [String] = []
        if outcome.came > 0 { parts.append("\(outcome.came) came") }
        if outcome.missed > 0 { parts.append(outcome.missed == 1 ? "1 no-show" : "\(outcome.missed) no-shows") }
        if parts.isEmpty { return taken > 0 ? "Not checked in" : "Nobody booked" }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(spacing: 0) {
                Text(slot.startsAt.formatted(PropertyTime.style(.dateTime.weekday(.abbreviated))).uppercased())
                    .font(DS.Typography.brandFixed(11, weight: .bold))
                    .foregroundStyle(DS.Colors.textSecondary)
                Text(slot.startsAt.formatted(PropertyTime.style(.dateTime.day())))
                    .font(DS.Typography.brandFixed(24, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
            }
            .frame(width: 44)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(PropertyTime.range(slot.startsAt, slot.endsAt))
                    .font(DS.Typography.brand(.headline, weight: .bold))
                    .foregroundStyle(DS.Ink.line)
                if let listing {
                    Text(listing).font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary).lineLimit(1)
                }
                HStack(spacing: 6) {
                    if slot.status == .cancelled {
                        InkChip(text: "Cancelled")
                    } else if isPast {
                        InkChip(text: outcomeText, symbol: "clock.arrow.circlepath",
                                style: outcome.missed > 0 && outcome.came == 0 ? .hot : outcome.came > 0 ? .mint : .plain)
                    } else if slot.isGroup {
                        InkChip(text: "Group · \(taken) of \(slot.capacity)", symbol: "person.3.fill", style: taken > 0 ? .gold : .plain)
                    } else {
                        InkChip(text: taken > 0 ? "Booked" : "Open", symbol: "person.fill", style: taken > 0 ? .gold : .plain)
                    }
                    if slot.needsTenantInformed { InkChip(text: "Tell tenant", style: .hot) }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(DS.Typography.brandFixed(13, weight: .bold))
                .foregroundStyle(DS.Colors.textSecondary)
                .accessibilityHidden(true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inkPanel(radius: 18, lift: lift)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(slot.startsAt.formatted(PropertyTime.style(.dateTime.weekday(.wide).month(.wide).day().hour().minute()))), \(listing ?? ""), \(isPast ? outcomeText : slot.isGroup ? "\(taken) of \(slot.capacity) booked" : (taken > 0 ? "booked" : "open"))"))
    }
}

// MARK: - New times

struct NewShowingView: View {

    let viewModel: ShowingsViewModel
    @State private var form = NewShowingForm()
    @State private var listingID: String
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(viewModel: ShowingsViewModel) {
        self.viewModel = viewModel
        _listingID = State(initialValue: viewModel.listingID ?? viewModel.openListings.first?.id.description ?? "")
    }

    private var occupancy: ShowingOccupancy? { viewModel.occupancy[listingID] }
    private var problem: String? { form.problem(occupied: occupancy != nil) }

    var body: some View {
        Form {
            if viewModel.listingID == nil {
                Section {
                    Picker("Listing", selection: $listingID) {
                        ForEach(viewModel.openListings) { Text($0.title).tag($0.id.description) }
                    }
                }
                .inkFormRows()
            }

            Section {
                DatePicker("Starts", selection: $form.start, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                    .environment(\.timeZone, PropertyTime.zone)
                Picker("Length", selection: $form.minutes) {
                    ForEach(NewShowingForm.lengths, id: \.self) { Text(Self.length($0)).tag($0) }
                }
            } header: {
                Text("When")
            } footer: {
                if PropertyTime.differsFromDevice {
                    Text("Toronto time, where the home is.")
                }
            }
            .inkFormRows()

            Section {
                Picker("Kind", selection: $form.kind) {
                    ForEach(NewShowingForm.Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                switch form.kind {
                case .backToBack:
                    Picker("Each visit", selection: $form.visitMinutes) {
                        ForEach(NewShowingForm.visitLengths, id: \.self) { Text(Self.length($0)).tag($0) }
                    }
                case .group:
                    Stepper("Up to \(form.capacity) people", value: $form.capacity, in: 2...30)
                case .oneOnOne:
                    EmptyView()
                }
            } header: {
                Text("Who")
            } footer: {
                Text(form.kind == .backToBack
                     ? "\(form.slots(listingID: listingID).count) private visits. \(form.kind.explanation)"
                     : form.kind.explanation)
            }
            .inkFormRows()

            if let occupancy {
                Section {
                    Toggle("The tenancy is ending", isOn: $form.tenancyEnding)
                } header: {
                    Text("\(occupancy.tenantName) lives here")
                } footer: {
                    Text("Ontario lets you show a home someone lives in only once the tenancy is ending (they gave notice, you served notice, or you agreed in writing), between 8 a.m. and 8 p.m., and after telling them. Purrperty drafts that message next.")
                }
                .inkFormRows()
            }

            Section {
                TextField("e.g. Buzz 204, I'll meet you in the lobby", text: $form.visitorNote, axis: .vertical)
            } header: {
                Text("Note for visitors")
            } footer: {
                if let problem {
                    Text(problem).foregroundStyle(DS.Colors.danger)
                } else {
                    Text("Shown when they book, and in their reminder email.")
                }
            }
            .inkFormRows()
        }
        .inkList()
        .task(id: listingID) { await viewModel.loadOccupancy(listingID: listingID) }
        .navigationTitle("Add viewing times")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    isSaving = true
                    Task {
                        if await viewModel.add(form, listingID: listingID) { dismiss() }
                        isSaving = false
                    }
                }
                .disabled(problem != nil || listingID.isEmpty || isSaving)
            }
        }
    }

    static func length(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

// MARK: - One time

struct ShowingDetailView: View {

    let slotID: Domain.ShowingSlot.ID
    let viewModel: ShowingsViewModel
    @State private var isBookingSomeone = false
    @State private var isConfirmingCancel = false
    @State private var walkInName = ""
    @State private var walkInContact = ""
    @State private var isAddingWalkIn = false
    @Environment(\.dismiss) private var dismiss

    private var slot: Domain.ShowingSlot? { viewModel.slots.first { $0.id == slotID } }

    var body: some View {
        if let slot {
            form(slot)
        } else {
            ProgressView()
        }
    }

    private func form(_ slot: Domain.ShowingSlot) -> some View {
        let listing = viewModel.listing(for: slot)
        let people = viewModel.bookings(in: slot)
        let tracker = viewModel.tracker
        return Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(slot.startsAt.formatted(PropertyTime.style(.dateTime.weekday(.wide).month(.wide).day())))
                        .font(DS.Typography.brand(.title2, weight: .bold))
                    Text("\(PropertyTime.range(slot.startsAt, slot.endsAt)) · \(slot.isGroup ? "group, up to \(slot.capacity)" : "one-on-one")")
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textSecondary)
                    if let listing {
                        Text(listing.title).font(DS.Typography.brand(.subheadline, weight: .medium)).padding(.top, 4)
                    }
                    if let note = slot.visitorNote {
                        Text("“\(note)”").font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
                    }
                }
                if slot.occupied {
                    Label(slot.tenantInformedAt.map { "Tenant told \($0.formatted(.relative(presentation: .named)))" } ?? "Tenant not told yet",
                          systemImage: slot.tenantInformedAt == nil ? "exclamationmark.bubble.fill" : "checkmark.bubble.fill")
                        .font(DS.Typography.brand(.subheadline, weight: .semibold))
                        .foregroundStyle(slot.tenantInformedAt == nil ? DS.Colors.danger : DS.Colors.success)
                }
            }
            .inkFormRows()

            if slot.status == .open && slot.endsAt > .now {
                Section {
                    if ShowingTracker.canTrack(slot) && tracker.canShowLiveActivities {
                        Toggle("Show on Lock Screen", isOn: Binding(
                            get: { tracker.trackedSlotIDs.contains(slot.id.description) },
                            set: { on in
                                Task {
                                    if on { _ = await tracker.track(slot, title: listing?.title ?? "Showing", bookings: viewModel.bookings) }
                                    else { await tracker.stopTracking(slot.id.description) }
                                }
                            }))
                    }
                    if slot.startsAt.addingTimeInterval(-ShowingTracker.reminderLead) > .now {
                        Toggle("Remind me 30 minutes before", isOn: Binding(
                            get: { tracker.remindedSlotIDs.contains(slot.id.description) },
                            set: { on in
                                Task {
                                    if on { _ = await tracker.remind(slot, title: listing?.title ?? "Showing", booked: viewModel.taken(slot)) }
                                    else { await tracker.cancelReminder(slot.id.description) }
                                }
                            }))
                    }
                }
                .inkFormRows()
            }

            Section {
                if people.isEmpty {
                    Text("Nobody yet. Share the listing's page so people can pick this time.")
                        .font(DS.Typography.brand(.subheadline, weight: .medium))
                        .foregroundStyle(DS.Colors.textSecondary)
                }
                ForEach(people) { booking in
                    BookingRow(booking: booking, isPast: slot.startsAt <= .now) { status in
                        Task { await viewModel.setStatus(status, for: booking) }
                    }
                }
                if viewModel.hasRoom(slot) {
                    Menu {
                        let leads = viewModel.leadsToBook(for: slot)
                        if !leads.isEmpty {
                            Section("People who asked") {
                                ForEach(leads) { lead in
                                    Button(lead.name) { Task { _ = await viewModel.book(lead, into: slot) } }
                                }
                            }
                        }
                        Button("Someone else…", systemImage: "person.badge.plus") { isAddingWalkIn = true }
                    } label: {
                        Label("Book someone", systemImage: "plus.circle.fill")
                            .font(DS.Typography.brand(.subheadline, weight: .bold))
                    }
                }
            } header: {
                Text(slot.isGroup ? "Who's coming · \(viewModel.taken(slot)) of \(slot.capacity)" : "Who's coming")
            }
            .inkFormRows()

            if slot.status == .open && slot.endsAt > .now {
                Section {
                    Button("Cancel this time", role: .destructive) { isConfirmingCancel = true }
                } footer: {
                    Text("Everyone booked loses their seat. Let them know: their details are above.")
                }
                .inkFormRows()
            }
        }
        .inkList()
        .navigationTitle("Showing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .confirmationDialog("Cancel this time?", isPresented: $isConfirmingCancel, titleVisibility: .visible) {
            Button("Cancel the showing", role: .destructive) { Task { await viewModel.cancel(slot) } }
            Button("Keep it", role: .cancel) {}
        }
        .alert("Book someone", isPresented: $isAddingWalkIn) {
            TextField("Name", text: $walkInName)
            TextField("Email or phone", text: $walkInContact)
            Button("Book") {
                Task {
                    _ = await viewModel.book(name: walkInName, contact: walkInContact, into: slot)
                    walkInName = ""; walkInContact = ""
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

private struct BookingRow: View {
    let booking: Domain.ShowingBooking
    let isPast: Bool
    let setStatus: (Domain.ShowingBooking.Status) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(booking.name).font(DS.Typography.brand(.headline, weight: .bold))
                    .strikethrough(booking.status == .cancelled)
                if let contact = booking.email ?? booking.phone {
                    Text(contact).font(DS.Typography.brand(.caption, weight: .medium)).foregroundStyle(DS.Colors.textSecondary)
                }
            }
            Spacer(minLength: 0)
            InkChip(text: booking.status.title,
                    style: booking.status == .attended ? .mint : booking.status == .noShow ? .hot : .plain)
            Menu {
                if booking.status != .cancelled {
                    Button("Came", systemImage: "checkmark.circle") { setStatus(.attended) }
                    if isPast { Button("Didn't come", systemImage: "person.fill.xmark") { setStatus(.noShow) } }
                    if booking.status != .booked && !isPast { Button("Booked", systemImage: "arrow.uturn.backward") { setStatus(.booked) } }
                    if !isPast { Button("Cancel their seat", systemImage: "xmark", role: .destructive) { setStatus(.cancelled) } }
                }
                if let email = booking.email, let url = URL(string: "mailto:\(email)") {
                    Button("Email", systemImage: "envelope") { openURL(url) }
                }
                if let phone = booking.phone?.filter({ "+0123456789".contains($0) }) {
                    if let url = URL(string: "sms:\(phone)") { Button("Text", systemImage: "message") { openURL(url) } }
                    if let url = URL(string: "tel:\(phone)") { Button("Call", systemImage: "phone") { openURL(url) } }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(DS.Typography.brandFixed(20, weight: .semibold))
                    .foregroundStyle(DS.Ink.line)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Actions for \(booking.name)")
        }
    }
}

// MARK: - Telling the tenant

struct TellTenantView: View {

    let item: TenantToTell
    let viewModel: ShowingsViewModel
    @State private var text: String
    @State private var isSending = false
    @Environment(\.dismiss) private var dismiss

    init(item: TenantToTell, viewModel: ShowingsViewModel) {
        self.item = item
        self.viewModel = viewModel
        _text = State(initialValue: ShowingNotice.text(tenantName: item.occupancy.tenantName, slots: item.slots))
    }

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text)
                    .font(DS.Typography.brand(.body, weight: .medium))
                    .frame(minHeight: 280)
            } header: {
                Text("To \(item.occupancy.tenantName)")
            } footer: {
                Text("Sent in your Messages thread with them, which keeps a dated record. No written notice is needed for showings once a tenancy is ending, but telling them first is (RTA s.26(3)).")
            }
            .inkFormRows()

            Section {
                Button("I told them another way") {
                    Task {
                        try? await viewModel.markTold(item.slots)
                        dismiss()
                    }
                }
            } footer: {
                Text("In person or by phone. Purrperty notes the time.")
            }
            .inkFormRows()
        }
        .inkList()
        .navigationTitle("Tell your tenant")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Send") {
                    isSending = true
                    Task {
                        if await viewModel.tellTenant(text, occupancy: item.occupancy, slots: item.slots) { dismiss() }
                        isSending = false
                    }
                }
                .disabled(isSending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
