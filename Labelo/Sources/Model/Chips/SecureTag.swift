import CryptoKit
import Foundation

/// NTAG 424 DNA. A tag that signs every scan, so a copied link can be told from the real one.
struct SecureTag {
    static let factoryKey = Data(count: 16)
    /// The key that may change the settings, and the key that signs the link.
    static let ownerKey: UInt8 = 0, linkKey: UInt8 = 1

    let send: @Sendable (Data) async throws -> Data

    // MARK: Signing in

    /// A signed-in conversation. Each command is numbered and signed.
    struct Session {
        let encryption: Data, signing: Data, id: Data
        var counter = 0

        init(encryption: Data, signing: Data, id: Data) {
            (self.encryption, self.signing, self.id) = (encryption, signing, id)
        }

        init(key: Data, ours: Data, theirs: Data, id: Data) {
            let mix = ours.prefix(2) + (ours.at(2, 6)! ^ theirs.at(0, 6)!) + theirs.dropFirst(6) + ours.dropFirst(8)
            encryption = BlockCipher.cmac(Data([0xA5, 0x5A, 0, 1, 0, 0x80]) + mix, key: key)
            signing = BlockCipher.cmac(Data([0x5A, 0xA5, 0, 1, 0, 0x80]) + mix, key: key)
            self.id = id
        }

        func signature(_ code: UInt8, _ body: Data) -> Data {
            BlockCipher.shortMAC(Data([code]) + counter.lowFirst(2) + id + body, key: signing)
        }

        func sealed(_ command: UInt8, header: Data, _ secret: Data) -> Data {
            let start = BlockCipher.encrypt(Data([0xA5, 0x5A]) + id + counter.lowFirst(2) + Data(count: 8), key: encryption)
            let hidden = BlockCipher.encrypt(BlockCipher.pad(secret), key: encryption, iv: start)
            return header + hidden + signature(command, header + hidden)
        }

        /// Checks the chip's own signature on its answer.
        func isGenuine(_ body: Data, _ mark: Data) -> Bool { signature(0, body) == mark }
    }

    func choose() async throws { try await command(Data(hexText: "00A4040C07D276000085010100")!) }

    func signIn(_ number: UInt8, _ key: Data, ours: Data = .random(16)) async throws -> Session {
        let first = try await command(Data([0x90, 0x71, 0, 0, 2, number, 0, 0]))
        guard first.count == 16 else { throw NFCProblem.tagNotSupported }
        let theirs = BlockCipher.decrypt(first, key: key)
        let answer = BlockCipher.encrypt(ours + theirs.dropFirst() + theirs.prefix(1), key: key)
        let reply: Data
        do { reply = try await command(Data([0x90, 0xAF, 0, 0, 0x20]) + answer + Data([0])) } catch is CardRefused { throw Self.wrongKey }
        let plain = BlockCipher.decrypt(reply, key: key)
        guard plain.count == 32, plain.at(4, 16) == ours.dropFirst() + ours.prefix(1) else { throw Self.wrongKey }
        return Session(key: key, ours: ours, theirs: theirs, id: plain.prefix(4))
    }

    /// Finds out which of the keys the chip has. Each wrong try makes the next one a little slower, so there are only two.
    func key(_ number: UInt8, from keys: [Data?]) async throws -> Data {
        for key in keys.compactMap({ $0 }) {
            try await choose()
            do {
                _ = try await signIn(number, key)
                return key
            } catch let error as NFCProblem where error == Self.wrongKey { continue }
        }
        throw NFCProblem.other(title: "This iPhone doesn’t have the tag’s keys", advice: "Only the iPhone that set it up can change it.")
    }

    static let wrongKey = NFCProblem.other(
        title: "That key didn’t work", advice: "Check the key, then try again. After many wrong tries the chip makes you wait longer each time."
    )

    // MARK: What it can do

    /// The link as it goes on the chip, and where the chip fills in its own values.
    struct Template: Equatable {
        let file: Data
        let identityAt: Int
        let signatureAt: Int

        /// Nil when it isn't a web link or is too long for the chip.
        init?(_ link: String) {
            guard link.lowercased().hasPrefix("https://"), URL(string: link) != nil, !link.contains("#") else { return nil }
            let join = link.contains("?") ? "&" : "?"
            let start = String(link.dropFirst(8)) + join + "e="
            let text = start + String(repeating: "0", count: 32) + "&c=" + String(repeating: "0", count: 16)
            let body = Data([0x04]) + Data(text.utf8)
            guard body.count <= 240 else { return nil }
            let record = Data([0xD1, 0x01, UInt8(body.count), 0x55]) + body
            file = Data([0, UInt8(record.count)]) + record
            identityAt = 7 + start.utf8.count
            signatureAt = identityAt + 32 + 3
        }

        /// Settings: open to read, changed only with the owner's key, and signed with the link key.
        var settings: Data {
            Data([0x40, 0x00, 0xE0, 0xC1, 0xFE, SecureTag.linkKey << 4 | SecureTag.linkKey])
                + identityAt.lowFirst(3) + signatureAt.lowFirst(3) + signatureAt.lowFirst(3)
        }
    }

    /// Writes a link that changes with every scan. The keys are changed last, so stopping part way leaves the old ones working.
    func setUp(_ template: Template, owner: Data, newOwner: Data, link: Data, newLink: Data) async throws {
        try await choose()
        var session = try await signIn(Self.ownerKey, owner)
        try await write(template.file, &session)
        try await secret(0x5F, header: Data([2]), template.settings, &session)
        if newLink != link { try await change(Self.linkKey, from: link, to: newLink, &session) }
        if newOwner != owner { try await change(Self.ownerKey, from: owner, to: newOwner, &session) }
    }

    /// Makes it an ordinary tag again, open to everyone, with its factory keys.
    func reset(owner: Data, link: Data) async throws {
        try await choose()
        var session = try await signIn(Self.ownerKey, owner)
        try await secret(0x5F, header: Data([2]), Data([0x00, 0xE0, 0xEE]), &session)
        try await write(Data(count: 2), &session)
        if link != Self.factoryKey { try await change(Self.linkKey, from: link, to: Self.factoryKey, &session) }
        if owner != Self.factoryKey { try await change(Self.ownerKey, from: owner, to: Self.factoryKey, &session) }
    }

    private func write(_ file: Data, _ session: inout Session) async throws {
        var start = 0
        for part in file.chunks(of: 128) {
            let header = Data([2]) + start.lowFirst(3) + part.count.lowFirst(3)
            _ = try await command(Data([0x90, 0x8D, 0, 0, UInt8(header.count + part.count)]) + header + part + Data([0]))
            session.counter += 1
            start += part.count
        }
    }

    static func newKeyMessage(_ number: UInt8, from old: Data, to new: Data) -> Data {
        let version = Data([1])
        return number == ownerKey ? new + version : (new ^ old) + version + BlockCipher.crc(new)
    }

    private func change(_ number: UInt8, from old: Data, to new: Data, _ session: inout Session) async throws {
        try await secret(0xC4, header: Data([number]), Self.newKeyMessage(number, from: old, to: new), &session)
    }

    private func secret(_ code: UInt8, header: Data, _ data: Data, _ session: inout Session) async throws {
        let body = session.sealed(code, header: header, data)
        let answer = try await command(Data([0x90, code, 0, 0, UInt8(body.count)]) + body + Data([0]))
        session.counter += 1
        // Changing the key in use ends the conversation, so that answer has no signature.
        guard answer.isEmpty || session.isGenuine(Data(), answer) else { throw NFCProblem.writeNotConfirmed }
    }

    struct Details: Equatable, Sendable {
        var signature: Data?
        var signsLink: Bool?
        var scans: Int?
    }

    /// Everything it says without a key.
    func details() async throws -> Details {
        try await choose()
        var found = Details()
        found.signature = try? await command(Data([0x90, 0x3C, 0, 0, 1, 0, 0]))
        if let settings = try? await command(Data([0x90, 0xF5, 0, 0, 1, 2, 0])), settings.count > 1 {
            found.signsLink = [UInt8](settings)[1] & 0x40 != 0
        }
        if found.signsLink == true, let count = try? await command(Data([0x90, 0xF6, 0, 0, 1, 2, 0])) {
            found.scans = count.at(0, 3)?.number(lowFirst: true)
        }
        return found
    }

    @discardableResult
    private func command(_ apdu: Data) async throws -> Data {
        let answer = try await send(apdu)
        guard answer.count >= 2 else { throw NFCProblem.movedAway }
        let code = UInt16(answer.suffix(2).number())
        guard [0x9000, 0x9100, 0x91AF].contains(code) else {
            if [0x919D, 0x91AE].contains(code) { throw Self.wrongKey }
            throw CardRefused(code: code)
        }
        return Data(answer.dropLast(2))
    }

    // MARK: Checking a scan

    struct Scan: Equatable { let serial: String; let count: Int }

    /// Reads a link the chip filled in. Nil when the key is wrong or somebody made the link up.
    static func check(_ link: URL, key: Data) -> Scan? {
        let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ names: [String]) -> Data? {
            items.first { names.contains($0.name.lowercased()) }?.value.flatMap(Data.init(hexText:))
        }
        guard let hidden = value(["e", "picc_data", "enc", "p"]), hidden.count == 16,
              let mark = value(["c", "cmac", "m", "s"]), mark.count == 8 else { return nil }
        let plain = BlockCipher.decrypt(hidden, key: key)
        guard plain.first == 0xC7, let serial = plain.at(1, 7), let count = plain.at(8, 3) else { return nil }
        let session = BlockCipher.cmac(Data([0x3C, 0xC3, 0, 1, 0, 0x80]) + serial + count, key: key)
        guard BlockCipher.shortMAC(Data(), key: session) == mark else { return nil }
        return Scan(serial: serial.hex.replacingOccurrences(of: " ", with: ":"), count: count.number(lowFirst: true))
    }
}
