import ComposableArchitecture
import Foundation
import SwiftData

actor Database {
    private let container: ModelContainer
    private let context: ModelContext

    /// Pass a URL to open a store somewhere other than the app's own location.
    init(url: URL? = nil) throws {
        let configuration = url.map { ModelConfiguration(url: $0) } ?? ModelConfiguration(isStoredInMemoryOnly: false)
        container = try ModelContainer(for: TagDTO.self, HistoryEntryDTO.self, configurations: configuration)
        context = ModelContext(container)
    }

    func getTags() throws -> [Tag] {
        try context.fetch(FetchDescriptor<TagDTO>()).map(\.toModel)
    }

    /// Updates the label if it is already here, so its history stays attached.
    func save(_ tag: Tag) throws {
        if let existing = try find(tag.id) {
            existing.name = tag.name
            existing.payload = .from(model: tag.payload)
            existing.useBy = tag.useBy?.iso
        } else {
            context.insert(TagDTO(from: tag))
        }
        try context.save()
    }

    func delete(_ tag: Tag) throws {
        guard let dto = try find(tag.id) else { return }
        // The history goes first: an entry left pointing at a deleted label crashes when read.
        for entry in try entries(for: tag.id) {
            context.delete(entry)
        }
        context.delete(dto)
        try context.save()
    }

    func getHistory(for tag: Tag) throws -> [HistoryEntry] {
        try entries(for: tag.id).map(\.toModel)
    }

    func save(_ entry: HistoryEntry) throws {
        // A tag made on someone else's phone isn't stored here, so it has no history to add to.
        guard let dto = try find(entry.tag.id) else { return }
        context.insert(HistoryEntryDTO(id: entry.id, tag: dto, readAt: entry.readAt))
        try context.save()
    }

    private func find(_ id: UUID) throws -> TagDTO? {
        try context.fetch(FetchDescriptor<TagDTO>(predicate: #Predicate { $0.id == id })).first
    }

    private func entries(for id: UUID) throws -> [HistoryEntryDTO] {
        try context.fetch(FetchDescriptor<HistoryEntryDTO>(
            predicate: #Predicate { $0.tag.id == id },
            sortBy: [SortDescriptor(\.readAt, order: .reverse)]
        ))
    }
}

extension DatabaseClient {
    static var live: DatabaseClient {
        let database: Database
        do {
            database = try Database()
        } catch {
            fatalError("Failed to open the label store: \(error)")
        }

        return DatabaseClient(database)
    }

    init(_ database: Database) {
        self.init {
            try await database.getTags()
        } save: { tag in
            try await database.save(tag)
        } delete: { tag in
            try await database.delete(tag)
        } getHistory: { tag in
            try await database.getHistory(for: tag)
        } saveHistoryEntry: { entry in
            try await database.save(entry)
        }
    }
}
