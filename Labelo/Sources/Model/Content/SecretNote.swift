import CommonCrypto
import CryptoKit
import Foundation

/// Words that only someone with the password can read. The tag holds nothing but the scrambled version.
///
/// Version 1: the byte 1, how many rounds the password goes through (4 bytes), a 16-byte salt,
/// then what AES-256-GCM makes: a 12-byte nonce, the scrambled words and a 16-byte check.
struct SecretNote: Equatable, Sendable {
    static let recordType = Data("application/vnd.labelo.secret".utf8)
    private static let rounds = 600_000
    /// A made-up tag shouldn't be able to keep the phone busy for minutes.
    private static let mostRounds = 5_000_000
    private static let headerLength = 21

    let record: Data

    init?(record: Data) {
        guard record.count >= Self.headerLength + 28, record.first == 1,
              let rounds = record.at(1, 4)?.number(), (1...Self.mostRounds).contains(rounds) else { return nil }
        self.record = record
    }

    static func lock(_ words: String, password: String) throws -> SecretNote {
        let rounds = withUnsafeBytes(of: UInt32(Self.rounds).bigEndian) { Data($0) }
        let header: Data = Data([1]) + rounds + Data.random(16)
        let box = try AES.GCM.seal(Data(words.utf8), using: key(password, header), authenticating: header)
        guard let sealed = box.combined, let note = SecretNote(record: header + sealed) else { throw CocoaError(.coderInvalidValue) }
        return note
    }

    /// Nil when the password is wrong or the tag was tampered with.
    func open(password: String) -> String? {
        let header = Data(record.prefix(Self.headerLength))
        guard let box = try? AES.GCM.SealedBox(combined: Data(record.dropFirst(Self.headerLength))),
              let words = try? AES.GCM.open(box, using: Self.key(password, header), authenticating: header) else { return nil }
        return String(data: words, encoding: .utf8)
    }

    private static func key(_ password: String, _ header: Data) -> SymmetricKey {
        // The same letters can be stored in two ways, so settle on one.
        let password = Array(password.precomposedStringWithCanonicalMapping.utf8).map { CChar(bitPattern: $0) }
        let salt = [UInt8](header.suffix(16)), rounds = UInt32(header.at(1, 4)!.number())
        var out = [UInt8](repeating: 0, count: 32)
        CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), password, password.count, salt, salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count
        )
        return SymmetricKey(data: out)
    }
}
