//
//  AccountDeletion.swift
//  RentalApp (Purrperty)
//
//  Domain — What deleting your account removes (App Store Guideline
//  5.1.1(v)). The server decides: the last owner of a workspace takes the
//  workspace with them; a tenant's or vendor's records belong to their
//  landlord and stay, unlinked.
//

import Foundation

struct AccountDeletionPreview: Sendable, Equatable, Decodable {
    let isStaff: Bool
    let organizationName: String?
    /// True for the last owner or admin of a workspace.
    let deletesOrganization: Bool
    /// Other people in the workspace, who lose access when it goes.
    let teammates: Int

    enum CodingKeys: String, CodingKey {
        case isStaff = "is_staff"
        case organizationName = "organization_name"
        case deletesOrganization = "deletes_organization"
        case teammates
    }

    /// The word typed to confirm, so a stray tap can't delete anything.
    static let confirmationWord = "DELETE"

    /// Plain lines for the confirmation screen, most serious first.
    var consequences: [String] {
        var lines = ["Your sign-in, profile and settings are deleted. This can't be undone."]
        if deletesOrganization {
            let name = organizationName ?? "your workspace"
            lines.append("You're the last owner, so \(name) is deleted too: properties, tenants, leases, payments, repairs, documents and files.")
            if teammates > 0 {
                lines.append(teammates == 1
                    ? "1 teammate loses access to it."
                    : "\(teammates) teammates lose access to it.")
            }
        } else if isStaff {
            lines.append("\(organizationName ?? "Your workspace") and its records stay with the other owners.")
        } else {
            lines.append("Your landlord keeps their own records (your lease and payment history), as the law requires. Your portal sign-in is removed.")
        }
        return lines
    }
}
