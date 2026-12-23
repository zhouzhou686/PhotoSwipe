import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Pure-text note associated with a photo's `PHAsset.localIdentifier`.
/// Never copies or modifies image data, preserving iCloud "Optimize iPhone Storage".
struct PhotoNoteEntry: Codable, Equatable, Identifiable {
    let assetIdentifier: String
    var text: String
    var updatedAt: TimeInterval
    /// Optional fallback metadata for human-readable backups and diagnostics.
    var creationTimestamp: TimeInterval?

    var id: String { assetIdentifier }
}

/// Serializable backup payload exported/imported via the iOS Files app / iCloud Drive.
struct PhotoNotesBackupPayload: Codable {
    let version: Int
    let exportedAt: TimeInterval
    let notes: [PhotoNoteEntry]
}

/// FileDocument wrapper enabling `.fileExporter` to save a tiny `.json` backup to Files / iCloud Drive.
struct PhotoNotesBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(payload: PhotoNotesBackupPayload) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.data = (try? encoder.encode(payload)) ?? Data("{}".utf8)
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Lightweight local persistence for photo notes (`Application Support/PhotoSwipe/notes.json`).
final class PhotoNoteStore {
    private let fileURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = appSupport.appendingPathComponent("PhotoSwipe", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.fileURL = folder.appendingPathComponent("notes.json")
    }

    func loadAll() -> [String: PhotoNoteEntry] {
        guard let data = try? Data(contentsOf: fileURL) else {
            return [:]
        }
        if let dict = try? JSONDecoder().decode([String: PhotoNoteEntry].self, from: data) {
            return dict
        }
        if let payload = try? JSONDecoder().decode(PhotoNotesBackupPayload.self, from: data) {
            return Dictionary(uniqueKeysWithValues: payload.notes.map { ($0.assetIdentifier, $0) })
        }
        return [:]
    }

    func saveAll(_ notes: [String: PhotoNoteEntry]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(notes) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }

    func makeBackupPayload(from notes: [String: PhotoNoteEntry]) -> PhotoNotesBackupPayload {
        let sorted = notes.values.sorted { $0.updatedAt > $1.updatedAt }
        return PhotoNotesBackupPayload(
            version: 1,
            exportedAt: Date().timeIntervalSince1970,
            notes: sorted
        )
    }

    func decodeBackup(from data: Data) throws -> [PhotoNoteEntry] {
        if let payload = try? JSONDecoder().decode(PhotoNotesBackupPayload.self, from: data) {
            return payload.notes
        }
        let dict = try JSONDecoder().decode([String: PhotoNoteEntry].self, from: data)
        return Array(dict.values)
    }

    /// Approximate on-disk storage footprint in bytes (pure text JSON).
    func storageSizeBytes() -> Int64 {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attrs[.size] as? NSNumber else {
            return 0
        }
        return size.int64Value
    }
}
