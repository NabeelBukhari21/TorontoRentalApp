//
//  SupabaseDocumentRepository.swift
//  RentalApp (Purrperty)
//
//  Supabase — The document library, live (migration 20261222000100).
//
//  Files go to the `documents` bucket under <organization>/library/, and a
//  row in `documents` files each one by category (the app's folders).
//  Favourites are per person. Opening a file downloads it once into
//  Caches, keyed by its storage path.
//

import Foundation
import Observation
import OSLog
import SwiftUI
import Supabase

@MainActor
@Observable
final class SupabaseDocumentRepository: DocumentRepositoryProtocol {

    @ObservationIgnored private let client: SupabaseClient
    @ObservationIgnored private let cache: RepositoryCache
    private(set) var uploads: [DocUpload] = []
    @ObservationIgnored private static let namespace = "documents.live"
    @ObservationIgnored private static let bucket = "documents"

    init(client: SupabaseClient, cache: RepositoryCache) {
        self.client = client
        self.cache = cache
    }

    /// The app's folders, each a document category.
    @ObservationIgnored private let folderList: [(folder: DocFolder, category: String)] = [
        (DocFolder(id: "leases", name: "Leases", icon: DS.Icons.lease, tint: DS.Colors.brandInk), "lease"),
        (DocFolder(id: "insurance", name: "Insurance", icon: "shield.fill", tint: DS.Colors.accentSkyInk), "insurance"),
        (DocFolder(id: "financials", name: "Financials", icon: DS.Icons.payment, tint: DS.Colors.success), "financial"),
        (DocFolder(id: "inspections", name: "Inspections", icon: "checklist", tint: DS.Colors.accentGoldInk), "inspection"),
        (DocFolder(id: "photos", name: "Photos", icon: DS.Icons.camera, tint: DS.Colors.accentBlushInk), "photo")
    ]

    private func folderID(forCategory category: String) -> String {
        switch category {
        case "invoice", "financial": "financials"
        case "photo": "photos"
        case "insurance": "insurance"
        case "inspection": "inspections"
        default: "leases"
        }
    }

    private struct Row: Decodable, Sendable {
        let id: UUID
        let name: String
        let category: String
        let fileKind: String
        let fileStoragePath: String
        let fileByteSize: Int
        let tags: [String]
        let createdAt: Date
        let isFavorite: Bool
        enum CodingKeys: String, CodingKey {
            case id, name, category, tags
            case fileKind = "file_kind"
            case fileStoragePath = "file_storage_path"
            case fileByteSize = "file_byte_size"
            case createdAt = "created_at"
            case isFavorite = "is_favorite"
        }
    }

    // MARK: Reads

    func files(matching query: DocumentQuery, forceRefresh: Bool) async throws -> Page<DocFile> {
        query.apply(to: try await all(forceRefresh: forceRefresh)).page(query.page)
    }

    func folders() async throws -> [DocFolder] { folderList.map(\.folder) }

    func tags() async throws -> [String] {
        Array(Set(try await all(forceRefresh: false).flatMap(\.tags))).sorted()
    }

    func fileCount(inFolderID id: String) async throws -> Int {
        try await all(forceRefresh: false).filter { $0.folderID == id }.count
    }

    private func all(forceRefresh: Bool) async throws -> [DocFile] {
        try await cache.fetch(key: "\(Self.namespace).all", lifetime: 30, forceRefresh: forceRefresh) {
            do {
                let rows: [Row] = try await self.client.from("document_library")
                    .select("id, name, category, file_kind, file_storage_path, file_byte_size, tags, created_at, is_favorite")
                    .order("created_at", ascending: false)
                    .execute().value
                return rows.map { row in
                    DocFile(
                        id: row.id,
                        name: row.name,
                        type: Self.type(forKind: row.fileKind),
                        size: RecordPresentation.byteLabel(row.fileByteSize),
                        date: RecordPresentation.monthDay(row.createdAt),
                        folderID: self.folderID(forCategory: row.category),
                        tags: row.tags,
                        paletteIndex: Int(row.id.uuid.0) % 6,
                        isFavorite: row.isFavorite,
                        remotePath: row.fileStoragePath
                    )
                }
            } catch {
                throw SupabaseErrorMapper.map(error)
            }
        }
    }

    func localCopy(of file: DocFile) async throws -> URL? {
        guard let path = file.remotePath else { return DocumentFiles.url(for: file) }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        let ext = (path as NSString).pathExtension
        let local = caches.appendingPathComponent(file.id.uuidString).appendingPathExtension(ext.isEmpty ? "pdf" : ext)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        do {
            let data = try await client.storage.from(Self.bucket).download(path: path)
            try data.write(to: local, options: [.atomic, .completeFileProtection])
            return local
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    // MARK: Writes

    func toggleFavorite(_ fileID: UUID) async throws {
        do {
            try await client.rpc("toggle_document_favorite", params: ["p_document": fileID.uuidString.lowercased()]).execute()
            cache.invalidate(prefix: Self.namespace)
        } catch {
            throw SupabaseErrorMapper.map(error)
        }
    }

    /// Only a real file can go to the server; there's nothing to upload by name.
    func upload(named name: String, type: DocFileType, folderID: String) async throws {
        throw AppError.validation("Choose a file to upload.")
    }

    func add(_ file: DocumentFiles.Imported, folderID: String) async throws {
        let upload = DocUpload(name: file.name, type: file.type)
        withAnimation(DS.Motion.bouncy) { uploads.append(upload) }
        defer { withAnimation(DS.Motion.bouncy) { uploads.removeAll { $0.id == upload.id } } }

        struct Org: Decodable { let organizationId: UUID; enum CodingKeys: String, CodingKey { case organizationId = "organization_id" } }
        struct Insert: Encodable {
            let name, category, file_storage_path, file_name, file_kind: String
            let file_byte_size: Int
            let tags: [String]
        }
        do {
            let data = try Data(contentsOf: file.url)
            let org: Org = try await client.rpc("current_session_context").select("organization_id").single().execute().value
            let ext = file.url.pathExtension
            let path = "\(org.organizationId.uuidString.lowercased())/library/\(UUID().uuidString.lowercased())\(ext.isEmpty ? "" : ".\(ext)")"
            try await client.storage.from(Self.bucket).upload(path, data: data, options: FileOptions(contentType: Self.contentType(ext)))
            if let index = uploads.firstIndex(where: { $0.id == upload.id }) {
                withAnimation(DS.Motion.smooth) { uploads[index].progress = 0.9 }
            }
            try await client.from("documents").insert(Insert(
                name: file.name,
                category: folderList.first { $0.folder.id == folderID }?.category ?? "other",
                file_storage_path: path, file_name: file.url.lastPathComponent,
                file_kind: Self.kind(for: file.type), file_byte_size: data.count,
                tags: [String(Calendar.current.component(.year, from: .now))]
            )).execute()
            cache.invalidate(prefix: Self.namespace)
        } catch {
            AppLog.app.failure("Document upload failed", error: error)
            throw SupabaseErrorMapper.map(error)
        }
    }

    // MARK: Mapping

    private static func type(forKind kind: String) -> DocFileType {
        switch kind {
        case "image": .image
        case "spreadsheet": .spreadsheet
        case "pdf": .pdf
        default: .contract
        }
    }

    private static func kind(for type: DocFileType) -> String {
        switch type {
        case .image: "image"
        case .spreadsheet: "spreadsheet"
        case .pdf, .contract: "pdf"
        }
    }

    private static func contentType(_ ext: String) -> String {
        switch ext.lowercased() {
        case "pdf": "application/pdf"
        case "jpg", "jpeg": "image/jpeg"
        case "png": "image/png"
        case "heic": "image/heic"
        case "csv": "text/csv"
        case "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        default: "application/octet-stream"
        }
    }
}
