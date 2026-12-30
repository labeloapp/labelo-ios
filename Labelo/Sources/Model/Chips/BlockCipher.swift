import CommonCrypto
import Foundation

/// AES-128 the way NXP's secure chips use it. CryptoKit has neither CBC without padding nor CMAC.
enum BlockCipher {
    static func encrypt(_ data: Data, key: Data, iv: Data = Data(count: 16)) -> Data { run(kCCEncrypt, data, key, iv) }
    static func decrypt(_ data: Data, key: Data, iv: Data = Data(count: 16)) -> Data { run(kCCDecrypt, data, key, iv) }

    private static func run(_ operation: Int, _ data: Data, _ key: Data, _ iv: Data) -> Data {
        guard !data.isEmpty, data.count.isMultiple(of: 16), key.count == 16, iv.count == 16 else { return Data() }
        var out = [UInt8](repeating: 0, count: data.count), moved = 0
        let status = CCCrypt(
            CCOperation(operation), CCAlgorithm(kCCAlgorithmAES), 0,
            [UInt8](key), 16, [UInt8](iv), [UInt8](data), data.count, &out, out.count, &moved
        )
        return status == kCCSuccess ? Data(out) : Data()
    }

    /// NIST SP 800-38B.
    static func cmac(_ message: Data, key: Data) -> Data {
        func double(_ block: Data) -> Data {
            let bytes = [UInt8](block)
            var out = bytes.indices.map { bytes[$0] << 1 | ($0 < 15 ? bytes[$0 + 1] >> 7 : 0) }
            if bytes[0] & 0x80 != 0 { out[15] ^= 0x87 }
            return Data(out)
        }
        let first = double(encrypt(Data(count: 16), key: key))
        var message = message
        let isWhole = !message.isEmpty && message.count.isMultiple(of: 16)
        if !isWhole { message = pad(message) }
        let last = message.suffix(16) ^ (isWhole ? first : double(first))
        return encrypt(message.dropLast(16) + last, key: key).suffix(16)
    }

    /// Every second byte, which is what these chips send.
    static func shortMAC(_ message: Data, key: Data) -> Data {
        let full = [UInt8](cmac(message, key: key))
        return Data(stride(from: 1, to: 16, by: 2).map { full[$0] })
    }

    /// A one bit, then zeros to the end of the block.
    static func pad(_ data: Data) -> Data {
        let padded = data + Data([0x80])
        return padded + Data(count: (16 - padded.count % 16) % 16)
    }

    /// CRC-32 without the last flip, low byte first.
    static func crc(_ data: Data) -> Data {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc >> 1 ^ (crc & 1 == 1 ? 0xEDB88320 : 0) }
        }
        return withUnsafeBytes(of: crc.littleEndian) { Data($0) }
    }
}

extension Data {
    static func ^ (left: Data, right: Data) -> Data { Data(zip(left, right).map { $0 ^ $1 }) }

    /// A whole number from bytes with the highest first, or the lowest first.
    func number(lowFirst: Bool = false) -> Int {
        lowFirst ? reversed().reduce(0) { $0 << 8 | Int($1) } : reduce(0) { $0 << 8 | Int($1) }
    }

    func at(_ start: Int, _ length: Int) -> Data? {
        guard start >= 0, length >= 0, count >= start + length else { return nil }
        return Data(dropFirst(start).prefix(length))
    }

    static func random(_ count: Int) -> Data { Data((0..<count).map { _ in UInt8.random(in: 0...255) }) }
}

extension Int {
    func lowFirst(_ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(self >> (8 * $0) & 0xFF) }) }
}
