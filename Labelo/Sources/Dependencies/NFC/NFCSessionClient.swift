import ComposableArchitecture
import Foundation

@DependencyClient
struct NFCSessionClient {
    /// Writes a label. Unless `replacing` is true, a tag that already says something else is left alone.
    var write: @Sendable (_ tag: Tag, _ replacing: Bool) async throws -> Void
    var read: @Sendable () async throws -> ReadResult
    /// Reads everything about a tag, including what is needed to copy it.
    var inspect: @Sendable () async throws -> TagReport
    var copy: @Sendable (_ message: Data, _ replacing: Bool) async throws -> Void
    /// Only touches the tag with this serial number, so the wrong sticker is never erased.
    var erase: @Sendable (_ serial: String) async throws -> Void
    /// Makes a tag read-only. This can never be undone.
    var lock: @Sendable (_ serial: String) async throws -> Void
    /// Changes one of the chip's own settings, only on the tag with this serial number.
    var change: @Sendable (_ change: TagChange, _ serial: String) async throws -> Void
    var run: @Sendable (_ commands: [Data], _ kind: RawCommand.Kind) async throws -> [RawCommand.Answer]
    /// Lets a tool talk to one tag. Prefer `use`, which also hands back what the tool learned.
    var open: @Sendable (_ prompt: String, _ work: @escaping @Sendable (TagLink) async throws -> Void) async throws -> Void
    /// Goes through one tag after another in a single scan, until the work says to finish or the person closes it.
    var each: @Sendable (_ prompt: String, _ work: @escaping @Sendable (TagLink) async -> NextTag) async throws -> Void

    func use<Value: Sendable>(
        _ prompt: String = "Hold the top of your iPhone on the tag.", _ work: @escaping @Sendable (TagLink) async throws -> Value
    ) async throws -> Value {
        let answer = LockIsolated<Value?>(nil)
        try await open(prompt) { link in
            let value = try await work(link)
            answer.setValue(value)
        }
        guard let value = answer.value else { throw NFCProblem.movedAway }
        return value
    }
}

enum TagChange: Equatable, Sendable {
    case addPassword(TagPassword), removePassword(TagPassword)
    case countScans(Bool)
    case setUp
}

/// Everything a phone can learn about a tag.
struct TagReport: Equatable, Sendable {
    var chip: String
    var maker: String?
    var serial: String
    var used: Int
    var capacity: Int
    var isWritable: Bool
    /// False for cards that can't hold a label, such as many travel cards.
    var holdsRecords = true
    var records: [String]
    var rawRecords: [String] = []
    var facts: [Fact] = []
    var memory: [String] = []
    /// The exact bytes, or nil when the tag is blank.
    var message: Data?
    /// Short words for what it says.
    var title: String
    var password: Password = .notAvailable
    /// Nil when the chip has no counter.
    var countsScans: Bool?
    /// A chip as it left the factory, which has to be set up before it can hold a label.
    var needsSetUp = false

    enum Password: Equatable, Sendable {
        case notAvailable, none
        /// How many wrong tries are allowed, or nil when there is no limit or it can't be read.
        case set(tries: Int?)
    }

    var hasPassword: Bool { if case .set = password { true } else { false } }

    struct Fact: Equatable, Identifiable, Sendable {
        let title: String
        let value: String
        var id: String { title }
    }

    /// Everything as plain text, to send to someone or keep.
    var fullText: String {
        var lines = [title, "Chip: \(chip)"]
        if let maker { lines.append("Maker: \(maker)") }
        lines.append("Serial number: \(serial)")
        if holdsRecords {
            lines.append("Room used: \(used) of \(capacity) bytes")
            lines.append("Can be changed: \(!isWritable ? "no" : hasPassword ? "only with its password" : "yes")")
        }
        lines += facts.map { "\($0.title): \($0.value)" }
        lines += rawRecords.enumerated().map { "\nRecord \($0.offset + 1)\n\($0.element)" }
        if !memory.isEmpty { lines += ["\nMemory"] + memory }
        return lines.joined(separator: "\n")
    }
}

extension NFCSessionClient {
    enum ReadResult: Codable, Equatable, Sendable {
        case text(String)
        /// Something another app wrote: a link, contact or Wi-Fi network.
        case content(Tag.Payload, title: String)
        case tag(Tag)
        case unknown
        case empty

        /// Short words for what is on the tag, or nil when it is blank.
        var summary: String? {
            switch self {
            case .text(let text): text
            case .content(let payload, let title): title.isEmpty ? LabelAction(payload)?.summary ?? "something" : title
            case .tag(let tag): tag.name
            case .unknown: "something Labelo can’t read"
            case .empty: nil
            }
        }
    }
}

enum NFCProblem: Error, Equatable, Sendable {
    /// The person closed the scan. Not a problem, so nothing is shown.
    case cancelled
    case timedOut
    case movedAway
    case notSupportedOnDevice
    case tagNotSupported
    case readOnly
    case tooLong(needed: Int, capacity: Int)
    case occupied(String)
    case writeNotConfirmed
    case blank
    case differentTag
    case systemBusy
    case passwordProtected
    case wrongPassword
    /// The chip's settings were locked by whoever set it up.
    case settingsLocked
    /// A tool explains in its own words what went wrong.
    case other(title: String, advice: String)

    var title: String {
        switch self {
        case .cancelled: ""
        case .timedOut: "No tag found"
        case .movedAway: "The phone moved too soon"
        case .notSupportedOnDevice: "This device can’t scan tags"
        case .tagNotSupported: "This tag won’t work"
        case .readOnly: "This tag is locked"
        case .tooLong: "Too long for this tag"
        case .occupied(let words): "This tag already says “\(words)”"
        case .writeNotConfirmed: "The tag didn’t save properly"
        case .blank: "This tag is blank"
        case .differentTag: "That is a different tag"
        case .systemBusy: "Scanning isn’t ready yet"
        case .passwordProtected: "This tag needs its password"
        case .wrongPassword: "That password didn’t work"
        case .settingsLocked: "This tag’s settings are locked"
        case .other(let title, _): title
        }
    }

    var advice: String {
        switch self {
        case .cancelled: ""
        case .timedOut: "Move the top edge of your iPhone slowly over the item, then try again."
        case .movedAway: "Hold the top of your iPhone still on the tag until it buzzes."
        case .notSupportedOnDevice: "Labelo needs an iPhone to read and write tags."
        case .tagNotSupported: "This needs an NFC sticker such as NTAG213, NTAG215 or NTAG216. For cards, passports and Amiibo, look under Tools."
        case .readOnly: "It can be read but not changed. Use a different sticker."
        case .tooLong(let needed, let capacity):
            "Shorten the details by about \(max(1, needed - capacity)) letters, or use a larger sticker such as NTAG215."
        case .occupied: "Nothing was changed. Use another sticker, or replace what is on this one."
        case .writeNotConfirmed: "Hold the phone still on the same tag and write it again."
        case .blank: "There is nothing on it yet. Write something on it first."
        case .differentTag: "Nothing was changed. Start again and hold your iPhone on the same tag both times."
        case .systemBusy: "Wait a few seconds, then try again."
        case .passwordProtected: "Nothing was changed. Remove the password first, under Tools."
        case .wrongPassword: "Check it, then hold your iPhone still on the tag and try again."
        case .other(_, let advice): advice
        case .settingsLocked: "Whoever set it up locked them for good. Use a different sticker."
        }
    }

    var spoken: String { "\(title). \(advice)" }
}

extension NFCSessionClient: DependencyKey {
    static let liveValue: NFCSessionClient = {
        #if targetEnvironment(simulator)
        .simulated
        #else
        .live
        #endif
    }()
}

extension DependencyValues {
    var nfcSession: NFCSessionClient {
        get { self[NFCSessionClient.self] }
        set { self[NFCSessionClient.self] = newValue }
    }
}
