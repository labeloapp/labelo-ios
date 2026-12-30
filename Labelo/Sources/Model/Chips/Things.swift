import Foundation

/// A game figure. Only the open pages that say which one it is are read.
struct Figure: Codable, Equatable, Hashable, Identifiable, Sendable {
    /// Sixteen digits: which character, then which figure.
    let id: String
    var name = "Unknown figure"
    var series = ""
    var game = ""
    var image: URL?

    static func read(_ link: TagLink) async throws -> Figure {
        guard link.kind == .type2, let data = try? await link.send(Data([0x30, 0x15])), let id = data.at(0, 8),
              let start = try? await link.send(Data([0x30, 0x03])), start.at(0, 4) == Data([0xF1, 0x10, 0xFF, 0xEE]) else {
            throw NFCProblem.other(title: "This isn’t an Amiibo", advice: "Hold the top of your iPhone on the base of the figure, or on the middle of a card.")
        }
        return Figure(id: id.hex.replacingOccurrences(of: " ", with: ""))
    }

    /// Looks the figure up by its number, which is all that is sent.
    func named(_ load: (URL) async throws -> Data) async -> Figure {
        struct Answer: Decodable {
            struct Entry: Decodable { let name, amiiboSeries, gameSeries: String; let image: URL }
            let amiibo: Entry
        }
        guard let url = URL(string: "https://amiiboapi.org/api/amiibo/?id=\(id.lowercased())"),
              let data = try? await load(url), let entry = try? JSONDecoder().decode(Answer.self, from: data).amiibo else { return self }
        var known = self
        (known.name, known.series, known.game, known.image) = (entry.name, entry.amiiboSeries, entry.gameSeries, entry.image)
        return known
    }
}

/// A Philips Sonicare brush head, which counts how long it has been used.
struct BrushHead: Equatable, Sendable {
    let usedSeconds: Int
    let targetSeconds: Int
    let madeCode: String

    var share: Double { targetSeconds > 0 ? Double(usedSeconds) / Double(targetSeconds) : 0 }

    static func read(_ link: TagLink) async throws -> BrushHead {
        guard link.kind == .type2, let first = try? await link.send(Data([0x30, 0x20])),
              let second = try? await link.send(Data([0x30, 0x24])),
              let words = try? await link.contents().result, let head = BrushHead(first + second), "\(words)".lowercased().contains("philips") else {
            throw NFCProblem.other(title: "This isn’t a Sonicare brush head", advice: "Hold the top of your iPhone against the bottom of the brush head, off the handle.")
        }
        return head
    }

    /// Pages 0x20 to 0x27.
    init?(_ pages: Data) {
        guard let target = pages.at(4, 2)?.number(lowFirst: true), let used = pages.at(16, 2)?.number(lowFirst: true) else { return nil }
        // Some heads store the target the other way round.
        let swapped = pages.at(4, 2)!.number()
        targetSeconds = [target, swapped].contains(21_600) ? 21_600 : target
        usedSeconds = used
        madeCode = String(decoding: (pages.at(6, 10) ?? Data()).filter { (0x20...0x7E).contains($0) }, as: UTF8.self)
    }
}
