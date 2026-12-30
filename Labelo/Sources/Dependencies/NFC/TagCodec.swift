import CoreNFC
import Foundation

/// Turns a label into tag records and back.
///
/// A label is stored as:
/// 1. a standard text record, "name" then a new line then the details, which any NFC app can read
/// 2. a standard link, contact, calendar, Wi-Fi, Bluetooth or other media record, when the label does something
/// 3. a short Labelo record with the label's id and use-by date
///
/// Version 1.0 wrote its JSON twice, which didn't fit on small stickers. Those tags are still read.
enum TagCodec {
    static let recordType = Data("labelo.app:l".utf8)
    private static let contactType = Data("text/vcard".utf8)
    private static let version: UInt8 = 2

    static func message(for tag: Tag) -> NFCNDEFMessage? {
        var text = tag.name
        if case .text(let note) = tag.payload, !note.isEmpty { text += "\n" + note }

        // What the tag does comes first, because other phones act on the first record they know.
        var records: [NFCNDEFPayload] = []
        switch tag.payload {
        case .text:
            break
        case .url(let url):
            guard let record = NFCNDEFPayload.wellKnownTypeURIPayload(url: url) else { return nil }
            records.append(record)
        case .data(let data):
            if let marked = MarkedRecord(stored: data) {
                records.append(mediaRecord(marked.type, marked.body))
            } else if let network = WiFiNetwork(stored: data) {
                records.append(mediaRecord(WiFiNetwork.recordType, network.record))
            } else if EventCard(calendar: data) != nil {
                records.append(mediaRecord(EventCard.recordType, data))
            } else if let device = BluetoothDevice(stored: data) {
                records.append(mediaRecord(BluetoothDevice.recordType, device.record))
            } else if let custom = CustomRecord(stored: data) {
                records.append(mediaRecord(Data(custom.type.utf8), Data(custom.text.utf8)))
            } else {
                records.append(mediaRecord(contactType, data))
            }
        }
        records.append(textRecord(text))
        records.append(NFCNDEFPayload(format: .nfcExternal, type: recordType, identifier: Data(), payload: metadata(for: tag)))
        return NFCNDEFMessage(records: records)
    }

    /// A message with nothing but one link, for chips that fill part of it in themselves.
    static func link(_ url: URL) -> Data? {
        NFCNDEFPayload.wellKnownTypeURIPayload(url: url).map { LiveNFCSession.bytes(of: NFCNDEFMessage(records: [$0])) }
    }

    static func record(_ type: Data, _ body: Data) -> Data? {
        LiveNFCSession.bytes(of: NFCNDEFMessage(records: [mediaRecord(type, body)]))
    }

    static func result(from message: NFCNDEFMessage) -> NFCSessionClient.ReadResult {
        var text: String?
        var payload: Tag.Payload?
        var metadata: (id: UUID, useBy: CalendarDay?)?
        var hasUnknown = false

        for record in message.records {
            switch content(of: record) {
            case .empty: continue
            case .text(let string): text = text ?? string
            case .payload(let found): payload = payload ?? found
            case .metadata(let id, let useBy): metadata = (id, useBy)
            case .version1(let tag): return .tag(tag)
            case .unknown: hasUnknown = true
            }
        }

        if let metadata, let text {
            let parts = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            return .tag(Tag(
                id: metadata.id, name: parts[0], payload: payload ?? .text(parts.count > 1 ? parts[1] : ""),
                useBy: metadata.useBy
            ))
        }
        if let payload { return .content(payload, title: text ?? "") }
        if let text, !text.isEmpty { return .text(text) }
        return hasUnknown ? .unknown : .empty
    }

    /// Plain words for each record, for people who want to see everything on a tag.
    static func descriptions(of message: NFCNDEFMessage) -> [String] {
        message.records.compactMap { record in
            switch content(of: record) {
            case .empty: nil
            case .text(let text): "Text: \(text)"
            case .payload(let payload): LabelAction(payload)?.summary
            case .metadata: "Labelo label"
            case .version1(let tag): "Label from an older Labelo: \(tag.name)"
            case .unknown where record.type.lowercased == Data("android.com:pkg".utf8):
                "Opens an Android app: \(String(decoding: record.payload, as: UTF8.self))"
            case .unknown:
                "Other data, \(String(decoding: record.type.prefix(40), as: UTF8.self)), \(record.payload.count) bytes"
            }
        }
    }

    /// The same records exactly as they are stored.
    static func rawDescriptions(of message: NFCNDEFMessage) -> [String] {
        message.records.map { record in
            let format = switch record.typeNameFormat {
            case .empty: "Empty"
            case .nfcWellKnown: "NFC Forum well-known"
            case .media: "Media type"
            case .absoluteURI: "Absolute URI"
            case .nfcExternal: "External"
            case .unchanged: "Unchanged"
            default: "Unknown"
            }
            var lines = ["Format: \(format) (\(record.typeNameFormat.rawValue))"]
            if !record.type.isEmpty { lines.append("Type: \(String(decoding: record.type, as: UTF8.self))") }
            if !record.identifier.isEmpty { lines.append("ID: \(record.identifier.hex)") }
            lines.append("Payload: \(record.payload.count) bytes")
            if !record.payload.isEmpty { lines.append(record.payload.hex) }
            return lines.joined(separator: "\n")
        }
    }

    private enum Content {
        case empty, unknown
        case text(String)
        case payload(Tag.Payload)
        case metadata(UUID, CalendarDay?)
        case version1(Tag)
    }

    private static func content(of record: NFCNDEFPayload) -> Content {
        switch record.typeNameFormat {
        case .empty:
            return .empty
        case .nfcWellKnown:
            if let text = record.wellKnownTypeTextPayload().0 { return .text(text) }
            if let url = record.wellKnownTypeURIPayload() { return .payload(.url(url)) }
            // A "smart poster" wraps a link in a message of its own.
            if record.type == Data("Sp".utf8), let inner = NFCNDEFMessage(data: record.payload),
               let url = inner.records.lazy.compactMap({ $0.wellKnownTypeURIPayload() }).first {
                return .payload(.url(url))
            }
            return .unknown
        case .absoluteURI:
            return URL(string: String(decoding: record.type, as: UTF8.self)).map { .payload(.url($0)) } ?? .unknown
        case .media:
            let type = record.type.lowercased
            let marked = MarkedRecord(type: type, body: record.payload).stored
            if LabelAction(.data(marked)) != nil { return .payload(.data(marked)) }
            if type == WiFiNetwork.recordType {
                return WiFiNetwork(record: record.payload).map { .payload(.data($0.stored)) } ?? .unknown
            }
            if [contactType, Data("text/x-vcard".utf8)].contains(type), ContactCard(vCard: record.payload) != nil {
                return .payload(.data(record.payload))
            }
            if type == EventCard.recordType, EventCard(calendar: record.payload) != nil {
                return .payload(.data(record.payload))
            }
            if type == BluetoothDevice.recordType, let device = BluetoothDevice(record: record.payload) {
                return .payload(.data(device.stored))
            }
            // Words of any other type can still be read out. Anything else is left alone.
            if let text = String(data: record.payload, encoding: .utf8), !text.isEmpty,
               !text.unicodeScalars.contains(where: { $0.value < 32 && !["\n", "\r", "\t"].contains($0) }) {
                return .payload(.data(CustomRecord(type: String(decoding: record.type, as: UTF8.self), text: text).stored))
            }
            return .unknown
        case .nfcExternal where record.type.lowercased == recordType:
            return parse(record.payload).map { .metadata($0.id, $0.useBy) } ?? .unknown
        case .nfcExternal:
            return (try? JSONDecoder().decode(Tag.self, from: record.payload)).map { .version1($0) } ?? .unknown
        default:
            return .unknown
        }
    }

    private static func mediaRecord(_ type: Data, _ payload: Data) -> NFCNDEFPayload {
        NFCNDEFPayload(format: .media, type: type, identifier: Data(), payload: payload)
    }

    /// A standard text record in UTF-8. Core NFC's own helper uses UTF-16, which takes twice the space.
    private static func textRecord(_ text: String) -> NFCNDEFPayload {
        let language = Data((Locale.current.language.languageCode?.identifier ?? "en").utf8.prefix(63))
        let payload = Data([UInt8(language.count)]) + language + Data(text.utf8)
        return NFCNDEFPayload(format: .nfcWellKnown, type: Data("T".utf8), identifier: Data(), payload: payload)
    }

    /// 1 byte version, 16 bytes id, then optionally 2 bytes year, 1 month, 1 day.
    private static func metadata(for tag: Tag) -> Data {
        var data = Data([version])
        withUnsafeBytes(of: tag.id.uuid) { data.append(contentsOf: $0) }
        if let day = tag.useBy {
            data.append(contentsOf: [UInt8(day.year >> 8 & 0xFF), UInt8(day.year & 0xFF), UInt8(day.month), UInt8(day.day)])
        }
        return data
    }

    private static func parse(_ data: Data) -> (id: UUID, useBy: CalendarDay?)? {
        let bytes = [UInt8](data)
        guard bytes.count >= 17, bytes[0] == version else { return nil }
        let id = bytes[1..<17].withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
        guard bytes.count >= 21, (1...12).contains(bytes[19]), (1...31).contains(bytes[20]) else { return (id, nil) }
        return (id, CalendarDay(year: Int(bytes[17]) << 8 | Int(bytes[18]), month: Int(bytes[19]), day: Int(bytes[20])))
    }
}

private extension Data {
    /// NFC external type names are case-insensitive.
    var lowercased: Data { Data(String(decoding: self, as: UTF8.self).lowercased().utf8) }
}
