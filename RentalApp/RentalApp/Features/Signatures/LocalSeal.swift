//
//  LocalSeal.swift
//  RentalApp (Purrperty)
//
//  Signatures — Sealing on the phone, for the demo backend. The live
//  backend seals on the server (supabase/functions/_shared/seal.ts); this
//  draws the same two pages so the demo shows what a sealed copy is:
//  the original, then signatures, then the certificate of completion.
//

import PDFKit
import UIKit
import CryptoKit

enum LocalSeal {

    struct Signature {
        let signer: Domain.SignatureSigner
        let image: UIImage?
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The sealed PDF, or nil if the original can't be read.
    static func seal(original: Data, envelope: Domain.SignatureEnvelope, organization: String,
                     signatures: [Signature], events: [Domain.SignatureEvent]) -> Data? {
        guard let document = PDFDocument(data: original),
              let extra = PDFDocument(data: appendix(envelope: envelope, organization: organization,
                                                     signatures: signatures, events: events))
        else { return nil }
        for index in 0..<extra.pageCount {
            if let page = extra.page(at: index) { document.insert(page, at: document.pageCount) }
        }
        return document.dataRepresentation()
    }

    private static let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private static let ink = UIColor(red: 0.17, green: 0.09, blue: 0.07, alpha: 1)
    private static let muted = UIColor(red: 0.46, green: 0.35, blue: 0.32, alpha: 1)

    private static func appendix(envelope: Domain.SignatureEnvelope, organization: String,
                                 signatures: [Signature], events: [Domain.SignatureEvent]) -> Data {
        let toronto = Date.FormatStyle(date: .abbreviated, time: .standard, timeZone: TimeZone(identifier: "America/Toronto") ?? .current)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { pdf in
            var y: CGFloat = 56
            func text(_ string: String, size: CGFloat, weight: UIFont.Weight = .regular, color: UIColor = ink) {
                let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color]
                let box = CGSize(width: page.width - 112, height: .greatestFiniteMagnitude)
                let height = ceil((string as NSString).boundingRect(with: box, options: .usesLineFragmentOrigin, attributes: attributes, context: nil).height)
                if y + height > page.height - 56 { pdf.beginPage(); y = 56 }
                (string as NSString).draw(in: CGRect(x: 56, y: y, width: box.width, height: height), withAttributes: attributes)
                y += height + 4
            }

            pdf.beginPage()
            text("Signatures", size: 20, weight: .bold)
            text(envelope.title, size: 11, color: muted)
            y += 16
            for signature in signatures.sorted(by: { $0.signer.position < $1.signer.position }) {
                if y + 130 > page.height - 56 { pdf.beginPage(); y = 56 }
                if let image = signature.image, image.size.width > 0 {
                    let scale = min(220 / image.size.width, 60 / image.size.height, 1)
                    image.draw(in: CGRect(x: 56, y: y + 60 - image.size.height * scale,
                                          width: image.size.width * scale, height: image.size.height * scale))
                }
                y += 66
                let line = UIBezierPath()
                line.move(to: CGPoint(x: 56, y: y)); line.addLine(to: CGPoint(x: 330, y: y))
                ink.setStroke(); line.lineWidth = 0.8; line.stroke()
                y += 6
                let signer = signature.signer
                text("\(signer.typedName ?? signer.name) (\(signer.role.title.lowercased()))", size: 11, weight: .bold)
                text("Signed \(signer.signedAt?.formatted(toronto) ?? "-") Toronto time, on this phone (demo)", size: 9, color: muted)
                y += 18
            }

            pdf.beginPage()
            y = 56
            text("Certificate of completion", size: 20, weight: .bold)
            text("Document: \(envelope.title)", size: 11)
            text("From: \(organization)", size: 11)
            text("Envelope: \(envelope.id.description)", size: 9, color: muted)
            text("SHA-256 of the document as sent: \(envelope.documentSHA256 ?? "-")", size: 9, color: muted)
            y += 8
            text("Each signer agreed to sign electronically, typed their name and drew their signature. The document was fingerprinted when it was sent and checked before this seal was added. Electronic signatures are recognised under Ontario's Electronic Commerce Act, 2000.", size: 10)
            y += 10
            text("History (Toronto time)", size: 13, weight: .bold)
            for event in events.sorted(by: { $0.at < $1.at }) {
                text("\(event.at.formatted(toronto))  \(event.kind.title)\(event.actorName.map { " - \($0)" } ?? "")", size: 9)
            }
            y += 10
            text("Sealed \(Date.now.formatted(toronto)) by Purrperty (demo: on this phone).", size: 9, color: muted)
        }
    }
}
