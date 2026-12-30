import Contacts
import Foundation

/// Something a label can do besides say a note.
///
/// Most are ordinary links, so any phone can act on the tag without Labelo.
enum LabelAction: Equatable, Sendable {
    case openPage(URL)
    case call(String)
    case faceTime(String)
    case message(number: String, text: String)
    case email(address: String, subject: String)
    case place(String)
    case shortcut(String)
    case contact(ContactCard)
    case wiFi(WiFiNetwork)
    case whatsApp(number: String, text: String)
    case directions(String)
    case profile(SocialNetwork, String)
    case crypto(Coin, address: String)
    case event(EventCard)
    case bluetooth(BluetoothDevice)
    case custom(CustomRecord)
    /// Scrambled words, opened with a password.
    case secret(SecretNote)
    case filament(Filament)

    init?(_ payload: Tag.Payload) {
        switch payload {
        case .text:
            return nil
        case .data(let data):
            if let record = MarkedRecord(stored: data) {
                if record.type == SecretNote.recordType, let note = SecretNote(record: record.body) {
                    self = .secret(note)
                } else if record.type == Filament.recordType, let filament = Filament(record: record.body) {
                    self = .filament(filament)
                } else {
                    return nil
                }
            } else if let network = WiFiNetwork(stored: data) {
                self = .wiFi(network)
            } else if let event = EventCard(calendar: data) {
                self = .event(event)
            } else if let device = BluetoothDevice(stored: data) {
                self = .bluetooth(device)
            } else if let record = CustomRecord(stored: data) {
                self = .custom(record)
            } else if let card = ContactCard(vCard: data) {
                self = .contact(card)
            } else {
                return nil
            }
        case .url(let url):
            self.init(url)
        }
    }

    init(_ url: URL) {
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        func query(_ name: String) -> String { parts?.queryItems?.first { $0.name == name }?.value ?? "" }
        // "tel:123" keeps its number in the path, "facetime://123" in the host.
        // "facetime://me@icloud.com" is split into a user and a host.
        let target = parts.map { ($0.user.map { $0 + "@" } ?? "") + ($0.host ?? "") + $0.path } ?? ""

        switch url.scheme?.lowercased() {
        case "tel": self = .call(target)
        case "facetime", "facetime-audio": self = .faceTime(target)
        case "sms": self = .message(number: target, text: query("body"))
        case "mailto": self = .email(address: target, subject: query("subject"))
        case let scheme? where Coin(rawValue: scheme) != nil && !target.isEmpty:
            self = .crypto(Coin(rawValue: scheme)!, address: target)
        case "shortcuts" where !query("name").isEmpty: self = .shortcut(query("name"))
        case "http", "https":
            let place = [query("q"), query("address"), query("ll")].first { !$0.isEmpty }
            let known: LabelAction? = if parts?.host == "maps.apple.com", !query("daddr").isEmpty {
                .directions(query("daddr"))
            } else if parts?.host == "wa.me" {
                .whatsApp(number: "+" + target.dropFirst("wa.me/".count), text: query("text"))
            } else {
                SocialNetwork.profile(at: url).map { .profile($0.0, $0.1) }
            }
            if let known, known.url == url {
                // Only when it is exactly the link Labelo would write, so changing a label never alters it.
                self = known
            } else if parts?.host == "maps.apple.com", let place {
                self = .place(place)
            } else {
                self = .openPage(url)
            }
        case "geo": self = .place(target)
        default: self = .openPage(url)
        }
    }

    /// Nil when the details can't make a working label.
    var payload: Tag.Payload? {
        switch self {
        case .openPage(let url): .url(url)
        case .contact(let card): card.vCard.map { .data($0) }
        case .wiFi(let network): .data(network.stored)
        case .event(let event): .data(event.calendar)
        case .bluetooth(let device): .data(device.stored)
        case .custom(let record): .data(record.stored)
        case .secret(let note): .data(MarkedRecord(type: SecretNote.recordType, body: note.record).stored)
        case .filament(let filament): .data(MarkedRecord(type: Filament.recordType, body: filament.record).stored)
        default: url.map { .url($0) }
        }
    }

    /// What to open when the person asks for the action. The ones without a link are handled in the app.
    var url: URL? {
        var parts = URLComponents()
        switch self {
        case .openPage(let url): return url
        case .contact, .wiFi, .event, .bluetooth, .custom, .secret, .filament: return nil
        case .profile(let network, let name): return network.url(name)
        case .crypto(let coin, let address):
            parts.scheme = coin.rawValue
            parts.path = address
        case .whatsApp(let number, let text):
            parts.scheme = "https"
            parts.host = "wa.me"
            parts.path = "/" + number.filter { $0.isASCII && $0.isNumber }
            if !text.isEmpty { parts.queryItems = [URLQueryItem(name: "text", value: text)] }
        case .directions(let place):
            parts.scheme = "https"
            parts.host = "maps.apple.com"
            parts.path = "/"
            parts.queryItems = [URLQueryItem(name: "daddr", value: place)]
        case .call(let number):
            parts.scheme = "tel"
            parts.path = Self.dialable(number)
        case .faceTime(let target):
            parts.scheme = "facetime"
            parts.path = target.contains("@") ? target : Self.dialable(target)
        case .message(let number, let text):
            parts.scheme = "sms"
            parts.path = Self.dialable(number)
            if !text.isEmpty { parts.queryItems = [URLQueryItem(name: "body", value: text)] }
        case .email(let address, let subject):
            parts.scheme = "mailto"
            parts.path = address
            if !subject.isEmpty { parts.queryItems = [URLQueryItem(name: "subject", value: subject)] }
        case .place(let place):
            parts.scheme = "https"
            parts.host = "maps.apple.com"
            parts.path = "/"
            parts.queryItems = [URLQueryItem(name: "q", value: place)]
        case .shortcut(let name):
            parts.scheme = "shortcuts"
            parts.host = "run-shortcut"
            parts.queryItems = [URLQueryItem(name: "name", value: name)]
        }
        // Mail, Messages and Maps read a bare plus sign as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }

    /// Words for the button that does it.
    var buttonTitle: String {
        switch self {
        case .openPage(let url): url.isWebPage ? "Open web page" : "Open link"
        case .whatsApp: "Open WhatsApp"
        case .directions: "Get directions"
        case .profile(let network, _): "Open \(network.title)"
        case .crypto: "Copy address"
        case .event: "Add to calendar"
        case .bluetooth: "Copy device address"
        case .custom: "Copy it"
        case .secret: "Unlock the note"
        case .filament: "Copy the details"
        case .call: "Call"
        case .faceTime: "FaceTime"
        case .message: "Send message"
        case .email: "Write email"
        case .place: "Show on map"
        case .shortcut: "Run shortcut"
        case .contact: "Add to contacts"
        case .wiFi(let network): network.password.isEmpty ? "Copy network name" : "Copy password"
        }
    }

    var symbol: String {
        switch self {
        case .openPage(let url): url.isWebPage ? "safari.fill" : "link"
        case .whatsApp: "message.fill"
        case .directions: "arrow.triangle.turn.up.right.diamond.fill"
        case .profile: "person.crop.circle.fill"
        case .event: "calendar.badge.plus"
        case .secret: "lock.open.fill"
        case .crypto, .bluetooth, .custom, .filament: "doc.on.doc.fill"
        case .call: "phone.fill"
        case .faceTime: "video.fill"
        case .message: "message.fill"
        case .email: "envelope.fill"
        case .place: "map.fill"
        case .shortcut: "bolt.fill"
        case .contact: "person.crop.circle.badge.plus"
        case .wiFi: "doc.on.doc.fill"
        }
    }

    /// What it holds, for the screen and for speech.
    var summary: String {
        switch self {
        case .openPage(let url): url.isWebPage ? "Web page at \(url.host() ?? url.absoluteString)" : "Link: \(url.absoluteString)"
        case .whatsApp(let number, let text): text.isEmpty ? "WhatsApp to \(number)" : "WhatsApp to \(number): \(text)"
        case .directions(let place): "Directions to \(place)"
        case .profile(let network, let name): "\(name) on \(network.title)"
        case .crypto(let coin, let address): "\(coin.title) address \(address)"
        case .event(let event): event.summary
        case .bluetooth(let device): "Bluetooth device \(device.name.isEmpty ? device.address : device.name)"
        case .custom(let record): record.text
        case .secret: "A secret note. You need its password to read it."
        case .filament(let filament): ([filament.title] + filament.facts.map { "\($0.title): \($0.value)" }).joined(separator: "\n")
        case .call(let number): "Phone number \(number)"
        case .faceTime(let target): "FaceTime with \(target)"
        case .message(let number, let text): text.isEmpty ? "Message to \(number)" : "Message to \(number): \(text)"
        case .email(let address, let subject): subject.isEmpty ? "Email to \(address)" : "Email to \(address) about \(subject)"
        case .place(let place): "Place: \(place)"
        case .shortcut(let name): "Shortcut called \(name)"
        case .contact(let card): card.summary
        case .wiFi(let network): "Wi-Fi network \(network.name)"
        }
    }

    private static func dialable(_ number: String) -> String {
        number.filter { $0.isASCII && ($0.isNumber || "+*#,".contains($0)) }
    }
}

struct ContactCard: Equatable, Sendable {
    var name = ""
    var phone = ""
    var email = ""

    init(name: String, phone: String, email: String) {
        self.name = name
        self.phone = phone
        self.email = email
    }

    init?(vCard: Data) {
        guard let contact = try? CNContactVCardSerialization.contacts(with: vCard).first else { return nil }
        let full = CNContactFormatter.string(from: contact, style: .fullName) ?? contact.organizationName
        self.init(
            name: full, phone: contact.phoneNumbers.first?.value.stringValue ?? "",
            email: contact.emailAddresses.first.map { $0.value as String } ?? ""
        )
    }

    /// Written by hand because the system's version adds lines that waste space on a small tag.
    var vCard: Data? {
        guard !name.isEmpty else { return nil }
        var lines = ["BEGIN:VCARD", "VERSION:3.0", "N:;\(Self.escape(name));;;", "FN:\(Self.escape(name))"]
        if !phone.isEmpty { lines.append("TEL:\(Self.escape(phone))") }
        if !email.isEmpty { lines.append("EMAIL:\(Self.escape(email))") }
        lines.append("END:VCARD")
        return Data(lines.joined(separator: "\r\n").utf8)
    }

    var summary: String {
        ["Contact card for \(name)", phone, email].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\n", with: " ")
    }
}

struct WiFiNetwork: Codable, Equatable, Sendable {
    var name: String
    var password: String

    init(name: String, password: String) {
        self.name = name
        self.password = password
    }

    /// How the network is kept in the database.
    init?(stored: Data) {
        guard let network = try? JSONDecoder().decode(WiFiNetwork.self, from: stored) else { return nil }
        self = network
    }

    /// Always in the same order, because labels are compared to check that a tag was written properly.
    var stored: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self)) ?? Data()
    }

    // MARK: The standard Wi-Fi record, which Android phones join from directly.

    static let recordType = Data("application/vnd.wfa.wsc".utf8)

    var record: Data {
        let isOpen = password.isEmpty
        let credential = Self.field(0x1026, Data([1]))
            + Self.field(0x1045, Data(name.utf8))
            + Self.field(0x1003, Data(isOpen ? [0, 1] : [0, 0x20]))
            + Self.field(0x100F, Data(isOpen ? [0, 1] : [0, 0x08]))
            + Self.field(0x1027, Data(password.utf8))
            + Self.field(0x1020, Data(repeating: 0xFF, count: 6))
        return Self.field(0x100E, credential)
    }

    init?(record: Data) {
        guard let credential = Self.fields(record)[0x100E] else { return nil }
        let fields = Self.fields(credential)
        guard let name = fields[0x1045].flatMap({ String(data: $0, encoding: .utf8) }), !name.isEmpty else { return nil }
        self.init(name: name, password: fields[0x1027].flatMap { String(data: $0, encoding: .utf8) } ?? "")
    }

    private static func field(_ type: UInt16, _ value: Data) -> Data {
        Data([UInt8(type >> 8), UInt8(type & 0xFF), UInt8(value.count >> 8), UInt8(value.count & 0xFF)]) + value
    }

    private static func fields(_ data: Data) -> [UInt16: Data] {
        let bytes = [UInt8](data)
        var result: [UInt16: Data] = [:]
        var index = 0
        while index + 4 <= bytes.count {
            let type = UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1])
            let end = index + 4 + (Int(bytes[index + 2]) << 8 | Int(bytes[index + 3]))
            guard end <= bytes.count else { break }
            result[type] = Data(bytes[(index + 4)..<end])
            index = end
        }
        return result
    }
}
