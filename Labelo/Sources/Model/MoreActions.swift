import Foundation

extension URL {
    var isWebPage: Bool { ["http", "https"].contains(scheme?.lowercased()) }
}

/// A record of bytes that only makes sense to one kind of tool, kept with its type.
struct MarkedRecord: Equatable {
    private static let mark = Data("labelo-record\0".utf8)
    let type: Data
    let body: Data

    init(type: Data, body: Data) { (self.type, self.body) = (type, body) }

    init?(stored: Data) {
        guard stored.starts(with: Self.mark), let length = stored.at(Self.mark.count, 1)?.first,
              let type = stored.at(Self.mark.count + 1, Int(length)) else { return nil }
        self.init(type: type, body: Data(stored.dropFirst(Self.mark.count + 1 + Int(length))))
    }

    var stored: Data { Self.mark + Data([UInt8(type.count)]) + type + body }
}

/// Sites where a person has a page of their own.
enum SocialNetwork: String, CaseIterable, Identifiable, Sendable {
    case instagram, facebook, x, tikTok, youTube, linkedIn, threads, blueSky, telegram, snapchat
    case twitch, pinterest, spotify, gitHub
    case payPal, venmo, cashApp

    static let payments: [SocialNetwork] = [.payPal, .venmo, .cashApp]
    static let social = allCases.filter { !payments.contains($0) }
    var isPayment: Bool { Self.payments.contains(self) }

    var id: Self { self }

    var title: String {
        switch self {
        case .instagram: "Instagram"
        case .facebook: "Facebook"
        case .x: "X"
        case .tikTok: "TikTok"
        case .youTube: "YouTube"
        case .linkedIn: "LinkedIn"
        case .threads: "Threads"
        case .blueSky: "Bluesky"
        case .telegram: "Telegram"
        case .snapchat: "Snapchat"
        case .twitch: "Twitch"
        case .pinterest: "Pinterest"
        case .spotify: "Spotify"
        case .gitHub: "GitHub"
        case .payPal: "PayPal"
        case .venmo: "Venmo"
        case .cashApp: "Cash App"
        }
    }

    private var start: String {
        switch self {
        case .instagram: "https://instagram.com/"
        case .facebook: "https://facebook.com/"
        case .x: "https://x.com/"
        case .tikTok: "https://tiktok.com/@"
        case .youTube: "https://youtube.com/@"
        case .linkedIn: "https://linkedin.com/in/"
        case .threads: "https://threads.net/@"
        case .blueSky: "https://bsky.app/profile/"
        case .telegram: "https://t.me/"
        case .snapchat: "https://snapchat.com/add/"
        case .twitch: "https://twitch.tv/"
        case .pinterest: "https://pinterest.com/"
        case .spotify: "https://open.spotify.com/user/"
        case .gitHub: "https://github.com/"
        case .payPal: "https://paypal.me/"
        case .venmo: "https://venmo.com/u/"
        case .cashApp: "https://cash.app/$"
        }
    }

    func url(_ name: String) -> URL? {
        name.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "._-")))
            .flatMap { URL(string: start + $0) }
    }

    static func profile(at url: URL) -> (SocialNetwork, String)? {
        let address = url.absoluteString
        for network in allCases where address.hasPrefix(network.start) {
            let name = address.dropFirst(network.start.count).removingPercentEncoding ?? ""
            if !name.isEmpty, !name.contains(where: { "/?#".contains($0) }) { return (network, name) }
        }
        return nil
    }
}

enum Coin: String, CaseIterable, Identifiable, Sendable {
    case bitcoin, ethereum, litecoin

    var id: Self { self }
    var title: String { rawValue.capitalized }
}

/// One event, as the standard calendar text other phones and computers read.
struct EventCard: Equatable, Sendable {
    static let recordType = Data("text/calendar".utf8)

    var title: String
    var start: Date
    var place = ""

    static func toTheMinute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    private static func formatter(_ format: String, zone: TimeZone?) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.dateFormat = format
        return formatter
    }

    var calendar: Data {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "BEGIN:VEVENT", "SUMMARY:\(Self.escape(title))"]
        lines.append("DTSTART:" + Self.formatter("yyyyMMdd'T'HHmmss'Z'", zone: .gmt).string(from: start))
        if !place.isEmpty { lines.append("LOCATION:\(Self.escape(place))") }
        lines += ["END:VEVENT", "END:VCALENDAR"]
        return Data(lines.joined(separator: "\r\n").utf8)
    }

    init(title: String, start: Date, place: String = "") {
        self.title = title
        self.start = start
        self.place = place
    }

    init?(calendar: Data) {
        guard let text = String(data: calendar, encoding: .utf8), text.uppercased().hasPrefix("BEGIN:VCALENDAR") else { return nil }
        // Long lines are folded: the next line starts with a space.
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n ", with: "").split(separator: "\n").map(String.init)
        guard let first = lines.firstIndex(where: { $0.uppercased() == "BEGIN:VEVENT" }) else { return nil }
        var title = "", place = "", start: Date?
        for line in lines[first...] {
            guard line.uppercased() != "END:VEVENT" else { break }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let value = String(line[line.index(after: colon)...])
            let field = line[..<colon].split(separator: ";").map(String.init)
            switch field.first?.uppercased() {
            case "SUMMARY": title = Self.unescape(value)
            case "LOCATION": place = Self.unescape(value)
            case "DTSTART":
                let zone = field.first { $0.uppercased().hasPrefix("TZID=") }.flatMap { TimeZone(identifier: String($0.dropFirst(5))) }
                start = if value.hasSuffix("Z") {
                    Self.formatter("yyyyMMdd'T'HHmmss'Z'", zone: .gmt).date(from: value)
                } else {
                    Self.formatter(value.count == 8 ? "yyyyMMdd" : "yyyyMMdd'T'HHmmss", zone: zone ?? .current).date(from: value)
                }
            default: break
            }
        }
        guard let start else { return nil }
        self.init(title: title, start: start, place: place)
    }

    var summary: String {
        let when = "Event on \(start.formatted(date: .long, time: .shortened))"
        return place.isEmpty ? when : "\(when), \(place)"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\n", with: "\\n")
    }

    private static func unescape(_ text: String) -> String {
        var result = "", isEscaped = false
        for character in text {
            if isEscaped {
                result.append(character == "n" || character == "N" ? "\n" : character)
                isEscaped = false
            } else if character == "\\" {
                isEscaped = true
            } else {
                result.append(character)
            }
        }
        return result
    }
}

/// The standard pairing record. Android phones act on it. iPhones don't, so Labelo says so.
struct BluetoothDevice: Codable, Equatable, Sendable {
    static let recordType = Data("application/vnd.bluetooth.ep.oob".utf8)

    let bluetoothName: String
    /// Six pairs, such as 00:1A:7D:DA:71:13.
    let address: String
    var name: String { bluetoothName }

    init?(name: String, address: String) {
        guard let bytes = Data(hexText: address), bytes.count == 6 else { return nil }
        bluetoothName = String(name.prefix(60))
        self.address = bytes.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    init?(stored: Data) {
        guard let device = try? JSONDecoder().decode(Self.self, from: stored) else { return nil }
        self = device
    }

    var stored: Data { sortedJSON(self) }

    /// Length, then the address backwards, then the name.
    var record: Data {
        var body = Data((Data(hexText: address) ?? Data()).reversed())
        let words = Data(name.utf8)
        if !words.isEmpty { body += Data([UInt8(clamping: words.count + 1), 0x09]) + words }
        let length = body.count + 2
        return Data([UInt8(length & 0xFF), UInt8(length >> 8)]) + body
    }

    init?(record: Data) {
        let bytes = [UInt8](record)
        guard bytes.count >= 8 else { return nil }
        var name = "", index = 8
        while index + 1 < bytes.count, bytes[index] > 0 {
            let end = min(index + 1 + Int(bytes[index]), bytes.count)
            if [0x08, 0x09].contains(bytes[index + 1]), index + 2 <= end {
                name = String(decoding: bytes[(index + 2)..<end], as: UTF8.self)
            }
            index = end
        }
        self.init(name: name, address: Data(bytes[2..<8].reversed()).hex)
    }
}

/// Words with a media type of the person's choosing, for other apps and machines.
struct CustomRecord: Codable, Equatable, Sendable {
    let recordType: String
    let text: String
    var type: String { recordType }

    init(type: String, text: String) {
        recordType = type
        self.text = text
    }

    init?(stored: Data) {
        guard let record = try? JSONDecoder().decode(Self.self, from: stored) else { return nil }
        self = record
    }

    var stored: Data { sortedJSON(self) }
}

/// Always in the same order, because labels are compared to check that a tag was written properly.
private func sortedJSON(_ value: some Encodable) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(value)) ?? Data()
}

extension Data {
    /// Reads "04 A2 ff", "04:A2:FF" or "04a2ff". Nil when anything else is in there.
    init?(hexText: String) {
        let digits = hexText.filter { !$0.isWhitespace && $0 != ":" && $0 != "-" }
        guard !digits.isEmpty, digits.count.isMultiple(of: 2), digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        let all = Array(digits)
        self.init(stride(from: 0, to: all.count, by: 2).compactMap { UInt8(String(all[$0...($0 + 1)]), radix: 16) })
    }
}
