#if targetEnvironment(simulator)
import CoreNFC
import Foundation

/// The simulator has no NFC, so this stands in for one sticker lying on the table.
///
/// Launch with `-simulatedTag blank|label|expired|text|link|call|contact|wifi|event|unformatted|timeout|occupied|locked`,
/// or `suica|amiibo|brush|spool|secret`, to choose what is on it.
extension NFCSessionClient {
    static var simulated: NFCSessionClient {
        let sticker = Sticker()
        return NFCSessionClient { tag, replacing in
            try await sticker.write(tag, replacing: replacing)
        } read: {
            try await sticker.read()
        } inspect: {
            try await sticker.inspect()
        } copy: { message, replacing in
            try await sticker.copy(message, replacing: replacing)
        } erase: { _ in
            try await sticker.erase()
        } lock: { _ in
            try await sticker.lock()
        } change: { change, _ in
            try await sticker.change(change)
        } run: { commands, kind in
            try await sticker.run(commands, kind)
        } open: { _, work in
            try await Task.sleep(for: .seconds(0.8))
            try await work(sticker.link())
        } each: { _, work in
            for number in 1...3 {
                try await Task.sleep(for: .seconds(0.8))
                if case .finish = await work(sticker.link(number)) { return }
            }
        }
    }

    private actor Sticker {
        var content: ReadResult?
        lazy var isLocked = kind == "locked"
        lazy var chip = SimulatedNTAG213(isSetUp: kind != "unformatted")
        let kind = UserDefaults.standard.string(forKey: "simulatedTag") ?? "blank"

        func write(_ tag: Tag, replacing: Bool) async throws {
            try await Task.sleep(for: .seconds(0.8))
            try refuse()
            if kind == "occupied", !replacing { throw NFCProblem.occupied("Tomato soup") }
            content = .tag(tag)
            if let message = TagCodec.message(for: tag) { fill(LiveNFCSession.bytes(of: message)) }
        }

        func read() async throws -> ReadResult {
            try await Task.sleep(for: .seconds(0.8))
            if let content { return content }
            let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
            let today = CalendarDay(Date())
            switch kind {
            case "label":
                return .tag(Tag(id: id, name: "Tomato soup", payload: .text("Heat gently for five minutes. Serves two.")))
            case "expired":
                return .tag(Tag(
                    id: id, name: "Chicken curry", payload: .text("Freezer, top drawer. Two portions."),
                    useBy: CalendarDay(today.date.addingTimeInterval(-3 * 86_400))
                ))
            case "text": return .text("Bus stop 14, towards the station")
            case "link": return .content(.url(URL(string: "https://example.com/museum/room-4")!), title: "")
            case "call": return .tag(Tag(id: id, name: "Pharmacy", payload: LabelAction.call("+387 33 123 456").payload!))
            case "contact":
                let card = ContactCard(name: "Ana Marić", phone: "+387 61 222 333", email: "ana@example.com")
                return .content(LabelAction.contact(card).payload!, title: "")
            case "wifi":
                let network = WiFiNetwork(name: "Home", password: "correct horse")
                return .tag(Tag(id: id, name: "Our Wi-Fi", payload: LabelAction.wiFi(network).payload!))
            case "event":
                let event = EventCard(title: "Dentist", start: EventCard.toTheMinute(Date().addingTimeInterval(86_400)), place: "Main Street 5")
                return .tag(Tag(id: id, name: "Dentist", payload: LabelAction.event(event).payload!))
            case "secret":
                let note = try SecretNote.lock("The spare key is with Ana", password: "correct horse")
                return .content(LabelAction.secret(note).payload!, title: "")
            case "spool":
                var spool = Filament()
                (spool.brand, spool.name, spool.material, spool.weight) = ("Prusament", "Galaxy Black", 1, 1000)
                (spool.color, spool.print, spool.bed) = (Data([0x3D, 0x3E, 0x3D]), 240...260, 70...90)
                return .content(LabelAction.filament(spool).payload!, title: "")
            case "unformatted" where chip.pages[3] == [0, 0, 0, 0]: throw NFCProblem.tagNotSupported
            case "timeout": throw NFCProblem.timedOut
            default: return .empty
            }
        }

        func inspect() async throws -> TagReport {
            let isBare = chip.pages[3] == [0, 0, 0, 0]
            let content = isBare ? .empty : try await read()
            let tag: Tag? = switch content {
            case .tag(let tag): tag
            case .text(let text): Tag(name: text)
            case .content(let payload, let title): Tag(name: title, payload: payload)
            case .empty, .unknown: nil
            }
            let message = tag.flatMap(TagCodec.message(for:))
            var found = TagInspector.Findings(chip: "NFC Type 2 tag", maker: "NXP")
            found.add("Tag type", "NFC Forum Type 2")
            found.add("Standard", "ISO/IEC 14443-3, Type A")
            await TagInspector.type2(serial: SimulatedNTAG213.serial, in: &found, reconnect: {}) { try self.chip.send($0) }
            chip.leaveField()
            return TagReport(
                chip: found.chip, maker: "NXP", serial: "04:E1:0C:DA:99:3C:80",
                used: message?.length ?? 0, capacity: isBare ? 0 : 137, isWritable: !isLocked, holdsRecords: !isBare,
                records: message.map(TagCodec.descriptions(of:)) ?? [],
                rawRecords: message.map(TagCodec.rawDescriptions(of:)) ?? [],
                facts: found.facts, memory: found.memory,
                message: message.map(LiveNFCSession.bytes(of:)),
                title: isBare ? found.chip : content.summary ?? "This tag is blank",
                password: found.password, countsScans: found.countsScans, needsSetUp: found.needsSetUp
            )
        }

        func change(_ change: TagChange) async throws {
            try await Task.sleep(for: .seconds(0.8))
            defer { chip.leaveField() }
            let changer = TagChanger { try self.chip.send($0) }
            switch change {
            case .addPassword(let password): try await changer.addPassword(password)
            case .removePassword(let password): try await changer.removePassword(password)
            case .countScans(let on): try await changer.countScans(on)
            case .setUp: try await changer.setUp()
            }
        }

        func run(_ commands: [Data], _ kind: RawCommand.Kind) async throws -> [RawCommand.Answer] {
            try await Task.sleep(for: .seconds(0.8))
            guard kind == .type2 else { throw NFCProblem.tagNotSupported }
            defer { chip.leaveField() }
            return await RawCommand.run(commands) { try self.chip.send($0) }
        }

        func link(_ number: Int = 0) -> TagLink {
            if number > 0 { (content, isLocked) = (nil, false) }
            var link = SimulatedCards.link(kind) ?? TagLink(kind: .type2, serial: SimulatedNTAG213.serial, send: { try await self.send($0) })
            link.contents = {
                let result = try await self.read()
                return .init(message: result == .empty ? nil : Data(), capacity: 492, isWritable: await !self.isLocked, result: result)
            }
            link.write = { try await self.put($0) }
            return link
        }

        private func send(_ command: Data) throws -> Data { try chip.send(command) }

        private func put(_ data: Data) throws {
            try refuse()
            guard let message = NFCNDEFMessage(data: data) else { throw NFCProblem.writeNotConfirmed }
            content = TagCodec.result(from: message)
            fill(data)
        }

        /// The same bytes also go in the pages, so the tools that look there find them.
        private func fill(_ data: Data) {
            let bytes = [UInt8](Data([0x03, UInt8(min(data.count, 254))]) + data + Data([0xFE]))
            guard data.count <= 137 else { return }
            for (index, page) in Data(bytes).chunks(of: 4).enumerated() { chip.pages[4 + index] = [UInt8](page + Data(count: 4 - page.count)) }
        }

        private func refuse() throws {
            if isLocked { throw NFCProblem.readOnly }
            if chip.pages[0x29][3] <= 0x2C { throw NFCProblem.passwordProtected }
        }

        func copy(_ data: Data, replacing: Bool) async throws {
            try await Task.sleep(for: .seconds(0.8))
            try refuse()
            if kind == "occupied", !replacing { throw NFCProblem.occupied("Tomato soup") }
            guard let message = NFCNDEFMessage(data: data) else { throw NFCProblem.writeNotConfirmed }
            content = TagCodec.result(from: message)
        }

        func erase() async throws {
            try await Task.sleep(for: .seconds(0.8))
            try refuse()
            content = .empty
        }

        func lock() async throws {
            if try await read() == .empty { throw NFCProblem.blank }
            isLocked = true
        }
    }
}

/// An NTAG213 that follows the rules in NXP's data sheet, so a mistake shows here and not on someone's sticker.
struct SimulatedNTAG213 {
    struct Refused: Error {}
    static let serial = Data([0x04, 0xE1, 0x0C, 0xDA, 0x99, 0x3C, 0x80])

    var pages: [[UInt8]]
    private(set) var isUnlocked = false
    private(set) var wrongTries = 0
    /// Stops answering after this many writes, as when the phone moves away.
    var writesLeft = Int.max

    init(isSetUp: Bool = true) {
        pages = Array(repeating: [0, 0, 0, 0], count: 0x2D)
        pages[0] = [0x04, 0xE1, 0x0C, 0x61]
        pages[1] = [0xDA, 0x99, 0x3C, 0x80]
        pages[2] = [0xFF, 0x48, 0, 0]
        if isSetUp {
            pages[3] = [0xE1, 0x10, 0x12, 0x00]
            pages[4] = [0x03, 0x00, 0xFE, 0x00]
        }
        pages[0x29] = [0x04, 0, 0, 0xFF]
        pages[0x2A] = [0, 0x05, 0, 0]
        pages[0x2B] = [0xFF, 0xFF, 0xFF, 0xFF]
    }

    mutating func leaveField() { isUnlocked = false }

    mutating func send(_ command: Data) throws -> Data {
        let bytes = [UInt8](command)
        let firstProtected = Int(pages[0x29][3]), access = pages[0x2A][0]
        func refuses(_ page: Int) -> Bool { page >= firstProtected && !isUnlocked }

        switch bytes[0] {
        case 0x60: return Data([0, 4, 4, 2, 1, 0, 0x0F, 3])
        case 0x3C: return Data(hexText: "8B76052EE42F5567BEB53238B3E3F9950707C0DCC956B5C5EFCFDB709B2D82B3")!
        case 0x39 where access & 0x10 != 0: return Data([7, 0, 0])
        case 0x30:
            let page = Int(bytes[1])
            guard page < pages.count, access & 0x80 == 0 || !refuses(page) else { throw Refused() }
            return Data((page..<(page + 4)).flatMap { index -> [UInt8] in
                let index = index % pages.count
                // The password and its answer can never be read.
                return index == 0x2B ? [0, 0, 0, 0] : index == 0x2C ? [0, 0] + pages[index][2...] : pages[index]
            })
        case 0x1B:
            let limit = Int(access & 0x07)
            guard limit == 0 || wrongTries < limit, Array(bytes[1...]) == pages[0x2B] else {
                wrongTries += 1
                isUnlocked = false
                throw Refused()
            }
            wrongTries = 0
            isUnlocked = true
            return Data(pages[0x2C][0..<2])
        case 0xA2:
            let page = Int(bytes[1])
            guard bytes.count == 6, writesLeft > 0, (2..<pages.count).contains(page), !refuses(page),
                  access & 0x40 == 0 || !(0x29...0x2A).contains(page) else { throw Refused() }
            writesLeft -= 1
            let new = Array(bytes[2...])
            switch page {
            // These bits can be set but never cleared.
            case 2: pages[2] = Array(pages[2][0..<2]) + zip(pages[2][2...], new[2...]).map { $0 | $1 }
            case 3: pages[3] = zip(pages[3], new).map { $0 | $1 }
            default: pages[page] = new
            }
            return Data([0x0A])
        default: throw Refused()
        }
    }
}
#endif
