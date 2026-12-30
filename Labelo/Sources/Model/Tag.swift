import Foundation

struct Tag: Codable, Identifiable, Equatable, Sendable {
    enum Payload: Codable, Equatable, Hashable, Sendable {
        case text(String)
        case url(URL)
        case data(Data)
    }

    let id: UUID
    /// What the thing is. The first and largest words on the label.
    var name: String
    /// Everything else worth knowing: a note, a link, or a contact or Wi-Fi network as data.
    var payload: Payload
    var useBy: CalendarDay?

    init(id: UUID = UUID(), name: String, payload: Payload = .text(""), useBy: CalendarDay? = nil) {
        self.id = id
        self.name = name
        self.payload = payload
        self.useBy = useBy
    }
}

extension Tag {
    /// What the label can do, if it does more than say a note.
    var action: LabelAction? { LabelAction(payload) }

    /// The note, or a plain description of what the label does.
    var details: String {
        if case .text(let text) = payload { text } else { action?.summary ?? "" }
    }

    /// A note that is only a web address becomes a link, so nobody has to choose a type first.
    static func payload(fromDetails details: String) -> Payload {
        let text = details.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return .text(text) }

        let lowered = text.lowercased()
        let candidate = lowered.hasPrefix("www.") ? "https://" + text : text
        guard
            let url = URL(string: candidate),
            let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
            url.host()?.contains(".") == true
        else { return .text(text) }
        return .url(url)
    }

    /// The whole label as natural sentences. A date comes straight after the name,
    /// because a warning shouldn't wait behind a long note.
    func spoken(today: CalendarDay) -> String {
        var parts = [name]
        if let useBy {
            parts.append(UseByStatus(day: useBy, today: today).spoken)
        }
        parts.append(details)
        return parts.joinedAsSentences()
    }
}

extension [String] {
    /// Joins with full stops, without doubling one that is already there.
    func joinedAsSentences() -> String {
        map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .reduce(into: "") { result, part in
                if let last = result.last { result += last.isPunctuation ? " " : ". " }
                result += part
            }
    }
}
