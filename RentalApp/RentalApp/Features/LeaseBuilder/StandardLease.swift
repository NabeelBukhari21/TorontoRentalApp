//
//  StandardLease.swift
//  RentalApp (Purrperty)
//
//  Lease Builder — Everything Ontario's Standard Form of Lease asks for
//  (Form 2229E, 2020/12), and the code that fills the official PDF.
//
//  The form is the government's own, bundled unchanged in
//  Resources/Forms. It's an Acrobat form with an XFA layer iOS can't run,
//  so the filler writes the ordinary form fields, removes the on-screen
//  "Add (+)"/"Print" buttons, and redraws the pages into a new PDF. That
//  copy has the values printed into it (nobody can edit them before
//  signing), isn't encrypted (the server's sealer can append signature
//  pages), and is about a quarter of the size.
//

import Foundation
import PDFKit
import UIKit
import CoreText

// MARK: - What the form asks

struct StandardLease: Sendable, Equatable {

    struct Person: Sendable, Equatable, Identifiable {
        var id = UUID()
        var firstName: String
        var lastName: String
        var fullName: String { [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ") }
    }

    struct Address: Sendable, Equatable {
        var unit = ""
        var streetNumber = ""
        var streetName = ""
        var city = "Toronto"
        var province = "ON"
        var postalCode = ""
    }

    enum Term: Sendable, Equatable {
        case fixed(ends: Date)
        case monthly
    }

    enum Payer: String, Sendable, CaseIterable, Identifiable {
        case landlord, tenant
        var id: String { rawValue }
        var title: String { self == .landlord ? "Landlord" : "Tenant" }
    }

    enum UsageCharge: String, Sendable, CaseIterable, Identifiable {
        case notIncluded, included, payPerUse
        var id: String { rawValue }
        var title: String {
            switch self {
            case .notIncluded: "Not provided"
            case .included: "Included"
            case .payPerUse: "Pay per use"
            }
        }
    }

    struct Charge: Sendable, Equatable, Identifiable {
        var id = UUID()
        var name: String
        var amount: Decimal
    }

    // 1. Parties
    var landlordName: String
    var tenants: [Person]

    // 2. Rental unit
    var unitAddress: Address
    var parking = ""
    var isCondo = false

    // 3. Contact
    var noticeAddress: Address
    var emailNotices = true
    var noticeEmails = ""
    var emergencyContact = ""

    // 4. Term
    var start: Date
    var term: Term

    // 5. Rent
    var rentDay = "first"
    var baseRent: Decimal
    var parkingCharge: Decimal = 0
    var otherCharges: [Charge] = []
    var payableTo: String
    var paymentMethods = "Interac e-Transfer, cheque or pre-authorized debit, as the tenant chooses"
    var nsfCharge: Decimal = 20

    // 6. Services and utilities
    var gas = false
    var airConditioning = false
    var storage = false
    var laundry: UsageCharge = .notIncluded
    var guestParking: UsageCharge = .notIncluded
    var serviceNotes = ""
    var electricity: Payer = .tenant
    var heat: Payer = .landlord
    var water: Payer = .landlord
    var utilityDetails = ""

    // 7–11
    var discount = ""
    var rentDeposit: Decimal?
    var keyDeposit: Decimal?
    var keyDepositDescription = ""
    var smokingRules = ""
    var insuranceRequired = true

    // 15. Additional terms
    var additionalTerms = ""

    var totalRent: Decimal { baseRent + parkingCharge + otherCharges.reduce(0) { $0 + $1.amount } }

    /// Problems that stop the form being filled, in plain words.
    var problems: [String] {
        var out: [String] = []
        if landlordName.trimmingCharacters(in: .whitespaces).isEmpty { out.append("Add the landlord's legal name.") }
        if tenants.isEmpty || tenants.contains(where: { $0.lastName.trimmingCharacters(in: .whitespaces).isEmpty }) {
            out.append("Every tenant needs a last name.")
        }
        if unitAddress.streetName.isEmpty || unitAddress.streetNumber.isEmpty { out.append("Add the unit's street address.") }
        if noticeAddress.streetName.trimmingCharacters(in: .whitespaces).isEmpty {
            out.append("Add the landlord's address for notices (section 3). The tenant has to be able to serve notices somewhere.")
        }
        if baseRent <= 0 { out.append("Add the rent.") }
        if case .fixed(let end) = term, end <= start { out.append("The term has to end after it starts.") }
        if let deposit = rentDeposit, deposit > baseRent {
            out.append("A rent deposit can't be more than one month's rent (RTA s. 106).")
        }
        if nsfCharge > 20 { out.append("The NSF administration charge can't be more than $20.") }
        return out
    }
}

// MARK: - Filling the official PDF

enum StandardLeaseForm {

    static let resourceName = "Ontario-Standard-Lease-2229E-2020-12"

    /// The blank form, from the app bundle.
    static func blank() -> PDFDocument? {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "pdf") else { return nil }
        return PDFDocument(url: url)
    }

    /// The filled, flattened lease, with additional terms attached when
    /// there are any (section 15 says so on the form).
    static func render(_ lease: StandardLease) -> Data? {
        guard let document = blank() else { return nil }
        let values = fieldValues(for: lease)
        let checked = checkedBoxes(for: lease)
        /// Text printed over a field instead of in it (boxes too short for
        /// the form's own rendering), by page.
        var overlays: [Int: [(rect: CGRect, text: String)]] = [:]

        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            for widget in page.annotations where widget.type == "Widget" {
                let name = shortName(widget.fieldName)
                let isScreenOnly = name.contains("navigationBtns") || name.contains("navigBtns")
                switch widget.widgetFieldType {
                case .button where isScreenOnly || widget.widgetControlType == .pushButtonControl:
                    // "Add (+)", "Print", "Save", "Reset": screen-only.
                    page.removeAnnotation(widget)
                case .button:
                    widget.buttonWidgetState = checked.contains(name) ? .onState : .offState
                case .text:
                    if let value = values[name] {
                        // The tenant-name boxes are only a few points tall:
                        // print the names over them at a readable size.
                        if name.contains("tenantsnames") {
                            overlays[index, default: []].append((widget.bounds, value))
                            page.removeAnnotation(widget)
                            continue
                        }
                        widget.widgetStringValue = value
                        widget.fontColor = .black
                        if let font = widget.font {
                            widget.font = font.withSize(min(font.pointSize == 0 ? 10 : font.pointSize, 10))
                        }
                    }
                default:
                    break
                }
            }
        }
        return flatten(document, overlays: overlays,
                       appendix: lease.additionalTerms.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Field name without the XFA wrapper: "page1.body.section2.busCity".
    static func shortName(_ full: String?) -> String {
        (full ?? "")
            .replacingOccurrences(of: "form1[0].", with: "")
            .replacingOccurrences(of: "[0]", with: "")
    }

    private static func money(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(2)).grouping(.automatic))
    }

    private static func date(_ value: Date) -> String {
        value.formatted(.iso8601.year().month().day().dateSeparator(.dash)).replacingOccurrences(of: "-", with: "/")
    }

    static func fieldValues(for lease: StandardLease) -> [String: String] {
        let b = "page1.body."
        var v: [String: String] = [:]
        v[b + "section1.landlord.instructorInfo.instructorName.instrName"] = lease.landlordName
        let tenantKeys = ["tenant", "tenant[1]", "tenant[2]", "tenant[3]"]
        for (person, key) in zip(lease.tenants, tenantKeys) {
            v[b + "section1.tenantsnames.\(key).instructorInfo.instructorName.instrName"] = person.lastName
            v[b + "section1.tenantsnames.\(key).instructorInfo.instructorName.evalName"] = person.firstName
        }

        let unit = lease.unitAddress
        v[b + "section2.busUnitNo"] = unit.unit
        v[b + "section2.busStreetNo"] = unit.streetNumber
        v[b + "section2.busStreetName"] = unit.streetName
        v[b + "section2.busCity"] = unit.city
        v[b + "section2.province"] = unit.province
        v[b + "section2.busPostalCode"] = unit.postalCode
        v[b + "section2.vehicle"] = lease.parking.isEmpty ? "None" : lease.parking

        let notice = lease.noticeAddress
        v[b + "section3.unitNo"] = notice.unit
        v[b + "section3.streetNo"] = notice.streetNumber
        v[b + "section3.streetName"] = notice.streetName
        v[b + "section3.city"] = notice.city
        v[b + "section3.province"] = notice.province
        v[b + "section3.postalCode"] = notice.postalCode
        if lease.emailNotices { v[b + "section3.question1.email"] = lease.noticeEmails }
        if !lease.emergencyContact.isEmpty { v[b + "section3.question2.comment"] = lease.emergencyContact }

        v[b + "section4.question1.date"] = date(lease.start)
        if case .fixed(let end) = lease.term { v[b + "section4.question2.date"] = date(end) }

        v[b + "section5.text"] = lease.rentDay
        v[b + "section5.Table1.Row1.cost"] = money(lease.baseRent)
        if lease.parkingCharge > 0 { v[b + "section5.Table1.Row2.cost"] = money(lease.parkingCharge) }
        let otherKeys = ["Row4", "Row4[1]", "Row4[2]"]
        for (charge, key) in zip(lease.otherCharges, otherKeys) {
            v[b + "section5.Table1.\(key).specify"] = charge.name
            v[b + "section5.Table1.\(key).cost"] = money(charge.amount)
        }
        v[b + "section5.Table1.Row6.totalcost"] = money(lease.totalRent)
        v[b + "section5.#subform[2].questionc"] = lease.payableTo
        v[b + "section5.#subform[3].questiond"] = lease.paymentMethods
        v[b + "section5.questionf.day"] = money(lease.nsfCharge)

        if !lease.serviceNotes.isEmpty { v[b + "section6.comment"] = lease.serviceNotes }
        if !lease.utilityDetails.isEmpty { v[b + "section6.comment2"] = lease.utilityDetails }
        if !lease.discount.isEmpty { v[b + "section7.comment"] = lease.discount }
        if let deposit = lease.rentDeposit { v[b + "section8.question2.deposit"] = money(deposit) }
        if let deposit = lease.keyDeposit {
            v[b + "section9.question2.deposit"] = money(deposit)
            v[b + "section9.comment"] = lease.keyDepositDescription
        }
        if !lease.smokingRules.isEmpty { v[b + "section10.comment"] = lease.smokingRules }

        // Section 17: names printed; signatures come from e-signing.
        v[b + "section17.landlords.signature1.name"] = lease.landlordName
        for (index, person) in lease.tenants.prefix(8).enumerated() {
            v[b + "section17.tenants.signature\(index + 1).name"] = person.fullName
        }
        return v.filter { !$0.value.isEmpty }
    }

    static func checkedBoxes(for lease: StandardLease) -> Set<String> {
        let b = "page1.body."
        var on: Set<String> = []
        on.insert(b + (lease.isCondo ? "section2.#subform.yes" : "section2.#subform.no"))
        on.insert(b + (lease.emailNotices ? "section3.question1.yes" : "section3.question1.no"))
        on.insert(b + (lease.emergencyContact.isEmpty ? "section3.question2.no" : "section3.question2.yes"))
        switch lease.term {
        case .fixed: on.insert(b + "section4.question2.choice1")
        case .monthly: on.insert(b + "section4.question2.choice2")
        }
        on.insert(b + "section5.month")

        let services: [(Bool, String)] = [
            (lease.gas, ""), (lease.airConditioning, "[1]"), (lease.storage, "[2]"),
            (lease.laundry != .notIncluded, "[3]"), (lease.guestParking != .notIncluded, "[4]"),
        ]
        for (included, suffix) in services {
            on.insert(b + "section6.suggestions.service.\(included ? "yes" : "no")\(suffix)")
        }
        switch lease.laundry {
        case .included: on.insert(b + "section6.suggestions.service.charge1")
        case .payPerUse: on.insert(b + "section6.suggestions.service.payperuse1")
        case .notIncluded: break
        }
        switch lease.guestParking {
        case .included: on.insert(b + "section6.suggestions.service.charge2")
        case .payPerUse: on.insert(b + "section6.suggestions.service.payperuse2")
        case .notIncluded: break
        }
        for (payer, suffix) in [(lease.electricity, ""), (lease.heat, "[1]"), (lease.water, "[2]")] {
            on.insert(b + "section6.utilities.\(payer == .landlord ? "Landlord" : "tenant")\(suffix)")
        }

        on.insert(b + (lease.discount.isEmpty ? "section7.question2.yes" : "section7.question2.c"))
        on.insert(b + (lease.rentDeposit == nil ? "section8.question2.yes" : "section8.question2.c"))
        on.insert(b + (lease.keyDeposit == nil ? "section9.question2.yes" : "section9.question2.c"))
        on.insert(b + (lease.smokingRules.isEmpty ? "section10.question2.None" : "section10.question2.Smokingrules"))
        on.insert(b + (lease.insuranceRequired ? "section11.question2.choice1" : "section11.question2.choice2"))
        on.insert(b + (lease.additionalTerms.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                       ? "section15.choice1" : "section15.choice1[1]"))
        return on
    }

    // MARK: Flatten

    private static func flatten(_ document: PDFDocument, overlays: [Int: [(rect: CGRect, text: String)]],
                                appendix: String) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              var box = document.page(at: 0)?.bounds(for: .mediaBox),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { return nil }

        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            var bounds = page.bounds(for: .mediaBox)
            context.beginPage(mediaBox: &bounds)
            // page.draw leaves its own transform and text matrix behind.
            context.saveGState()
            page.draw(with: .mediaBox, to: context)
            context.restoreGState()
            context.textMatrix = .identity
            for overlay in overlays[index] ?? [] {
                // PDF space: origin bottom-left, so the text sits just above
                // the box's lower edge, where the form's own text would.
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: overlay.text, attributes: [
                    .font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.black]))
                context.textPosition = CGPoint(x: overlay.rect.minX + 2, y: overlay.rect.minY + 1.5)
                CTLineDraw(line, context)
            }
            context.endPage()
        }
        if !appendix.isEmpty { drawAppendix(appendix, in: context, box: box) }
        context.closePDF()
        return data as Data
    }

    /// The "attachment with additional terms" section 15 refers to.
    private static func drawAppendix(_ text: String, in context: CGContext, box: CGRect) {
        let margin: CGFloat = 56
        let title = NSAttributedString(string: "Appendix: Additional Terms\n", attributes: [
            .font: UIFont.systemFont(ofSize: 16, weight: .bold)])
        let note = NSAttributedString(string: "Attached to the Residential Tenancy Agreement (Standard Form of Lease), section 15. Any term that conflicts with the Residential Tenancies Act, 2006 or the Human Rights Code is void.\n\n", attributes: [
            .font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.darkGray])
        let body = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 11)])
        let whole = NSMutableAttributedString()
        [title, note, body].forEach(whole.append)

        let framesetter = CTFramesetterCreateWithAttributedString(whole)
        var start = 0
        while start < whole.length {
            var page = box
            context.beginPage(mediaBox: &page)
            let path = CGPath(rect: box.insetBy(dx: margin, dy: margin), transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: start, length: 0), path, nil)
            CTFrameDraw(frame, context)
            context.endPage()
            let visible = CTFrameGetVisibleStringRange(frame)
            guard visible.length > 0 else { break }
            start += visible.length
        }
    }
}
