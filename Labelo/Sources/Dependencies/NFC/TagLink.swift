import CoreNFC
import Foundation

/// A connected tag, for tools that speak to one kind of chip themselves.
struct TagLink: Sendable {
    enum Kind: Sendable { case type2, smartCard, type5, feliCa }

    /// What came back from asking a tag what is written on it.
    struct Contents: Sendable {
        /// The exact bytes, or nil when the tag is blank.
        var message: Data?
        var capacity: Int
        var isWritable: Bool
        var result: NFCSessionClient.ReadResult
    }

    let kind: Kind
    let serial: Data
    /// Type 2 takes the command and its data. A smart card takes a whole APDU and its answer ends with two status bytes.
    let send: @Sendable (Data) async throws -> Data
    /// The application a smart card answered with, in capitals.
    var application = ""
    var systemCode = Data()
    /// Open blocks of a FeliCa service, newest first where the card keeps a history.
    var readFeliCa: @Sendable (_ service: UInt16, _ blocks: Range<Int>) async throws -> [Data] = { _, _ in throw NFCProblem.tagNotSupported }
    /// A maker's own Type 5 command.
    var custom: @Sendable (_ code: Int, _ data: Data) async throws -> Data = { _, _ in throw NFCProblem.tagNotSupported }
    var writeFamily: @Sendable (_ family: UInt8) async throws -> Void = { _ in throw NFCProblem.tagNotSupported }
    var contents: @Sendable () async throws -> Contents = { throw NFCProblem.tagNotSupported }
    /// Writes a whole message and reads it back to make sure.
    var write: @Sendable (_ message: Data) async throws -> Void = { _ in throw NFCProblem.tagNotSupported }

    var serialText: String { serial.map { String(format: "%02X", $0) }.joined(separator: ":") }

    /// Writes unless the tag is locked, too small, or already says something nobody agreed to replace.
    func write(_ message: Data, replacing: Bool) async throws {
        let now = try await contents()
        guard now.isWritable else { throw NFCProblem.readOnly }
        if !replacing, let words = now.result.summary { throw NFCProblem.occupied(words) }
        guard message.count <= now.capacity else { throw NFCProblem.tooLong(needed: message.count, capacity: now.capacity) }
        try await write(message)
    }

    /// Sends an APDU and checks the two status bytes at the end of the answer.
    func apdu(_ hex: String, _ data: Data = Data(), tail: String = "") async throws -> Data {
        let answer = try await send((Data(hexText: hex) ?? Data()) + data + (Data(hexText: tail) ?? Data()))
        guard answer.count >= 2 else { throw NFCProblem.movedAway }
        let status = answer.suffix(2)
        guard status.elementsEqual([0x90, 0x00]) || status.first == 0x91 && [0x00, 0xAF].contains(status.last) else {
            throw CardRefused(code: UInt16(status.first!) << 8 | UInt16(status.last!))
        }
        return Data(answer.dropLast(2))
    }
}

struct CardRefused: Error, Equatable { let code: UInt16 }

/// What to do after one tag in a row of them.
enum NextTag: Sendable {
    /// Says how it went and waits for another tag.
    case another(String)
    case finish(String)
}

extension TagLink {
    init(_ tag: NFCTag) throws {
        let ndef: any NFCNDEFTag
        switch tag {
        case .miFare(let tag):
            ndef = tag
            let isCard = tag.mifareFamily == .desfire || tag.mifareFamily == .plus
            self.init(kind: isCard ? .smartCard : .type2, serial: tag.identifier, send: try RawCommand.link(to: .miFare(tag), kind: isCard ? .smartCard : .type2))
        case .iso7816(let tag):
            ndef = tag
            self.init(kind: .smartCard, serial: tag.identifier, send: try RawCommand.link(to: .iso7816(tag), kind: .smartCard), application: tag.initialSelectedAID.uppercased())
        case .iso15693(let tag):
            ndef = tag
            self.init(kind: .type5, serial: tag.identifier, send: try RawCommand.link(to: .iso15693(tag), kind: .type5))
            custom = { try await tag.customCommand(requestFlags: .highDataRate, customCommandCode: $0, customRequestParameters: $1) }
            writeFamily = { try await tag.writeAFI(requestFlags: .highDataRate, afi: $0) }
        case .feliCa(let tag):
            ndef = tag
            self.init(kind: .feliCa, serial: tag.currentIDm, send: { _ in throw NFCProblem.tagNotSupported }, systemCode: tag.currentSystemCode)
            readFeliCa = { service, blocks in
                let (first, second, data) = try await tag.readWithoutEncryption(
                    serviceCodeList: [Data([UInt8(service & 0xFF), UInt8(service >> 8)])],
                    blockList: blocks.map { Data([0x80, UInt8($0)]) }
                )
                guard first == 0, second == 0 else { throw NFCProblem.tagNotSupported }
                return data
            }
        @unknown default: throw NFCProblem.tagNotSupported
        }
        contents = {
            let (status, capacity) = try await ndef.queryNDEFStatus()
            guard status != .notSupported else { throw NFCProblem.tagNotSupported }
            let message = try await Self.message(on: ndef)
            let result = message.map(TagCodec.result(from:)) ?? .empty
            return Contents(message: result == .empty ? nil : message.map(LiveNFCSession.bytes(of:)), capacity: capacity, isWritable: status == .readWrite, result: result)
        }
        write = { data in
            guard let message = NFCNDEFMessage(data: data) else { throw NFCProblem.writeNotConfirmed }
            do { try await ndef.writeNDEF(message) } catch { throw NFCProblem.movedAway }
            guard let after = try await Self.message(on: ndef), LiveNFCSession.bytes(of: after) == LiveNFCSession.bytes(of: message) else {
                throw NFCProblem.writeNotConfirmed
            }
        }
    }

    private static func message(on tag: any NFCNDEFTag) async throws -> NFCNDEFMessage? {
        do { return try await tag.readNDEF() } catch {
            if (error as? NFCReaderError)?.code == .ndefReaderSessionErrorZeroLengthMessage { return nil }
            throw NFCProblem.movedAway
        }
    }
}
