import ComposableArchitecture
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Everything needed to bring labels to a new phone, in one file the person keeps.
struct Backup: Codable, Equatable, Sendable {
    struct Scan: Codable, Equatable, Sendable {
        let id: UUID
        let label: UUID
        let readAt: Date
    }

    var version = 1
    var labels: [Tag]
    var scans: [Scan]
    var recordings: [String: Data]

    static func make() async throws -> Backup {
        @Dependency(\.database) var database
        @Dependency(\.recording) var recording
        let labels = try await database.getTags()
        var backup = Backup(labels: labels, scans: [], recordings: [:])
        for label in labels {
            backup.scans += try await database.getHistory(label).map { Scan(id: $0.id, label: label.id, readAt: $0.readAt) }
            if let data = recording.data(label.id) { backup.recordings[label.id.uuidString] = data }
        }
        return backup
    }

    /// Adds what is missing. A label already on this phone stays as it is.
    /// Returns how many labels were added.
    func restore() async throws -> Int {
        @Dependency(\.database) var database
        @Dependency(\.recording) var recording
        let known = Set(try await database.getTags().map(\.id))
        let missing = labels.filter { !known.contains($0.id) }
        for label in missing {
            try await database.save(label)
            for scan in scans where scan.label == label.id {
                try await database.saveHistoryEntry(HistoryEntry(id: scan.id, tag: label, readAt: scan.readAt))
            }
            if let data = recordings[label.id.uuidString] { try recording.restore(label.id, data) }
        }
        return missing.count
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let backup: Backup

    init(_ backup: Backup) { self.backup = backup }

    init(configuration: ReadConfiguration) throws {
        backup = try JSONDecoder().decode(Backup.self, from: configuration.file.regularFileContents ?? Data())
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try JSONEncoder().encode(backup))
    }
}
