import Foundation
import SwiftData
import Testing

@testable import Labelo

@Suite("Model Tests")
struct ModelTests {
    private let today = CalendarDay(year: 2027, month: 3, day: 1)

    @Test(arguments: [
        (CalendarDay(year: 2027, month: 2, day: 26), UseByStatus.Urgency.past, "Past its date by 3 days"),
        (CalendarDay(year: 2027, month: 2, day: 28), .past, "Past its date since yesterday"),
        (CalendarDay(year: 2027, month: 3, day: 1), .soon, "Use today"),
        (CalendarDay(year: 2027, month: 3, day: 2), .soon, "Use by tomorrow"),
        (CalendarDay(year: 2027, month: 3, day: 8), .soon, "Use within 7 days")
    ])
    func useBy(day: CalendarDay, urgency: UseByStatus.Urgency, headline: String) {
        let status = UseByStatus(day: day, today: today)
        #expect(status.urgency == urgency)
        #expect(status.headline == headline)
    }

    @Test
    func farDatesAreCalm() {
        #expect(UseByStatus(day: CalendarDay(year: 2027, month: 3, day: 9), today: today).urgency == .later)
    }

    @Test(arguments: [
        ("https://example.com/a", "https://example.com/a"), ("www.example.com", "https://www.example.com")
    ])
    func webAddressesBecomeLinks(details: String, link: String) {
        #expect(Tag.payload(fromDetails: details) == .url(URL(string: link)!))
    }

    @Test(arguments: ["See https://example.com", "2.5ml", "soup", ""])
    func otherDetailsStayText(details: String) {
        #expect(Tag.payload(fromDetails: details) == .text(details))
    }
}

/// The store exactly as version 1.0 defined it.
private enum Version1 {
    enum PayloadDTO: Codable {
        case text(String)
        case url(URL)
        case data(Data)
    }

    @Model
    final class TagDTO {
        @Attribute(.unique) var id: UUID
        var name: String
        var payload: PayloadDTO

        init(id: UUID, name: String, payload: PayloadDTO) {
            self.id = id
            self.name = name
            self.payload = payload
        }
    }

    @Model
    final class HistoryEntryDTO {
        @Attribute(.unique) var id: UUID
        @Relationship(deleteRule: .cascade) var tag: TagDTO
        var readAt: Date

        init(id: UUID, tag: TagDTO, readAt: Date) {
            self.id = id
            self.tag = tag
            self.readAt = readAt
        }
    }
}

@Suite("Database Tests")
struct DatabaseTests {
    private let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    @Test
    func opensLabelsFromVersion1() async throws {
        let id = UUID()
        do {
            let container = try ModelContainer(
                for: Version1.TagDTO.self, Version1.HistoryEntryDTO.self, configurations: ModelConfiguration(url: url)
            )
            let context = ModelContext(container)
            let tag = Version1.TagDTO(id: id, name: "Tea", payload: .text("Mint"))
            context.insert(Version1.HistoryEntryDTO(id: UUID(), tag: tag, readAt: day))
            try context.save()
        }

        let database = try Database(url: url)
        let tag = Tag(id: id, name: "Tea", payload: .text("Mint"))
        #expect(try await database.getTags() == [tag])
        #expect(try await database.getHistory(for: tag).map(\.readAt) == [day])
    }

    @Test
    func updatingKeepsHistoryAndDeletingRemovesIt() async throws {
        let database = try Database(url: url)
        var tag = Tag(name: "Tea")
        let other = Tag(name: "Salt")
        try await database.save(tag)
        try await database.save(other)
        try await database.save(HistoryEntry(tag: tag, readAt: day))

        tag.name = "Mint tea"
        tag.useBy = CalendarDay(year: 2027, month: 3, day: 4)
        try await database.save(tag)
        #expect(try await database.getTags().count == 2)
        #expect(try await database.getHistory(for: tag).map(\.tag) == [tag])

        try await database.delete(tag)
        #expect(try await database.getTags() == [other])
        #expect(try await database.getHistory(for: tag).isEmpty)
    }

    /// Version 1.0 crashed here.
    @Test
    func scanningALabelFromAnotherPhoneIsSafe() async throws {
        let database = try Database(url: url)
        try await database.save(HistoryEntry(tag: Tag(name: "Not mine"), readAt: day))
        #expect(try await database.getTags().isEmpty)
    }
}
