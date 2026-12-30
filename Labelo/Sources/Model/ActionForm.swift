import Foundation

/// The part of the editor that says what a label does.
struct ActionForm: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case note, webPage, call, message, whatsApp, faceTime, email
        case place, directions, event, contact, profile, wiFi
        case shortcut, appLink, crypto, bluetooth, custom, payment, review

        /// In small groups, with the everyday ones first.
        static let groups: [(title: String, kinds: [Kind])] = [
            ("Everyday", [.note, .webPage, .wiFi, .shortcut]),
            ("People", [.call, .message, .whatsApp, .faceTime, .email, .contact, .profile]),
            ("Places and dates", [.place, .directions, .event]),
            ("Business and payments", [.payment, .review, .crypto]),
            ("More", [.appLink, .bluetooth, .custom])
        ]

        var id: Self { self }

        var title: String {
            switch self {
            case .note: "Show and say a text"
            case .webPage: "Open a web page"
            case .call: "Call someone"
            case .faceTime: "FaceTime someone"
            case .message: "Send a text message"
            case .email: "Write an email"
            case .place: "Show a place on the map"
            case .contact: "Share a contact"
            case .wiFi: "Share a Wi-Fi password"
            case .shortcut: "Run a shortcut"
            case .whatsApp: "Write on WhatsApp"
            case .directions: "Give directions to a place"
            case .event: "Add a calendar event"
            case .profile: "Open a social profile"
            case .appLink: "Open another app’s link"
            case .crypto: "Share a crypto address"
            case .bluetooth: "Connect to Bluetooth on Android"
            case .custom: "Store your own data"
            case .payment: "Ask for a payment"
            case .review: "Ask for a Google review"
            }
        }

        /// For a tile, where what it does is already clear.
        var shortTitle: String {
            switch self {
            case .note: "Text or label"
            case .webPage: "Web link"
            case .call: "Phone number"
            case .faceTime: "FaceTime"
            case .message: "Text message"
            case .email: "Email"
            case .place: "Place on the map"
            case .contact: "Contact"
            case .wiFi: "Wi-Fi"
            case .shortcut: "Shortcut"
            case .whatsApp: "WhatsApp"
            case .directions: "Directions"
            case .event: "Calendar event"
            case .profile: "Social profile"
            case .appLink: "App link"
            case .crypto: "Crypto address"
            case .bluetooth: "Bluetooth (Android)"
            case .custom: "Custom data"
            case .payment: "PayPal, Venmo or Cash App"
            case .review: "Google review"
            }
        }

        var symbol: String {
            switch self {
            case .note: "text.bubble.fill"
            case .webPage: "safari.fill"
            case .call: "phone.fill"
            case .faceTime: "video.fill"
            case .message: "message.fill"
            case .email: "envelope.fill"
            case .place: "map.fill"
            case .contact: "person.crop.circle.fill"
            case .wiFi: "wifi"
            case .shortcut: "bolt.fill"
            case .whatsApp: "bubble.left.and.bubble.right.fill"
            case .directions: "arrow.triangle.turn.up.right.diamond.fill"
            case .event: "calendar"
            case .profile: "person.2.fill"
            case .appLink: "link"
            case .crypto: "bitcoinsign.circle.fill"
            case .bluetooth: "headphones"
            case .custom: "curlybraces"
            case .payment: "creditcard.fill"
            case .review: "star.fill"
            }
        }

        /// Said when the one thing this kind needs is missing.
        var missing: String {
            switch self {
            case .note: ""
            case .webPage: "Add a full web address, such as example.com."
            case .whatsApp: "Add the full number first, starting with a plus sign and the country code."
            case .directions: "Add an address or the name of a place first."
            case .event: ""
            case .profile: "Add the name of the profile first."
            case .appLink: "Add the whole link first, such as spotify:album:123."
            case .crypto: "Add the address first."
            case .bluetooth: "Add the device’s address first, such as 00:1A:7D:DA:71:13."
            case .custom: "Add the type, such as text/plain, and the data first."
            case .payment: "Add your name on that service first."
            case .review: "Add the Place ID first. It starts with ChIJ on most places."
            case .call, .message: "Add a phone number first."
            case .faceTime: "Add a phone number or email address first."
            case .email: "Add an email address first."
            case .place: "Add an address or the name of a place first."
            case .contact: "Add a phone number or email address first."
            case .wiFi: "Add the name of the network first."
            case .shortcut: "Add the name of the shortcut first."
            }
        }
    }

    var kind: Kind = .note
    var note = ""
    /// The number, address, place or name the action needs.
    var target = ""
    /// A second, optional detail: message words, email subject, password or a contact's email.
    var extra = ""
    var network: SocialNetwork = .instagram
    var payment: SocialNetwork = .payPal
    var coin: Coin = .bitcoin
    static let reviewStart = "https://search.google.com/local/writereview?placeid="
    /// To the minute, which is what the picker shows and the tag keeps.
    var date = EventCard.toTheMinute(Date())

    init(_ payload: Tag.Payload) {
        guard let action = LabelAction(payload) else {
            if case .text(let text) = payload { note = text }
            return
        }
        switch action {
        case .secret, .filament: break
        case .openPage(let url) where url.absoluteString.hasPrefix(Self.reviewStart):
            (kind, target) = (.review, String(url.absoluteString.dropFirst(Self.reviewStart.count)))
        case .profile(let network, let name) where network.isPayment: (kind, target, payment) = (.payment, name, network)
        case .openPage(let url): (kind, target) = (url.isWebPage ? .webPage : .appLink, url.absoluteString)
        case .whatsApp(let number, let text): (kind, target, extra) = (.whatsApp, number, text)
        case .directions(let place): (kind, target) = (.directions, place)
        case .profile(let network, let name): (kind, target, self.network) = (.profile, name, network)
        case .crypto(let coin, let address): (kind, target, self.coin) = (.crypto, address, coin)
        case .event(let event): (kind, target, date) = (.event, event.place, event.start)
        case .bluetooth(let device): (kind, target, extra) = (.bluetooth, device.address, device.name)
        case .custom(let record): (kind, target, extra) = (.custom, record.type, record.text)
        case .call(let number): (kind, target) = (.call, number)
        case .faceTime(let who): (kind, target) = (.faceTime, who)
        case .message(let number, let text): (kind, target, extra) = (.message, number, text)
        case .email(let address, let subject): (kind, target, extra) = (.email, address, subject)
        case .place(let place): (kind, target) = (.place, place)
        case .shortcut(let name): (kind, target) = (.shortcut, name)
        case .contact(let card): (kind, target, extra) = (.contact, card.phone, card.email)
        case .wiFi(let network): (kind, target, extra) = (.wiFi, network.name, network.password)
        }
    }

    /// Nil when something the action needs is missing.
    func payload(name: String) -> Tag.Payload? {
        let target = target.trimmingCharacters(in: .whitespacesAndNewlines)
        let extra = extra.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasNumber = target.contains(where: \.isNumber)

        switch kind {
        case .note: return Tag.payload(fromDetails: note)
        case .webPage:
            let address = target.contains("://") ? target : "https://" + target
            if case .url(let url) = Tag.payload(fromDetails: address) { return .url(url) }
            return nil
        case .call: return hasNumber ? LabelAction.call(target).payload : nil
        case .faceTime: return hasNumber || target.contains("@") ? LabelAction.faceTime(target).payload : nil
        case .message: return hasNumber ? LabelAction.message(number: target, text: extra).payload : nil
        case .email: return target.contains("@") ? LabelAction.email(address: target, subject: extra).payload : nil
        case .place: return target.isEmpty ? nil : LabelAction.place(target).payload
        case .whatsApp: return target.filter(\.isNumber).count >= 7 && target.hasPrefix("+")
            ? LabelAction.whatsApp(number: target, text: extra).payload : nil
        case .directions: return target.isEmpty ? nil : LabelAction.directions(target).payload
        case .event: return LabelAction.event(EventCard(title: name, start: date, place: target)).payload
        case .review:
            return target.count > 10 && target.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) })
                ? URL(string: Self.reviewStart + target).map { .url($0) } : nil
        case .payment:
            let name = String(target.drop { "@$".contains($0) })
            return name.isEmpty || name.contains(where: { $0.isWhitespace || $0 == "/" })
                ? nil : LabelAction.profile(payment, name).payload
        case .profile:
            let name = target.hasPrefix("@") ? String(target.dropFirst()) : target
            return name.isEmpty || name.contains(where: { $0.isWhitespace || $0 == "/" })
                ? nil : LabelAction.profile(network, name).payload
        case .appLink:
            guard let url = URL(string: target), url.scheme != nil, target.last != ":", !target.contains(where: \.isWhitespace)
            else { return nil }
            return .url(url)
        case .crypto:
            return target.isEmpty || target.contains(where: \.isWhitespace)
                ? nil : LabelAction.crypto(coin, address: target).payload
        case .bluetooth: return BluetoothDevice(name: extra, address: target).map { .data($0.stored) }
        case .custom:
            let parts = target.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty }), target.allSatisfy(\.isASCII),
                  !target.contains(where: \.isWhitespace), target.utf8.count < 256, !extra.isEmpty else { return nil }
            return .data(CustomRecord(type: target.lowercased(), text: extra).stored)
        case .shortcut: return target.isEmpty ? nil : LabelAction.shortcut(target).payload
        case .contact:
            guard !target.isEmpty || !extra.isEmpty else { return nil }
            return LabelAction.contact(ContactCard(name: name, phone: target, email: extra)).payload
        case .wiFi: return target.isEmpty ? nil : LabelAction.wiFi(WiFiNetwork(name: target, password: self.extra)).payload
        }
    }
}
