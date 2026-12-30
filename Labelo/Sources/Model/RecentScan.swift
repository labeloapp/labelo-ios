import ComposableArchitecture
import Foundation

/// One scan, whoever made the tag. Kept on this phone so an answer can be found again.
struct RecentScan: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let content: NFCSessionClient.ReadResult
    let readAt: Date

    static let limit = 100
}

extension SharedKey where Self == FileStorageKey<[RecentScan]>.Default {
    static var recentScans: Self {
        Self[.fileStorage(.applicationSupportDirectory.appending(path: "RecentScans.json")), default: []]
    }
}
