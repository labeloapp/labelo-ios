import CoreNFC
import CryptoKit
import Foundation

/// Sends one command to a tag and returns its answer. A test can stand in for the tag.
typealias SendToTag = (_ command: Data) async throws -> Data

/// The four bytes a chip keeps as its password, made from whatever words the person chose.
struct TagPassword: Equatable, Sendable {
    let code: Data
    /// What the chip answers when the password is right.
    let answer: Data

    /// Eight digits from 0 to F are used as they are, so passwords from other apps work too.
    init?(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        if let exact = Data(hexText: words), exact.count == 4 {
            code = exact
        } else {
            code = Data(SHA256.hash(data: Data(words.utf8)).prefix(4))
        }
        answer = Data(SHA256.hash(data: code).prefix(2))
    }
}

/// A Type 2 chip whose settings are known from its data sheet. Any other chip is never changed this way.
struct ChipFamily: Equatable, Sendable {
    let name: String
    /// The first of four settings pages: link and password start, access, password, answer.
    let settings: UInt8
    /// The size written on the chip when it is set up for labels, in eights of bytes.
    let size: UInt8
    let countsScans: Bool
    let key: ChipSignature.Key

    /// Matches the whole version answer, because newer chips with similar numbers keep their settings elsewhere.
    init?(version: Data) {
        let bytes = [UInt8](version)
        guard bytes.count == 8, bytes[0] == 0, bytes[1] == 0x04, [1, 2].contains(bytes[3]),
              bytes[4] == 1, bytes[5] == 0, bytes[7] == 0x03 else { return nil }
        switch (bytes[2], bytes[6]) {
        case (0x04, 0x0B): self.init("NTAG210", 0x10, 0x06)
        case (0x04, 0x0E): self.init("NTAG212", 0x25, 0x10)
        case (0x04, 0x0F): self.init("NTAG213", 0x29, 0x12, countsScans: true)
        case (0x04, 0x11): self.init("NTAG215", 0x83, 0x3E, countsScans: true)
        case (0x04, 0x13): self.init("NTAG216", 0xE3, 0x6D, countsScans: true)
        case (0x03, 0x0B): self.init("MIFARE Ultralight EV1", 0x10, 0x06, key: .ultralightEV1)
        case (0x03, 0x0E): self.init("MIFARE Ultralight EV1", 0x25, 0x10, key: .ultralightEV1)
        default: return nil
        }
    }

    private init(_ name: String, _ settings: UInt8, _ size: UInt8, countsScans: Bool = false, key: ChipSignature.Key = .ntag21x) {
        (self.name, self.settings, self.size, self.countsScans, self.key) = (name, settings, size, countsScans, key)
    }

    static func ask(_ send: SendToTag) async -> ChipFamily? {
        (try? await send(Data([0x60]))).flatMap(ChipFamily.init(version:))
    }
}

/// Changes a chip's own settings. Every order below leaves the tag usable if the phone moves away part way.
struct TagChanger {
    let send: SendToTag

    /// Stops changes without the password. Reading stays open, and wrong tries never lock the tag for good.
    func addPassword(_ password: TagPassword) async throws {
        let (chip, now) = try await openSettings()
        try await write(chip.settings + 2, password.code)
        try await write(chip.settings + 3, password.answer + Data([0, 0]))
        // Prove the chip knows the password before anything depends on it.
        guard try await unlock(password) == password.answer else { throw NFCProblem.writeNotConfirmed }
        try await write(chip.settings + 1, Data([now[4] & 0x78, now[5], now[6], now[7]]))
        try await write(chip.settings, Data([now[0], now[1], now[2], 0x04]))
        let after = try await read(chip.settings)
        guard after[3] == 0x04, after[4] & 0x87 == 0 else { throw NFCProblem.writeNotConfirmed }
    }

    func removePassword(_ password: TagPassword) async throws {
        guard let chip = await ChipFamily.ask(send) else { throw NFCProblem.tagNotSupported }
        _ = try await unlock(password)
        let now = try await read(chip.settings)
        guard now[4] & 0x40 == 0 else { throw NFCProblem.settingsLocked }
        // Opening the tag comes first. The rest only tidies up.
        try await write(chip.settings, Data([now[0], now[1], now[2], 0xFF]))
        try await write(chip.settings + 1, Data([now[4] & 0x78, now[5], now[6], now[7]]))
        try await write(chip.settings + 2, Data(repeating: 0xFF, count: 4))
        try await write(chip.settings + 3, Data(count: 4))
        guard try await read(chip.settings)[3] == 0xFF else { throw NFCProblem.writeNotConfirmed }
    }

    func countScans(_ on: Bool) async throws {
        let (chip, now) = try await openSettings()
        guard chip.countsScans else { throw NFCProblem.tagNotSupported }
        let access = on ? now[4] | 0x10 : now[4] & ~0x10
        try await write(chip.settings + 1, Data([access, now[5], now[6], now[7]]))
        guard try await read(chip.settings)[4] == access else { throw NFCProblem.writeNotConfirmed }
    }

    /// Sixteen digits the chip fills in, with an x between the serial number and the counter.
    static let stamp = "00000000000000x000000"

    /// Has the chip put its serial number and scan counter into its own link, where the stamp is.
    func stampLink() async throws {
        let (chip, now) = try await openSettings()
        guard chip.countsScans else { throw NFCProblem.tagNotSupported }
        var memory = Data()
        // The stamp is always near the start, because the link is the only thing written.
        for page in stride(from: UInt8(4), to: min(chip.settings - 4, 0x7C), by: 4) { memory += try await read(page) }
        guard let place = memory.firstRange(of: Data(Self.stamp.utf8))?.lowerBound else { throw NFCProblem.writeNotConfirmed }
        let access = now[4] | 0x10
        try await write(chip.settings + 1, Data([access, now[5], now[6], now[7]]))
        let style = 0xC0 | UInt8(place % 4) << 4 | now[0] & 0x0F
        try await write(chip.settings, Data([style, now[1], UInt8(4 + place / 4), now[3]]))
        guard try await read(chip.settings).prefix(3) == [style, now[1], UInt8(4 + place / 4)] else { throw NFCProblem.writeNotConfirmed }
    }

    /// Has to happen before anything else is written, or the chip would type over it.
    func stopStamping() async throws {
        let (chip, now) = try await openSettings()
        guard chip.key == .ntag21x else { throw NFCProblem.tagNotSupported }
        try await write(chip.settings, Data([now[0] & 0x0F, now[1], 0, now[3]]))
        guard try await read(chip.settings)[2] == 0 else { throw NFCProblem.writeNotConfirmed }
    }

    /// Gets a chip from the factory ready to hold a label. The size can only be written once.
    func setUp() async throws {
        let first = try await read(0)
        guard let chip = await ChipFamily.ask(send) else { throw NFCProblem.tagNotSupported }
        guard first[10] == 0, first[11] == 0 else { throw NFCProblem.readOnly }
        guard first[12..<16].allSatisfy({ $0 == 0 }) else { throw NFCProblem.tagNotSupported }
        guard try await read(chip.settings)[3] > chip.settings + 3 else { throw NFCProblem.passwordProtected }
        try await write(4, Data([0x03, 0x00, 0xFE, 0x00]))
        try await write(3, Data([0xE1, 0x10, chip.size, 0x00]))
        guard try await read(3).prefix(4) == [0xE1, 0x10, chip.size, 0x00] else { throw NFCProblem.writeNotConfirmed }
    }

    /// Whether the chip refuses changes without a password. Used to explain a change that failed.
    func isPasswordProtected() async -> Bool {
        guard let chip = await ChipFamily.ask(send), let now = try? await read(chip.settings) else { return false }
        return now[3] <= chip.settings + 3
    }

    private func openSettings() async throws -> (ChipFamily, [UInt8]) {
        guard let chip = await ChipFamily.ask(send) else { throw NFCProblem.tagNotSupported }
        let now = try await read(chip.settings)
        guard now[3] > chip.settings + 3 else { throw NFCProblem.passwordProtected }
        guard now[4] & 0x40 == 0 else { throw NFCProblem.settingsLocked }
        return (chip, now)
    }

    /// Four pages of four bytes.
    private func read(_ page: UInt8) async throws -> [UInt8] {
        guard let data = try? await send(Data([0x30, page])), data.count == 16 else { throw NFCProblem.movedAway }
        return [UInt8](data)
    }

    private func write(_ page: UInt8, _ data: Data) async throws {
        guard let answer = try? await send(Data([0xA2, page]) + data) else { throw NFCProblem.movedAway }
        // Four bits: ten means yes, anything else is a refusal.
        if let first = answer.first, first & 0x0F != 0x0A { throw NFCProblem.writeNotConfirmed }
    }

    private func unlock(_ password: TagPassword) async throws -> Data {
        guard let answer = try? await send(Data([0x1B]) + password.code), answer.count == 2 else { throw NFCProblem.wrongPassword }
        return answer
    }
}

/// Commands a person types themselves, for the kinds of chips that take them.
enum RawCommand {
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case type2, smartCard, type5

        var id: Self { self }

        var title: String {
            switch self {
            case .type2: "NTAG and MIFARE Ultralight"
            case .smartCard: "Smart cards (Type 4)"
            case .type5: "ICODE and ST25 (Type 5)"
            }
        }

        var help: String {
            switch self {
            case .type2: "The command byte, then its data. The iPhone adds the checksum."
            case .smartCard: "A whole APDU, such as 00 A4 04 00 and so on."
            case .type5: "A flags byte, the command byte, then its data. Leave out the serial number."
            }
        }

        /// Ready-made commands that only read.
        var samples: [(title: String, command: String)] {
            switch self {
            case .type2: [
                ("Chip version", "60"), ("First four pages", "30 00"), ("Pages 4 to 7", "30 04"),
                ("Maker’s signature", "3C 00"), ("Scan counter", "39 02")
            ]
            case .smartCard: [
                ("Choose the label file", "00 A4 04 00 07 D2 76 00 00 85 01 01 00"),
                ("Choose its description", "00 A4 00 0C 02 E1 03"), ("Read the description", "00 B0 00 00 0F"),
                ("DESFire version", "90 60 00 00 00")
            ]
            case .type5: [("Chip details", "02 2B"), ("Block 0", "02 20 00"), ("Blocks 0 to 3", "02 23 00 03")]
            }
        }

        /// Only commands known never to change a chip. Everything else gets a warning first.
        func onlyReads(_ command: Data) -> Bool {
            let bytes = [UInt8](command)
            switch self {
            // A password try is not here: too many wrong ones can lock a tag for good.
            case .type2: return [0x30, 0x3A, 0x39, 0x3C, 0x60].contains(bytes[0])
            case .smartCard:
                guard bytes.count >= 4 else { return false }
                return bytes[0] == 0x00 && [0xA4, 0xB0].contains(bytes[1]) || bytes[0] == 0x90 && bytes[1] == 0x60
            case .type5: return bytes.count >= 2 && [0x20, 0x23, 0x2B, 0x2C].contains(bytes[1])
            }
        }
    }

    struct Answer: Equatable, Identifiable, Sendable {
        let id: Int
        let command: String
        let answer: String
    }

    enum Mistake: Error, Equatable { case empty, line(Int), tooMany }

    /// One command on each line.
    static func parse(_ text: String, kind: Kind) throws(Mistake) -> [Data] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            .filter { !$0.allSatisfy(\.isWhitespace) }
        guard !lines.isEmpty else { throw .empty }
        guard lines.count <= 20 else { throw .tooMany }
        var commands: [Data] = []
        for (index, line) in lines.enumerated() {
            guard let command = Data(hexText: String(line)),
                  command.count >= (kind == .type2 ? 1 : kind == .type5 ? 2 : 4),
                  kind != .smartCard || NFCISO7816APDU(data: command) != nil else { throw .line(index + 1) }
            commands.append(command)
        }
        return commands
    }

    /// Runs them in order and stops at the first one the tag doesn't answer.
    static func run(_ commands: [Data], send: SendToTag) async -> [Answer] {
        var answers: [Answer] = []
        for (index, command) in commands.enumerated() {
            do {
                let data = try await send(command)
                answers.append(.init(id: index, command: command.hex, answer: data.isEmpty ? "Done, nothing sent back" : data.hex))
            } catch {
                let left = commands.count - index - 1
                answers.append(.init(
                    id: index, command: command.hex,
                    answer: "No answer. The tag refused it or moved away." + (left > 0 ? " The \(left) after it didn’t run." : "")
                ))
                break
            }
        }
        return answers
    }

    static func link(to tag: NFCTag, kind: Kind) throws -> SendToTag {
        switch (kind, tag) {
        case (.type2, .miFare(let tag)):
            return { try await tag.sendMiFareCommand(commandPacket: $0) }
        case (.smartCard, .miFare(let tag)):
            return { command in
                guard let apdu = NFCISO7816APDU(data: command) else { throw NFCProblem.tagNotSupported }
                let (data, first, second) = try await tag.sendMiFareISO7816Command(apdu)
                return data + Data([first, second])
            }
        case (.smartCard, .iso7816(let tag)):
            return { command in
                guard let apdu = NFCISO7816APDU(data: command) else { throw NFCProblem.tagNotSupported }
                let (data, first, second) = try await tag.sendCommand(apdu: apdu)
                return data + Data([first, second])
            }
        case (.type5, .iso15693(let tag)):
            return { command in
                let bytes = [UInt8](command)
                let (flags, data) = try await tag.sendRequest(
                    requestFlags: Int(bytes[0]), commandCode: Int(bytes[1]), data: Data(bytes.dropFirst(2))
                )
                return Data([flags.rawValue]) + (data ?? Data())
            }
        default: throw NFCProblem.tagNotSupported
        }
    }
}
