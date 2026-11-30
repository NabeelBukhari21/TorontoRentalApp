//
//  DocumentFiles.swift
//  RentalApp (Purrperty)
//
//  Documents — The files behind the list. An imported file is copied into
//  the app (its picker URL is only good while access lasts); a sample file
//  from the demo data gets a one-page PDF drawn on demand, so every file
//  opens, shares and saves like a real one.
//

import Foundation
import UIKit
import UniformTypeIdentifiers

enum DocumentFiles {

    /// Where imported files live: Application Support/Documents.
    private static var importsFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Documents", isDirectory: true)
    }

    /// A copy of a file the user picked, with its type and size.
    struct Imported {
        let url: URL
        let name: String
        let type: DocFileType
        let size: String
    }

    /// Copies a picked file into the app. Reads it under security-scoped
    /// access, as the system picker requires.
    static func importCopy(of source: URL) throws -> Imported {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        try FileManager.default.createDirectory(at: importsFolder, withIntermediateDirectories: true)
        let name = source.lastPathComponent
        let destination = importsFolder.appendingPathComponent("\(UUID().uuidString)-\(name)")
        try FileManager.default.copyItem(at: source, to: destination)

        let bytes = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return Imported(
            url: destination,
            name: name,
            type: type(of: destination),
            size: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        )
    }

    /// The file's type, from what the system knows of its extension.
    static func type(of url: URL) -> DocFileType {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return .pdf }
        if type.conforms(to: .image) || type.conforms(to: .movie) { return .image }
        if type.conforms(to: .spreadsheet) || type.conforms(to: .commaSeparatedText) { return .spreadsheet }
        if type.conforms(to: .pdf) { return .pdf }
        return .contract
    }

    /// The folder a new file goes in: the one open, else one that fits.
    static func folder(for type: DocFileType, selected: String?) -> String {
        if let selected { return selected }
        switch type {
        case .image: return "photos"
        case .spreadsheet: return "financials"
        case .pdf, .contract: return "leases"
        }
    }

    /// A readable file for any document: the imported copy, or a sample
    /// page drawn once and kept in Caches.
    static func url(for file: DocFile) -> URL? {
        if let local = file.localURL, FileManager.default.fileExists(atPath: local.path) { return local }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let safeName = file.name.replacingOccurrences(of: "/", with: "-")
        let base = (safeName as NSString).deletingPathExtension
        let url = caches.appendingPathComponent("\(base)-sample.pdf")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        do {
            try samplePage(for: file).write(to: url)
            return url
        } catch {
            return nil
        }
    }

    /// One US-letter page that says what the sample stands for.
    private static func samplePage(for file: DocFile) -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            let ink = UIColor(red: 0.17, green: 0.09, blue: 0.07, alpha: 1)
            let cherry = UIColor(red: 0.80, green: 0.18, blue: 0.18, alpha: 1)
            let title = UIFont(name: "Fredoka-Bold", size: 28) ?? .boldSystemFont(ofSize: 28)
            let body = UIFont(name: "Fredoka-Regular", size: 14) ?? .systemFont(ofSize: 14)

            cherry.setFill()
            UIBezierPath(rect: CGRect(x: 0, y: 0, width: 612, height: 10)).fill()

            (file.name as NSString).draw(
                in: CGRect(x: 56, y: 64, width: 500, height: 80),
                withAttributes: [.font: title, .foregroundColor: ink]
            )
            let details = [
                "Type: \(file.type.rawValue)",
                "Size: \(file.size)",
                "Added: \(file.date)",
                "Tags: \(file.tags.joined(separator: ", "))",
                "",
                "This is a sample document from Purrperty's demo data.",
                "Import a file from the Documents page to keep a real one here.",
            ].joined(separator: "\n")
            (details as NSString).draw(
                in: CGRect(x: 56, y: 160, width: 500, height: 400),
                withAttributes: [.font: body, .foregroundColor: ink]
            )
        }
    }
}
