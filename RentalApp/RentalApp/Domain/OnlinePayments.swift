//
//  OnlinePayments.swift
//  RentalApp (Purrperty)
//
//  Domain — Rent paid online through Stripe: card or Canadian pre-authorized
//  debit (PAD), once or with AutoPay, straight to the landlord's own Stripe
//  account. Tenants never pay a fee and never have to pay online.
//  Tables: supabase/migrations/20261212000100_online_payments.sql.
//

import Foundation

extension Domain {

    struct OnlinePayment: Codable, Identifiable, Hashable, Sendable {
        static let tableName = "online_payments"
        let id: Identifier<OnlinePayment>
        let leaseID: String
        let tenantID: String
        let propertyID: String
        var rentMonth: Date
        var amount: Decimal
        var platformFee: Decimal
        var method: Method?
        var status: Status
        var autopay: Bool
        var failureReason: String?
        let createdAt: Date
        var updatedAt: Date

        enum Method: String, FallbackDecodable {
            case card
            case acssDebit = "acss_debit"
            case unknown
            var title: String { self == .card ? "Card" : self == .acssDebit ? "Bank debit (PAD)" : "Online" }
        }

        enum Status: String, FallbackDecodable {
            case pending, processing, succeeded, failed, cancelled, unknown
            var title: String {
                switch self {
                case .pending: "Started"
                case .processing: "On its way"
                case .succeeded: "Paid"
                case .failed: "Didn't go through"
                case .cancelled: "Cancelled"
                case .unknown: "Unknown"
                }
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, amount, method, status, autopay
            case leaseID = "lease_id"
            case tenantID = "tenant_id"
            case propertyID = "property_id"
            case rentMonth = "rent_month"
            case platformFee = "platform_fee"
            case failureReason = "failure_reason"
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }

    struct RentPaymentSettings: Codable, Hashable, Sendable {
        static let tableName = "rent_payment_settings"
        var acceptsOnline = false
        var allowCard = true
        var allowPAD = true
        var allowAutopay = true
        var remindDaysBefore: [Int] = [3]
        var remindOnDue = true
        var remindDaysAfter: [Int] = [2]
        var remindChannels: [Channel] = [.push, .email]

        static let beforeChoices = [1, 2, 3, 5, 7]
        static let afterChoices = [1, 2, 3, 5, 7, 10]

        enum Channel: String, Codable, CaseIterable, Identifiable, Sendable {
            case push, email, sms
            var id: String { rawValue }
            var title: String { self == .push ? "In the app" : self == .email ? "Email" : "Text message" }
        }

        enum CodingKeys: String, CodingKey {
            case acceptsOnline = "accepts_online"
            case allowCard = "allow_card"
            case allowPAD = "allow_pad"
            case allowAutopay = "allow_autopay"
            case remindDaysBefore = "remind_days_before"
            case remindOnDue = "remind_on_due"
            case remindDaysAfter = "remind_days_after"
            case remindChannels = "remind_channels"
        }
    }

    struct PayoutAccount: Codable, Identifiable, Hashable, Sendable {
        static let tableName = "payout_accounts"
        let id: Identifier<PayoutAccount>
        var propertyID: String?
        var label: String?
        var detailsSubmitted: Bool
        var chargesEnabled: Bool
        var payoutsEnabled: Bool

        var isReady: Bool { chargesEnabled && payoutsEnabled }

        enum CodingKeys: String, CodingKey {
            case id, label
            case propertyID = "property_id"
            case detailsSubmitted = "details_submitted"
            case chargesEnabled = "charges_enabled"
            case payoutsEnabled = "payouts_enabled"
        }
    }
}

/// What a tenant can do about this month's rent (tenant_rent_options()).
struct TenantRentOptions: Codable, Hashable, Sendable {
    var leaseID: String
    var rent: Decimal
    var dueOn: Date
    var owing: Decimal
    var acceptsOnline: Bool
    var allowCard: Bool
    var allowPAD: Bool
    var allowAutopay: Bool
    var autopay: Autopay?

    struct Autopay: Codable, Hashable, Sendable {
        var id: String
        var method: Domain.OnlinePayment.Method
        var description: String?
    }

    enum CodingKeys: String, CodingKey {
        case rent, owing, autopay
        case leaseID = "lease_id"
        case dueOn = "due_on"
        case acceptsOnline = "accepts_online"
        case allowCard = "allow_card"
        case allowPAD = "allow_pad"
        case allowAutopay = "allow_autopay"
    }
}
