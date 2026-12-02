//
//  SignerIdentity.swift
//  RentalApp (Purrperty)
//
//  Signatures — Who "me" is, as a signer. Live sessions carry real UUIDs;
//  the demo's mock sessions use ids like "usr_owner_0001", which the
//  lenient Identifier would turn into a random UUID. This maps any id to
//  the same UUID every time, so "is this signer me?" works on both.
//

import Foundation
import CryptoKit

enum SignerIdentity {
    static func uuid(for id: String) -> UUID {
        if let uuid = UUID(uuidString: id) { return uuid }
        let b = Array(SHA256.hash(data: Data("signer|\(id)".utf8)).prefix(16))
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    static func isMe(_ signer: Domain.SignatureSigner, session: AuthSession?) -> Bool {
        guard let session, let userID = signer.userID else { return false }
        return userID.rawValue == uuid(for: session.userID)
    }
}
