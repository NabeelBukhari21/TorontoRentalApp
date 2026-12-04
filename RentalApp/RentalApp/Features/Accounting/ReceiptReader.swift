//
//  ReceiptReader.swift
//  RentalApp (Purrperty)
//
//  Accounting — Reads a receipt on the phone (Vision text recognition;
//  nothing is sent anywhere) and fills the expense form: who it's from,
//  the date, the total, the GST/HST, and a best guess at the category.
//  Every field stays editable; the reading is a head start, not a record.
//

import Foundation
import UIKit
import Vision

struct ReceiptReading: Equatable, Sendable {
    var vendor: String?
    var date: Date?
    var total: Decimal?
    var salesTax: Decimal?
    var category: ExpenseCategory?
}

enum ReceiptReader {

    /// Recognizes the text on the image, then reads it.
    static func read(_ image: UIImage) async -> ReceiptReading {
        guard let cgImage = image.cgImage else { return ReceiptReading() }
        let lines: [String] = await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let pieces = (request.results as? [VNRecognizedTextObservation] ?? []).compactMap { observation in
                    observation.topCandidates(1).first.map { (text: $0.string, box: observation.boundingBox) }
                }
                continuation.resume(returning: rows(pieces))
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-CA", "fr-CA"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: image.cgOrientation)
            do { try handler.perform([request]) } catch { continuation.resume(returning: []) }
        }
        return parse(lines)
    }

    /// Puts pieces on the same printed line back together, left to right:
    /// receipts are columns ("HST 13%" … "7.60"), which recognition returns
    /// separately. Vision's boxes have y going up, so rows run top down.
    static func rows(_ pieces: [(text: String, box: CGRect)]) -> [String] {
        var rows: [[(text: String, box: CGRect)]] = []
        for piece in pieces.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let last = rows.last?.first, abs(last.box.midY - piece.box.midY) < max(last.box.height, piece.box.height) * 0.5 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "  ") }
    }

    /// Reads recognized lines, top to bottom.
    static func parse(_ lines: [String], now: Date = .now) -> ReceiptReading {
        var reading = ReceiptReading()
        let clean = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        // Who: the first line with real words that isn't a heading like "Receipt".
        let headings = ["receipt", "invoice", "welcome", "thank", "store #", "tel", "www", "http"]
        reading.vendor = clean.first { line in
            line.filter(\.isLetter).count >= 3 && !headings.contains { line.lowercased().hasPrefix($0) }
        }.map { String($0.prefix(120)) }

        // The total: on a "total" line that isn't the subtotal; else the largest amount.
        let totalLine = clean.last { line in
            let lower = line.lowercased()
            return lower.contains("total") && !lower.contains("sub") && !lower.contains("tax total")
        }
        reading.total = totalLine.flatMap { amounts(in: $0).last } ?? clean.flatMap(amounts).max()

        // GST/HST: on a tax line, never bigger than the total.
        if let taxLine = clean.first(where: { line in
            let lower = line.lowercased()
            return (lower.contains("hst") || lower.contains("gst") || lower.hasPrefix("tax")) && !lower.contains("total")
        }), let tax = amounts(in: taxLine).last, tax < (reading.total ?? .greatestFiniteMagnitude) {
            reading.salesTax = tax
        }

        // When: the first date that isn't in the future.
        let text = clean.joined(separator: "\n")
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
            // Only matches with a real date in them: a time alone ("14:32")
            // reads as today.
            reading.date = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
                .filter { match in
                    guard let range = Range(match.range, in: text) else { return false }
                    let found = text[range]
                    return found.contains(where: \.isLetter) || found.contains("/") || found.contains("-")
                }
                .compactMap(\.date)
                .first { $0 <= now.addingTimeInterval(86_400) && $0 > now.addingTimeInterval(-3 * 365 * 86_400) }
        }
        reading.category = ExpenseCategory.guess(from: text)
        return reading
    }

    /// "$1,234.56", "1 234,56"-free amounts with cents, as written on receipts.
    static func amounts(in line: String) -> [Decimal] {
        let pattern = #"(?<![\d.])\$?\s?(\d{1,3}(?:,\d{3})*|\d+)\.(\d{2})(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match in
            guard let whole = Range(match.range(at: 1), in: line), let cents = Range(match.range(at: 2), in: line) else { return nil }
            return Decimal(string: line[whole].replacingOccurrences(of: ",", with: "") + "." + line[cents],
                           locale: Locale(identifier: "en_US_POSIX"))
        }
    }
}

private extension UIImage {
    var cgOrientation: CGImagePropertyOrientation {
        switch imageOrientation {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}
