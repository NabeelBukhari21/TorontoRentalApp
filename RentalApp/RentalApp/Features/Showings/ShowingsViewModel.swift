//
//  ShowingsViewModel.swift
//  RentalApp (Purrperty)
//
//  Showings — Viewing times for one listing or all of them, who's coming,
//  and which current tenants still need to be told (RTA s.26(3)(c)).
//

import Foundation
import Observation

@MainActor
@Observable
final class ShowingsViewModel {

    let listingID: String?
    private(set) var state: LoadState<[Domain.ShowingSlot]> = .idle
    private(set) var bookings: [Domain.ShowingBooking] = []
    private(set) var listings: [Domain.Listing] = []
    private(set) var leads: [Domain.Lead] = []
    /// Who lives in each listing's unit, by listing id. Absent = vacant.
    private(set) var occupancy: [String: ShowingOccupancy] = [:]
    var errorMessage: String?

    private let repository: ShowingRepositoryProtocol
    private let listingRepository: ListingRepositoryProtocol
    private let leadRepository: LeadRepositoryProtocol
    private let messages: MessageRepositoryProtocol
    let tracker = ShowingTracker.shared

    init(listingID: String?, container: AppContainer) {
        self.listingID = listingID
        repository = container.lifecycle.showings
        listingRepository = container.lifecycle.listings
        leadRepository = container.lifecycle.leads
        messages = container.messages
    }

    // MARK: Reading

    var slots: [Domain.ShowingSlot] { state.value ?? [] }

    var today: [Domain.ShowingSlot] {
        slots.filter { $0.status == .open && $0.endsAt > .now && PropertyTime.calendar.isDateInToday($0.startsAt) }
    }

    var upcoming: [Domain.ShowingSlot] {
        slots.filter { $0.status == .open && $0.startsAt > .now && !PropertyTime.calendar.isDateInToday($0.startsAt) }
    }

    /// Ended or cancelled, newest first.
    var recent: [Domain.ShowingSlot] {
        slots.filter { $0.status != .open || $0.endsAt <= .now }.reversed()
    }

    /// Listings that can take new times.
    var openListings: [Domain.Listing] {
        listings.filter { $0.status.isOpen && (listingID == nil || $0.id.description == listingID) }
    }

    var listing: Domain.Listing? {
        listingID.flatMap { id in listings.first { $0.id.description == id } }
    }

    func listing(for slot: Domain.ShowingSlot) -> Domain.Listing? {
        listings.first { $0.id == slot.listingID }
    }

    func bookings(in slot: Domain.ShowingSlot) -> [Domain.ShowingBooking] {
        bookings.filter { $0.slotID == slot.id }
    }

    /// Seats in use: booked or already here.
    func taken(_ slot: Domain.ShowingSlot) -> Int {
        bookings.filter { $0.slotID == slot.id && ($0.status == .booked || $0.status == .attended) }.count
    }

    /// How a past time went.
    func outcome(_ slot: Domain.ShowingSlot) -> (came: Int, missed: Int) {
        let mine = bookings.filter { $0.slotID == slot.id }
        return (mine.filter { $0.status == .attended }.count, mine.filter { $0.status == .noShow }.count)
    }

    func hasRoom(_ slot: Domain.ShowingSlot) -> Bool {
        slot.status == .open && slot.startsAt > .now && taken(slot) < slot.capacity
    }

    /// Times in occupied homes whose tenant hasn't been told yet, by listing.
    var tenantsToTell: [(listing: Domain.Listing, occupancy: ShowingOccupancy, slots: [Domain.ShowingSlot])] {
        Dictionary(grouping: slots.filter(\.needsTenantInformed), by: \.listingID)
            .compactMap { listingID, slots in
                guard let listing = listings.first(where: { $0.id == listingID }),
                      let occupancy = occupancy[listingID.description] else { return nil }
                return (listing, occupancy, slots.sorted { $0.startsAt < $1.startsAt })
            }
            .sorted { $0.slots[0].startsAt < $1.slots[0].startsAt }
    }

    /// People who asked about this slot's listing and haven't got a
    /// viewing coming up.
    func leadsToBook(for slot: Domain.ShowingSlot) -> [Domain.Lead] {
        let coming = Set(bookings.filter { $0.status == .booked }.compactMap(\.leadID))
        return leads.filter {
            $0.listingID == slot.listingID && !coming.contains($0.id) && ![.notAFit, .closed].contains($0.status)
        }
    }

    // MARK: Loading

    func load() async {
        if state.value == nil { state = .loading }
        do {
            // Independent reads run together.
            async let listingsRead = listingRepository.listings()
            async let slotsRead = repository.slots(listingID: listingID)
            async let leadsRead = leadRepository.leads(listingID: listingID)
            let slots = try await slotsRead
            async let bookingsRead = repository.bookings(slotIDs: slots.map(\.id.description))
            listings = try await listingsRead
            leads = (try? await leadsRead) ?? []
            bookings = try await bookingsRead

            let ids = listingID.map { [$0] } ?? Array(Set(slots.map(\.listingID.description)))
            let repository = self.repository
            occupancy = await withTaskGroup(of: (String, ShowingOccupancy?).self) { group in
                for id in ids {
                    group.addTask { @MainActor in (id, try? await repository.occupancy(listingID: id)) }
                }
                var found: [String: ShowingOccupancy] = [:]
                for await (id, who) in group { found[id] = who }
                return found
            }
            state = .loaded(slots)
            await tracker.refresh()
        } catch is CancellationError {
        } catch {
            if state.value == nil { state = .failed(error as? AppError ?? .unknown) }
        }
    }

    /// Looks up who lives in a listing's unit, for the form's s.26(3)
    /// check, when it isn't known yet.
    func loadOccupancy(listingID: String) async {
        guard !listingID.isEmpty, occupancy.index(forKey: listingID) == nil else { return }
        if let who = try? await repository.occupancy(listingID: listingID) { occupancy[listingID] = who }
    }

    // MARK: Writing

    /// Opens the times the form describes. Returns false if any failed
    /// (the ones before it are kept, and shown).
    func add(_ form: NewShowingForm, listingID: String) async -> Bool {
        var added: [Domain.ShowingSlot] = []
        defer {
            if !added.isEmpty { state = .loaded((slots + added).sorted { $0.startsAt < $1.startsAt }) }
        }
        do {
            for new in form.slots(listingID: listingID) {
                added.append(try await repository.addSlot(new))
            }
            if occupancy[listingID] == nil, let who = try? await repository.occupancy(listingID: listingID) {
                occupancy[listingID] = who
            }
            return true
        } catch {
            errorMessage = message(error)
            return false
        }
    }

    func cancel(_ slot: Domain.ShowingSlot) async {
        do {
            let updated = try await repository.cancelSlot(id: slot.id.description)
            replace(updated)
            bookings = bookings.map { b in
                var b = b
                if b.slotID == slot.id && b.status == .booked { b.status = .cancelled }
                return b
            }
            await tracker.changed(updated, bookings: bookings)
        } catch {
            errorMessage = message(error)
        }
    }

    func setStatus(_ status: Domain.ShowingBooking.Status, for booking: Domain.ShowingBooking) async {
        do {
            let updated = try await repository.setBookingStatus(status, bookingID: booking.id.description)
            if let index = bookings.firstIndex(where: { $0.id == updated.id }) { bookings[index] = updated }
            if let slot = slots.first(where: { $0.id == updated.slotID }) {
                await tracker.changed(slot, bookings: bookings)
            }
        } catch {
            errorMessage = message(error)
        }
    }

    func book(_ lead: Domain.Lead, into slot: Domain.ShowingSlot) async -> Bool {
        await book(slot: slot, leadID: lead.id.description, name: lead.name, email: lead.email, phone: lead.phone)
    }

    /// Someone who called or walked in. `contact` is an email or a phone.
    func book(name: String, contact: String, into slot: Domain.ShowingSlot) async -> Bool {
        let contact = contact.trimmingCharacters(in: .whitespaces)
        let isEmail = contact.contains("@")
        return await book(slot: slot, leadID: nil, name: name,
                          email: isEmail ? contact : nil, phone: isEmail || contact.isEmpty ? nil : contact)
    }

    private func book(slot: Domain.ShowingSlot, leadID: String?, name: String, email: String?, phone: String?) async -> Bool {
        do {
            let booking = try await repository.book(slotID: slot.id.description, leadID: leadID, name: name, email: email, phone: phone)
            bookings.append(booking)
            if let leadID, let index = leads.firstIndex(where: { $0.id.description == leadID }),
               [.new, .contacted].contains(leads[index].status) {
                leads[index].status = .showing
            }
            await tracker.changed(slot, bookings: bookings)
            return true
        } catch {
            errorMessage = message(error)
            return false
        }
    }

    /// Sends the drafted message in the tenant's thread and records it.
    func tellTenant(_ text: String, occupancy: ShowingOccupancy, slots: [Domain.ShowingSlot]) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        do {
            let thread = try await messages.conversationID(forTenantID: occupancy.tenantID)
            try await messages.send(text, attachment: nil, in: thread)
            try await markTold(slots)
            return true
        } catch {
            errorMessage = message(error)
            return false
        }
    }

    /// When the landlord told them another way (in person, by phone).
    func markTold(_ slots: [Domain.ShowingSlot]) async throws {
        try await repository.markTenantInformed(slotIDs: slots.map(\.id.description))
        let ids = Set(slots.map(\.id))
        state = .loaded(self.slots.map { s in
            var s = s
            if ids.contains(s.id) { s.tenantInformedAt = .now }
            return s
        })
    }

    private func replace(_ slot: Domain.ShowingSlot) {
        var all = slots
        if let index = all.firstIndex(where: { $0.id == slot.id }) { all[index] = slot }
        state = .loaded(all)
    }

    private func message(_ error: Error) -> String {
        (error as? AppError)?.errorDescription ?? "That didn't save. Try again."
    }
}
