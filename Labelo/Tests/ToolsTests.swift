import ComposableArchitecture
import Foundation
import Testing

@testable import Labelo

@Suite("Label Action Tests")
struct LabelActionTests {
    @Test(arguments: [
        LabelAction.call("+38733123456"), .faceTime("ana@example.com"), .faceTime("+38733123456"),
        .message(number: "+38733123456", text: "I’m home & fine + well"), .message(number: "123", text: ""),
        .email(address: "ana@example.com", subject: "1 + 1?"), .place("Ferhadija 5, Sarajevo"),
        .shortcut("Good night"), .openPage(URL(string: "https://example.com/a?q=1")!),
        .contact(ContactCard(name: "Ana, Marić", phone: "123", email: "")), .wiFi(WiFiNetwork(name: "Home", password: "")),
        .whatsApp(number: "+38761222333", text: "Hi & bye + 1"), .directions("Ferhadija 5, Sarajevo"),
        .profile(.tikTok, "ana.maric"), .profile(.instagram, "ana_m"), .crypto(.bitcoin, address: "bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq"),
        .event(EventCard(title: "Ana, Marić", start: Date(timeIntervalSince1970: 1_800_000_060), place: "Hall; room 2")),
        .bluetooth(BluetoothDevice(name: "Speaker", address: "00:1a:7d:da:71:13")!),
        .custom(CustomRecord(type: "application/json", text: #"{"a":1}"#)), .openPage(URL(string: "spotify:album:123")!),
        .openPage(URL(string: "https://www.instagram.com/ana_m?hl=en")!)
    ])
    func survivesBeingStored(action: LabelAction) throws {
        let payload = try #require(action.payload)
        #expect(LabelAction(payload) == action)
        // Opening the label to change it and saving without a change keeps it the same.
        #expect(ActionForm(payload).payload(name: "Ana, Marić") == payload)
    }

    @Test
    func opensTheRightApp() {
        #expect(LabelAction.call("033 123-456").url?.absoluteString == "tel:033123456")
        #expect(LabelAction.faceTime("ana@example.com").url?.absoluteString == "facetime:ana@example.com")
        #expect(LabelAction.shortcut("Good night").url?.absoluteString == "shortcuts://run-shortcut?name=Good%20night")
    }

    @Test
    func writesAStandardBluetoothRecord() throws {
        let device = try #require(BluetoothDevice(name: "Hi", address: "00:1A:7D:DA:71:13"))
        #expect(device.record.hex == "0C 00 13 71 DA 7D 1A 00 03 09 48 69")
        #expect(BluetoothDevice(record: device.record) == device)
    }

    @Test
    func readsOtherPeoplesEvents() throws {
        let text = "BEGIN:VCALENDAR\nVERSION:2.0\nBEGIN:VEVENT\nDTSTART;TZID=Europe/Sarajevo:20270304T100000\nSUMMARY:Long\n  walk\nEND:VEVENT\nEND:VCALENDAR"
        let event = try #require(EventCard(calendar: Data(text.utf8)))
        #expect(event == EventCard(title: "Long walk", start: Date(timeIntervalSince1970: 1_804_150_800)))
    }

    /// The layout other phones expect, byte for byte.
    @Test
    func writesAStandardWiFiRecord() {
        let record = WiFiNetwork(name: "A", password: "B").record
        #expect(record.hex == "10 0E 00 25 10 26 00 01 01 10 45 00 01 41 10 03 00 02 00 20 10 0F 00 02 00 08 "
            + "10 27 00 01 42 10 20 00 06 FF FF FF FF FF FF")
    }
}

@Suite("Chip Tests")
struct ChipTests {
    @Test
    func readsProtectionSettings() {
        func settings(_ start: [UInt8]) -> NTAGSettings { NTAGSettings(Data(start + [UInt8](repeating: 0, count: 8))) }
        let open = settings([0x04, 0, 0, 0xFF, 0, 0x05, 0, 0])
        #expect(open.password == "None" && !open.isLocked && !open.countsScans && open.mirror == nil)
        let closed = settings([0xC4, 0, 0x0C, 0x04, 0xD3, 0x05, 0, 0])
        #expect(closed.password == "Needed to read or change from page 4, locks for good after 3 wrong tries")
        #expect(closed.isLocked && closed.countsScans && closed.mirror == "Its serial number and scan counter")
    }

    @Test
    func namesChips() {
        #expect(ChipNames.type2(version: Data([0, 4, 4, 2, 1, 0, 0x11, 3])) == "NTAG215")
        #expect(ChipNames.type5(serial: Data([0xE0, 4, 1, 0x10, 0, 0, 0, 0])) == "ICODE SLIX")
        #expect(ChipNames.type5(serial: Data([0xE0, 4, 1, 0x08, 0, 0, 0, 0])) == "ICODE SLIX2")
        // Same size as an NTAG213, but its settings are somewhere else, so it must never be taken for one.
        let dna = Data([0, 4, 4, 2, 4, 0, 0x0F, 3])
        #expect(ChipFamily(version: dna) == nil && ChipNames.type2(version: dna) == "NTAG223 DNA")
        #expect(ChipNames.type4(version: Data([4, 1, 1, 0x33, 0, 0x1A, 5])) == "MIFARE DESFire EV3")
    }
}

/// Real chips' serial numbers and signatures, published with the open source Proxmark tools.
@Suite("Chip Signature Tests")
struct ChipSignatureTests {
    @Test(arguments: [
        ("04C1285A373080", "CEA2EB0B3C95D0844A95B824A7553703B3702378033BF0987899DB70151A19E7", ChipSignature.Key.ultralightEV1),
        ("04C2285A373080", "A561506723D422D29ED9F93E60D20B9ED1E05CC1BF81DA19FE500CA0B81CC0ED", .ultralightEV1),
        ("04E10CDA993C80", "8B76052EE42F5567BEB53238B3E3F9950707C0DCC956B5C5EFCFDB709B2D82B3", .ntag21x),
        ("04DB0BDA993C80", "6048EFD9417CD10F6B7F1818D471A7FE5B46868D2EABDC6307A1E0AAE139D8D0", .ntag21x)
    ])
    func knowsGenuineChips(serial: String, signature: String, key: ChipSignature.Key) throws {
        let serial = try #require(Data(hexText: serial)), signature = try #require(Data(hexText: signature))
        #expect(ChipSignature.isGenuine(serial: serial, signature: signature, key: key))
        var copy = serial
        copy[6] ^= 1
        #expect(!ChipSignature.isGenuine(serial: copy, signature: signature, key: key))
        #expect(!ChipSignature.isGenuine(serial: serial, signature: signature, key: key == .ntag21x ? .ultralightEV1 : .ntag21x))
    }
}

@Suite("Tag Changer Tests")
struct TagChangerTests {
    private final class Sticker {
        var chip: SimulatedNTAG213
        init(_ chip: SimulatedNTAG213 = .init()) { self.chip = chip }
        var changer: TagChanger { TagChanger { try self.chip.send($0) } }
        func canWrite() -> Bool { (try? chip.send(Data([0xA2, 0x05, 1, 2, 3, 4]))) != nil }
    }

    private let password = TagPassword("blue door")!

    @Test
    func aPasswordStopsChangesButNotReading() async throws {
        let sticker = Sticker()
        try await sticker.changer.addPassword(password)
        sticker.chip.leaveField()
        #expect(!sticker.canWrite())
        #expect(try sticker.chip.send(Data([0x30, 0x04])).count == 16)
        #expect(await sticker.changer.isPasswordProtected())
        await #expect(throws: NFCProblem.passwordProtected) { try await sticker.changer.countScans(true) }

        // However many wrong tries there are, the right one still works.
        for _ in 0..<20 {
            await #expect(throws: NFCProblem.wrongPassword) { try await sticker.changer.removePassword(TagPassword("no")!) }
        }
        try await sticker.changer.removePassword(password)
        sticker.chip.leaveField()
        #expect(sticker.canWrite())
        #expect(sticker.chip.pages[0x2B] == [0xFF, 0xFF, 0xFF, 0xFF])
    }

    /// Wherever the phone moves away, the tag is either open or opens with the password the person chose.
    @Test(arguments: 0...4)
    func movingAwayNeverLosesTheTag(writes: Int) async throws {
        let adding = Sticker()
        adding.chip.writesLeft = writes
        try? await adding.changer.addPassword(password)
        adding.chip.leaveField()
        adding.chip.writesLeft = .max
        if !adding.canWrite() { try await adding.changer.removePassword(password) }
        #expect(adding.canWrite())

        let removing = Sticker()
        try await removing.changer.addPassword(password)
        removing.chip.leaveField()
        removing.chip.writesLeft = writes
        try? await removing.changer.removePassword(password)
        removing.chip.leaveField()
        removing.chip.writesLeft = .max
        if !removing.canWrite() { try await removing.changer.removePassword(password) }
        #expect(removing.canWrite())
    }

    @Test
    func leavesLockedSettingsAlone() async {
        let sticker = Sticker()
        sticker.chip.pages[0x2A][0] = 0x40
        let before = sticker.chip.pages
        await #expect(throws: NFCProblem.settingsLocked) { try await sticker.changer.addPassword(password) }
        #expect(sticker.chip.pages == before)
    }

    @Test
    func countsScansWithoutTouchingTheRest() async throws {
        let sticker = Sticker()
        let before = sticker.chip.pages
        try await sticker.changer.countScans(true)
        #expect(sticker.chip.pages[0x2A] == [0x10, 0x05, 0, 0])
        try await sticker.changer.countScans(false)
        #expect(sticker.chip.pages == before)
    }

    @Test
    func setsUpOnlyANewChip() async throws {
        let new = Sticker(.init(isSetUp: false))
        try await new.changer.setUp()
        #expect(new.chip.pages[3] == [0xE1, 0x10, 0x12, 0x00])
        let used = Sticker()
        await #expect(throws: NFCProblem.tagNotSupported) { try await used.changer.setUp() }
        // 28 blocks of 4 bytes, as on an ICODE SLIX.
        #expect(TagSetUp.description(blocks: 28) == Data([0xE1, 0x40, 0x0E, 0x00]))
        #expect(TagSetUp.description(blocks: 2048) == nil)
    }

    @Test
    func reportsWhatTheChipSays() async throws {
        let sticker = Sticker()
        try await sticker.changer.countScans(true)
        try await sticker.changer.addPassword(password)
        sticker.chip.leaveField()
        var found = TagInspector.Findings(chip: "")
        await TagInspector.type2(serial: SimulatedNTAG213.serial, in: &found, reconnect: {}) { try sticker.chip.send($0) }
        #expect(found.chip == "NTAG213" && found.password == .set(tries: nil) && found.countsScans == true && !found.needsSetUp)
        #expect(found.facts.contains(.init(title: "Genuine chip", value: "Yes, NXP’s signature matches")))
        #expect(found.facts.contains(.init(title: "Times scanned", value: "7")))
    }
}

@Suite("Raw Command Tests")
struct RawCommandTests {
    @Test
    func readsOneCommandOnEachLine() throws {
        #expect(try RawCommand.parse("60\n\n 30:04 \n", kind: .type2) == [Data([0x60]), Data([0x30, 0x04])])
        #expect(throws: RawCommand.Mistake.line(2)) { try RawCommand.parse("60\n3G", kind: .type2) }
        #expect(throws: RawCommand.Mistake.empty) { try RawCommand.parse(" ", kind: .type2) }
        for kind in RawCommand.Kind.allCases {
            for sample in kind.samples {
                let command = try #require(try RawCommand.parse(sample.command, kind: kind).first)
                #expect(kind.onlyReads(command), "\(sample.title)")
            }
        }
    }

    @Test
    func warnsBeforeAnythingThatCouldChangeATag() {
        #expect(!RawCommand.Kind.type2.onlyReads(Data([0xA2, 0x02, 0, 0, 0xFF, 0xFF])))
        #expect(!RawCommand.Kind.type2.onlyReads(Data([0x1B, 0, 0, 0, 0])))
        #expect(!RawCommand.Kind.type5.onlyReads(Data([0x02, 0x22, 0x00])))
        #expect(!RawCommand.Kind.smartCard.onlyReads(Data([0x00, 0xD6, 0, 0, 0])))
    }

    @Test
    func stopsAtTheFirstRefusal() async {
        var chip = SimulatedNTAG213()
        let answers = await RawCommand.run([Data([0x60]), Data([0x99]), Data([0x60])]) { try chip.send($0) }
        #expect(answers.count == 2 && answers[0].answer == "00 04 04 02 01 00 0F 03")
    }
}

@MainActor
@Suite("Tag Tools Tests")
struct TagToolsTests {
    private let soup = TagReport(
        chip: "NTAG213", maker: "NXP", serial: "04:01", used: 20, capacity: 137, isWritable: true,
        records: ["Text: Soup"], message: Data([1]), title: "Soup"
    )

    private func makeStore(_ report: TagReport, _ change: (inout DependencyValues) -> Void = { _ in }) -> TestStoreOf<TagToolsFeature> {
        let store = TestStore(initialState: TagToolsFeature.State()) { TagToolsFeature() } withDependencies: {
            $0.nfcSession.inspect = { report }
            $0.speechClient = SpeechClient(speak: { _, _ in }, stop: {}, isVoiceOverRunning: { false })
            $0.date.now = .now
            change(&$0)
        }
        store.exhaustivity = .off
        return store
    }

    @Test
    func locksOnlyTheTagThatWasRead() async {
        let locked = LockIsolated<[String]>([])
        let store = makeStore(soup) { $0.nfcSession.lock = { serial in locked.withValue { $0.append(serial) } } }
        await store.send(.toolTapped(.lock))
        await store.receive(\.inspected)
        #expect(store.state.confirm != nil)
        #expect(locked.value.isEmpty)
        await store.send(.confirm(.presented(.lock(serial: "04:01"))))
        await store.receive(\.finished) { $0.outcome = "The tag is locked." }
        #expect(locked.value == ["04:01"])
    }

    @Test
    func blankLockedAndForeignTagsAreLeftAlone() async {
        var blank = soup, locked = soup, card = soup
        blank.message = nil
        locked.isWritable = false
        card.holdsRecords = false
        for (report, problem) in [(blank, NFCProblem.blank), (locked, .readOnly), (card, .tagNotSupported)] {
            let store = makeStore(report)
            await store.send(.toolTapped(.erase))
            await store.receive(\.failed) { $0.problem = problem }
            #expect(store.state.confirm == nil)
        }
    }

    @Test
    func copyAsksBeforeReplacing() async {
        let store = makeStore(soup) {
            $0.nfcSession.copy = { _, replacing in if !replacing { throw NFCProblem.occupied("Salt") } }
        }
        await store.send(.toolTapped(.copy))
        await store.receive(\.inspected)
        await store.send(.writeCopyTapped(replacing: false))
        await store.receive(\.failed) { $0.problem = .occupied("Salt") }
        #expect(store.state.copy == soup)
        await store.send(.writeCopyTapped(replacing: true))
        await store.receive(\.finished) { $0.copy = nil }
    }
}

@MainActor
@Suite("Advanced Tools Tests")
struct AdvancedToolsTests {
    private var soup: TagReport {
        TagReport(chip: "NTAG213", serial: "04:01", used: 20, capacity: 137, isWritable: true,
                  records: [], message: Data([1]), title: "Soup", password: .none, countsScans: false)
    }

    private func makeStore(_ report: TagReport, change: @escaping @Sendable (TagChange, String) throws -> Void = { _, _ in })
        -> TestStoreOf<AdvancedToolsFeature> {
        let store = TestStore(initialState: AdvancedToolsFeature.State()) { AdvancedToolsFeature() } withDependencies: {
            $0.nfcSession.inspect = { report }
            $0.nfcSession.change = { try change($0, $1) }
            $0.nfcSession.run = { commands, _ in commands.enumerated().map { .init(id: $0, command: $1.hex, answer: "") } }
            $0.speechClient = SpeechClient(speak: { _, _ in }, stop: {}, isVoiceOverRunning: { false })
            $0.date.now = .now
        }
        store.exhaustivity = .off
        return store
    }

    @Test
    func addsAPasswordOnlyAfterTheWarning() async throws {
        let changes = LockIsolated<[TagChange]>([])
        let store = makeStore(soup) { change, _ in changes.withValue { $0.append(change) } }
        await store.send(.toolTapped(.addPassword))
        await store.receive(\.inspected)
        await store.send(.binding(.set(\.password, "blue door")))
        await store.send(.passwordEntered)
        #expect(store.state.confirm != nil && changes.value.isEmpty)
        await store.send(.confirm(.presented(.addPassword(serial: "04:01"))))
        await store.receive(\.finished)
        #expect(changes.value == [.addPassword(try #require(TagPassword("blue door")))])
        #expect(store.state.password.isEmpty && store.state.asking == nil)
    }

    @Test
    func aWrongPasswordCanBeTypedAgain() async {
        var closed = soup
        closed.password = .set(tries: nil)
        let store = makeStore(closed) { _, _ in throw NFCProblem.wrongPassword }
        await store.send(.toolTapped(.removePassword))
        await store.receive(\.inspected)
        await store.send(.binding(.set(\.password, "blue dor")))
        await store.send(.passwordEntered)
        await store.receive(\.failed) { $0.problem = .wrongPassword }
        #expect(store.state.password == "blue dor" && store.state.asking != nil)
    }

    @Test
    func refusesTagsItCannotChangeSafely() async {
        var closed = soup, unknown = soup, locked = soup
        closed.password = .set(tries: nil)
        unknown.password = .notAvailable
        locked.isWritable = false
        for (report, problem) in [(closed, NFCProblem.passwordProtected), (unknown, .tagNotSupported), (locked, .readOnly)] {
            let store = makeStore(report)
            await store.send(.toolTapped(.addPassword))
            await store.receive(\.failed) { $0.problem = problem }
            #expect(store.state.asking == nil)
        }
    }

    @Test
    func rawCommandsThatWriteAskFirst() async {
        let store = makeStore(soup)
        await store.send(.commands(.binding(.set(\.text, "60\nA2 04 00 00 00 00"))))
        await store.send(.commands(.runTapped))
        #expect(store.state.commands.confirm != nil && !store.state.commands.isWorking)
        await store.send(.commands(.confirm(.dismiss)))
        await store.send(.commands(.binding(.set(\.text, "60"))))
        await store.send(.commands(.runTapped))
        await store.receive(\.commands.answered)
        #expect(store.state.commands.answers.count == 1)
    }
}

@Suite("Backup Tests")
struct BackupTests {
    @Test
    func bringsBackOnlyWhatIsMissing() async throws {
        let old = try Database(url: .temporaryDirectory.appending(path: "\(UUID().uuidString).store"))
        let new = try Database(url: .temporaryDirectory.appending(path: "\(UUID().uuidString).store"))
        let tea = Tag(name: "Tea"), salt = Tag(name: "Salt", useBy: CalendarDay(year: 2027, month: 3, day: 4))
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        for tag in [tea, salt] { try await old.save(tag) }
        try await old.save(HistoryEntry(tag: salt, readAt: day))

        let backup = try await withDependencies {
            $0.database = DatabaseClient(old)
            $0.recording.data = { $0 == salt.id ? Data([7]) : nil }
        } operation: { try await Backup.make() }
        let file = try JSONEncoder().encode(backup)

        var renamed = tea
        renamed.name = "Green tea"
        try await new.save(renamed)
        let recordings = LockIsolated<[UUID: Data]>([:])
        let count = try await withDependencies {
            $0.database = DatabaseClient(new)
            $0.recording.restore = { id, data in recordings.withValue { $0[id] = data } }
        } operation: { try await JSONDecoder().decode(Backup.self, from: file).restore() }

        #expect(count == 1)
        #expect(Set(try await new.getTags().map(\.name)) == ["Green tea", "Salt"])
        #expect(try await new.getHistory(for: salt).map(\.readAt) == [day])
        #expect(recordings.value == [salt.id: Data([7])])
    }
}
