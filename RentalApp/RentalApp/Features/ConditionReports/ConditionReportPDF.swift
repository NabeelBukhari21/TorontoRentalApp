//
//  ConditionReportPDF.swift
//  RentalApp (Purrperty)
//
//  Condition Reports — The report as a PDF, for Documents and for sharing.
//  Plain and printable: who, where, when; each room's items with their
//  condition, notes and (for move-out) the move-in condition; comments;
//  both signatures; and the fingerprint of what the tenant signed.
//

import UIKit

enum ConditionReportPDF {

    struct Context {
        let report: Domain.Inspection
        let baseline: Domain.Inspection?
        let placeName: String
        let staffSignature: UIImage?
        let tenantSignature: UIImage?
    }

    private static let page = CGRect(x: 0, y: 0, width: 612, height: 792)  // US Letter, as Ontario forms print
    private static let margin: CGFloat = 48
    private static let ink = UIColor(red: 0.17, green: 0.09, blue: 0.07, alpha: 1)
    private static let muted = UIColor(red: 0.46, green: 0.35, blue: 0.32, alpha: 1)

    static func render(_ context: Context) -> Data {
        UIGraphicsPDFRenderer(bounds: page).pdfData { pdf in
            var y = margin
            pdf.beginPage()

            func ensure(_ height: CGFloat) {
                if y + height > page.height - margin {
                    pdf.beginPage()
                    y = margin
                }
            }

            func text(_ string: String, font: UIFont, color: UIColor = ink, indent: CGFloat = 0, width: CGFloat? = nil) {
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let box = CGSize(width: width ?? (page.width - margin * 2 - indent), height: .greatestFiniteMagnitude)
                let height = ceil((string as NSString).boundingRect(with: box, options: [.usesLineFragmentOrigin], attributes: attributes, context: nil).height)
                ensure(height)
                (string as NSString).draw(in: CGRect(x: margin + indent, y: y, width: box.width, height: height), withAttributes: attributes)
                y += height
            }

            let report = context.report
            let title = report.kind == .moveOut ? "Move-out condition report" : "Move-in condition report"
            text(title, font: .systemFont(ofSize: 22, weight: .bold))
            y += 4
            text(context.placeName, font: .systemFont(ofSize: 13, weight: .medium), color: muted)
            text("Started \(report.createdAt.formatted(date: .long, time: .omitted))"
                 + (report.completedAt.map { " · completed \($0.formatted(date: .long, time: .omitted))" } ?? ""),
                 font: .systemFont(ofSize: 11), color: muted)
            y += 14

            let baseline = Dictionary(
                (context.baseline?.findings ?? []).map { ($0.matchKey, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            var rooms: [String] = []
            for finding in report.findings where !rooms.contains(finding.room ?? finding.area) {
                rooms.append(finding.room ?? finding.area)
            }

            for room in rooms {
                ensure(40)
                y += 6
                text(room, font: .systemFont(ofSize: 14, weight: .bold))
                y += 4
                for finding in report.findings where (finding.room ?? finding.area) == room {
                    var line = "\(finding.item ?? finding.area): \(ConditionReportTemplate.label(for: finding.severity))"
                    if let before = baseline[finding.matchKey], report.kind == .moveOut {
                        line += "   (at move-in: \(ConditionReportTemplate.label(for: before.severity)))"
                    }
                    if !finding.photos.isEmpty {
                        line += "   · \(finding.photos.count) photo\(finding.photos.count == 1 ? "" : "s")"
                    }
                    let concern = finding.severity == .major || finding.severity == .hazard
                    text(line, font: .systemFont(ofSize: 11, weight: concern ? .semibold : .regular),
                         color: concern ? UIColor(red: 0.66, green: 0.13, blue: 0.12, alpha: 1) : ink, indent: 12)
                    if let notes = finding.notes, !notes.isEmpty {
                        text(notes, font: .italicSystemFont(ofSize: 10), color: muted, indent: 24)
                    }
                    y += 2
                }
            }

            if let summary = report.summary, !summary.isEmpty {
                y += 10
                text("Summary", font: .systemFont(ofSize: 13, weight: .bold))
                text(summary, font: .systemFont(ofSize: 11))
            }
            if let comments = report.tenantComments, !comments.isEmpty {
                y += 10
                text("Tenant's comments", font: .systemFont(ofSize: 13, weight: .bold))
                text(comments, font: .systemFont(ofSize: 11))
            }

            // Signatures, side by side.
            ensure(150)
            y += 18
            let column = (page.width - margin * 2 - 24) / 2
            for (index, signer) in [
                ("Landlord", report.staffSignerName, report.staffSignedAt, context.staffSignature),
                ("Tenant", report.tenantSignerName, report.tenantSignedAt, context.tenantSignature),
            ].enumerated() {
                let x = margin + CGFloat(index) * (column + 24)
                if let image = signer.3, image.size.width > 0, image.size.height > 0 {
                    // Fit inside the box above the line, keeping its shape.
                    let box = CGRect(x: x, y: y, width: column, height: 64)
                    let scale = min(box.width / image.size.width, box.height / image.size.height)
                    let fitted = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                    image.draw(in: CGRect(x: box.minX, y: box.maxY - fitted.height, width: fitted.width, height: fitted.height))
                }
                let lineY = y + 70
                UIColor.black.setStroke()
                let path = UIBezierPath()
                path.move(to: CGPoint(x: x, y: lineY))
                path.addLine(to: CGPoint(x: x + column, y: lineY))
                path.lineWidth = 0.8
                path.stroke()
                let caption = "\(signer.0): \(signer.1 ?? "not signed")" + (signer.2.map { "\n\($0.formatted(date: .abbreviated, time: .shortened))" } ?? "")
                (caption as NSString).draw(in: CGRect(x: x, y: lineY + 4, width: column, height: 40),
                                           withAttributes: [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: muted])
            }
            y += 120

            if let hash = report.signedFindingsHash {
                text("Fingerprint of the findings the tenant signed (SHA-256): \(hash)", font: .monospacedSystemFont(ofSize: 7, weight: .regular), color: muted)
            }
            text("Made with Purrperty.", font: .systemFont(ofSize: 8), color: muted)
        }
    }
}
