import Foundation
import Testing

@testable import Labelo

private func hex(_ text: String) -> Data { Data(hexText: text)! }

/// The numbers are the worked examples in NXP's application note AN12196, unless a test says otherwise.
@Suite("Secure Chip Tests")
struct SecureChipTests {
    @Test
    func checksASignedLink() throws {
        let link = URL(string: "https://choose.url.com/ntag424?e=EF963FF7828658A599F3041510671E88&c=94EED9EE65337086")!
        #expect(SecureTag.check(link, key: Data(count: 16)) == .init(serial: "04:DE:5F:1E:AC:C0:40", count: 61))
        #expect(SecureTag.check(link, key: Data(repeating: 1, count: 16)) == nil)
        let copied = URL(string: link.absoluteString.replacingOccurrences(of: "7086", with: "7087"))!
        #expect(SecureTag.check(copied, key: Data(count: 16)) == nil)
    }

    @Test
    func signsInTheWayTheChipExpects() async throws {
        let answers = Answers(["A04C124213C186F22399D33AC2A30215 91AF", "3FA64DB5446D1F34CD6EA311167F5E49 85B89690C04A05F17FA7AB2F08120663 9100"])
        let tag = SecureTag { try await answers.next($0) }
        let session = try await tag.signIn(0, Data(count: 16), ours: hex("13C5DB8A5930439FC3DEF9A4C675360F"))
        #expect(session.encryption == hex("1309C877509E5A215007FF0ED19CA564"))
        #expect(session.signing == hex("4C6626F5E72EA694202139295C7A7FC7"))
        #expect(session.id == hex("9D00C4DF"))
        #expect(await answers.sent == [hex("9071000002000000"), hex("90AF00002035C3E05A752E0144BAC0DE51C1F22C56B34408A23D8AEA266CAB947EA8E0118D00")])
    }

    @Test
    func sealsAndChecksCommands() {
        var session = SecureTag.Session(encryption: hex("7A93D6571E4B180FCA6AC90C9A7488D4"), signing: hex("FC4AF159B62E549B5812394CAB1918CC"), id: hex("7614281A"))
        #expect(session.sealed(0x8D, header: hex("030000000A0000"), hex("0102030405060708090A")) == hex("030000000A00006B5E6804909962FC4E3FF5522CF0F8436C0C53315B9C73AA"))
        session.counter = 1
        #expect(session.isGenuine(Data(), hex("C26D236E4A7C046D")))
        #expect(!session.isGenuine(Data(), hex("C26D236E4A7C046E")))
    }

    @Test
    func placesTheChipsOwnValues() throws {
        let template = try #require(SecureTag.Template("https://example.com/item?id=5"))
        let file = String(decoding: template.file, as: UTF8.self)
        #expect(file.hasSuffix("example.com/item?id=5&e=" + String(repeating: "0", count: 32) + "&c=" + String(repeating: "0", count: 16)))
        let file2 = [UInt8](template.file)
        #expect(file2[template.identityAt - 2] == UInt8(ascii: "e") && file2[template.signatureAt - 2] == UInt8(ascii: "c"))
        #expect(template.signatureAt + 16 == template.file.count)
        #expect(SecureTag.Template("http://example.com") == nil && SecureTag.Template("https://a.b/#x") == nil)
    }

    /// Real chips, from the tests of github.com/gasugesu/nfc-ev2-crypto.
    @Test(arguments: [
        ("047728824D6580", "9C7068636A285FEBA1E2406654009DCE6E8A9C9CE318BE0262ED162519B970B32FB802858420D667D12CEBCD32BB4BC8AFE21C753A5A6C26", true),
        ("04518DFAA96180", "D1940D17CFEDA4BFF80359AB975F9F6514313E8F90C1D3CAAF5941AD744A1CDF9A83F883CAFE0FE95D1939B1B7E47113993324473B785D21", true),
        ("047728824D6580", "9C7068636A285FEBA1E2406654009DCE6E8A9C9CE318BE0262ED162519B970B32FB802858420D667D12CEBCD32BB4BC8AFE21C753A5A6C25", false)
    ])
    func knowsAGenuineSecureChip(serial: String, signature: String, isGenuine: Bool) {
        #expect(SecureSignature.isGenuine(serial: hex(serial), signature: hex(signature)) == isGenuine)
    }

    @Test
    func neverSendsAnIcodePasswordAsItIs() async throws {
        let sent = Sent()
        let tag = IcodeTag { code, data in
            await sent.add(code, data)
            return code == 0xB2 ? hex("1234") : Data()
        }
        try await tag.make(.password(.write, old: hex("00000000"), new: hex("01020304")))
        #expect(await sent.all == ["B2 ", "B3 02 12 34 12 34", "B4 02 13 36 11 30"])
    }

    private actor Sent {
        var all: [String] = []
        func add(_ code: Int, _ data: Data) { all.append(String(format: "%02X ", code) + data.hex) }
    }

    private actor Answers {
        var left: [Data]
        var sent: [Data] = []
        init(_ answers: [String]) { left = answers.map(hex) }
        func next(_ command: Data) throws -> Data {
            sent.append(command)
            return left.removeFirst()
        }
    }
}

@Suite("Card and Record Tests")
struct CardAndRecordTests {
    @Test
    func readsAJapaneseCard() throws {
        // Newest first. Each line holds the balance after it.
        let card = try #require(TravelCard.japan([
            hex("160100023581E326E5290C0800003A00"), hex("08020000358100000000D00700003900"), Data(count: 16)
        ]))
        #expect(card.balance == TravelCard.money(2060, "JPY", digits: 0))
        #expect(card.trips.map(\.title) == ["Money added", "Ticket machine"])
        #expect(card.trips[1].amount == nil)
        let day = try #require(card.trips[0].date)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        #expect(calendar.dateComponents([.year, .month, .day], from: day) == DateComponents(year: 2026, month: 12, day: 1))
    }

    @Test
    func readsOpalAndClipper() throws {
        // The made-up card in Metrodroid's tests.
        let opal = try #require(TravelCard.opal(hex("87D61200E004002A0014CC44A4133930")))
        #expect(opal.balance == TravelCard.money(336, "AUD"))
        #expect(opal.trips.first?.title == "Bus")
        #expect(opal.trips.first?.date == ISO8601DateFormatter().date(from: "2015-10-04T22:06:00Z"))
        let clipper = TravelCard.clipper(balance: Data(count: 18) + hex("00E1"), trips: nil)
        #expect(clipper?.balance == TravelCard.money(225, "USD"))
    }

    @Test
    func readsASpool() throws {
        let start = "a10218d2bf041b000007d0fcab45f9056a33333463353466303838080009000a76504c412050727573612047616c61787920426c61636b"
            + "0b6950727573616d656e740e1a68d3c7d7101903e8111903f41219011813443d3e3dff181c9f17ff181df93cf6182218cd182318e1182418aa182518281826183cff"
        let spool = try #require(Filament(record: hex(start)))
        #expect(spool.title == "Prusament PLA Prusa Galaxy Black")
        #expect(spool.materialName == "PLA" && spool.weight == 1012 && spool.emptySpool == 280)
        #expect(spool.print == 205...225 && spool.bed == 40...60 && spool.density == 1.24)
        #expect(spool.color == hex("3D3E3D"))
        #expect(Filament(record: Data(hex(start).prefix(60))) == nil)
    }

    @Test
    func writesASpoolItCanRead() {
        var spool = Filament()
        (spool.brand, spool.name, spool.material) = ("Prusament", "Galaxy Black", 1)
        (spool.weight, spool.emptySpool, spool.color) = (1000, 193, hex("3D3E3D"))
        (spool.print, spool.bed, spool.density, spool.diameter) = (240...260, 70...90, 1.27, 1.75)
        #expect(Filament(record: spool.record) == spool)
        let payload = LabelAction.filament(spool).payload!
        #expect(LabelAction(payload) == .filament(spool))
    }

    @Test
    func keepsASecret() throws {
        let note = try SecretNote.lock("The key is under the pot", password: "correct horse")
        #expect(note.open(password: "correct horse") == "The key is under the pot")
        #expect(note.open(password: "wrong") == nil)
        var changed = note.record
        changed[changed.count - 1] ^= 1
        #expect(SecretNote(record: changed)?.open(password: "correct horse") == nil)
        let message = try #require(TagCodec.message(for: Tag(name: "Safe", payload: LabelAction.secret(note).payload!)))
        #expect(!LiveNFCSession.bytes(of: message).contains(Data("under".utf8)))
        guard case .tag(let tag) = TagCodec.result(from: message) else { Issue.record("not a label"); return }
        #expect(tag.action == .secret(note))
    }

    @Test
    func readsABrushHead() throws {
        // A real head from kuenzi.dev/toothbrush, with 691 seconds on it.
        let head = try #require(BrushHead(hex("00000002605432323132313420 31324BB3020200000000000000000000000001")))
        #expect(head.usedSeconds == 691 && head.targetSeconds == 21_600)
    }

    @Test
    func stampsALink() async throws {
        let chip = Chip()
        let changer = TagChanger { try await chip.send($0) }
        let words = Data("....example.com?nfc=\(TagChanger.stamp)".utf8)
        await chip.fill(words)
        try await changer.stampLink()
        // The stamp starts 20 bytes in: page 4 + 5, byte 0. Counter on, password still off.
        #expect(await chip.pages(0x29) == [0xC4, 0, 9, 0xFF])
        #expect(await chip.pages(0x2A)[0] & 0x10 != 0)
        try await changer.stopStamping()
        #expect(await chip.pages(0x29) == [0x04, 0, 0, 0xFF])
    }

    private actor Chip {
        var chip = SimulatedNTAG213()
        func send(_ command: Data) throws -> Data { try chip.send(command) }
        func pages(_ index: Int) -> [UInt8] { chip.pages[index] }
        func fill(_ data: Data) {
            for (index, page) in data.chunks(of: 4).enumerated() { chip.pages[4 + index] = [UInt8](page + Data(count: 4 - page.count)) }
        }
    }
}
