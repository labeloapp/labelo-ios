import Foundation

/// The small part of CBOR that tags for 3D printing use.
enum CBOR: Equatable, Sendable {
    case int(Int)
    case number(Double)
    case text(String)
    case bytes(Data)
    case array([CBOR])
    case map([(key: CBOR, value: CBOR)])
    case other

    static func == (a: CBOR, b: CBOR) -> Bool { a.encoded == b.encoded }

    var asNumber: Double? {
        switch self {
        case .int(let value): Double(value)
        case .number(let value): value
        default: nil
        }
    }
    /// Nil when it is too large to be a real measurement.
    var asInt: Int? { asNumber.flatMap { Int(exactly: $0.rounded()) } }
    var asText: String? { if case .text(let text) = self { text } else { nil } }
    var asBytes: Data? { if case .bytes(let data) = self { data } else { nil } }

    /// A map whose keys are whole numbers.
    var fields: [Int: CBOR] {
        guard case .map(let pairs) = self else { return [:] }
        return pairs.reduce(into: [:]) { fields, pair in if case .int(let key) = pair.key { fields[key] = pair.value } }
    }

    // MARK: Writing

    var encoded: Data {
        switch self {
        case .int(let value): return value >= 0 ? Self.head(0, value) : Self.head(1, -1 - value)
        case .number(let value): return Data([0xFA]) + withUnsafeBytes(of: Float(value).bitPattern.bigEndian) { Data($0) }
        case .text(let text): return Self.head(3, text.utf8.count) + Data(text.utf8)
        case .bytes(let data): return Self.head(2, data.count) + data
        case .array(let items): return items.reduce(Self.head(4, items.count)) { $0 + $1.encoded }
        case .map(let pairs): return pairs.reduce(Self.head(5, pairs.count)) { $0 + $1.key.encoded + $1.value.encoded }
        case .other: return Data([0xF6])
        }
    }

    private static func head(_ kind: UInt8, _ value: Int) -> Data {
        let start = kind << 5
        func bytes(_ count: Int) -> Data { Data((0..<count).map { UInt8(value >> (8 * (count - 1 - $0)) & 0xFF) }) }
        return switch value {
        case ..<24: Data([start | UInt8(value)])
        case ..<0x100: Data([start | 24]) + bytes(1)
        case ..<0x10000: Data([start | 25]) + bytes(2)
        case ..<0x100000000: Data([start | 26]) + bytes(4)
        default: Data([start | 27]) + bytes(8)
        }
    }

    // MARK: Reading

    /// Reads one item from the start. Nil when it is cut short or nested deeper than anything real.
    static func read(_ data: Data) -> (item: CBOR, length: Int)? {
        var reader = Reader(bytes: [UInt8](data))
        guard let item = reader.item(depth: 0) else { return nil }
        return (item, reader.at)
    }

    private struct Reader {
        let bytes: [UInt8]
        var at = 0

        mutating func take(_ count: Int) -> ArraySlice<UInt8>? {
            guard count >= 0, count <= bytes.count - at else { return nil }
            defer { at += count }
            return bytes[at..<(at + count)]
        }

        private mutating func atBreak() -> Bool {
            guard at < bytes.count, bytes[at] == 0xFF else { return false }
            at += 1
            return true
        }

        mutating func item(depth: Int) -> CBOR? {
            guard depth < 8, let first = take(1)?.first else { return nil }
            let kind = first >> 5, size = first & 0x1F
            var value = UInt64(size)
            let isOpenEnded = size == 31
            if (24...27).contains(size) {
                guard let more = take(1 << Int(size - 24)) else { return nil }
                value = more.reduce(0) { $0 << 8 | UInt64($1) }
            } else if size > 27, !isOpenEnded { return nil }
            if kind == 7 {
                switch size {
                case 25: return .number(Double(Float16(bitPattern: UInt16(value))))
                case 26: return .number(Double(Float(bitPattern: UInt32(value))))
                case 27: return .number(Double(bitPattern: value))
                default: return .other
                }
            }
            guard let count = Int(exactly: value) else { return nil }
            switch kind {
            case 0: return .int(count)
            case 1: return .int(-1 - count)
            case 2: return isOpenEnded ? nil : take(count).map { .bytes(Data($0)) }
            case 3: return isOpenEnded ? nil : take(count).map { .text(String(decoding: $0, as: UTF8.self)) }
            case 4:
                var items: [CBOR] = []
                while isOpenEnded ? !atBreak() : items.count < count {
                    guard let next = item(depth: depth + 1) else { return nil }
                    items.append(next)
                }
                return .array(items)
            case 5:
                var pairs: [(key: CBOR, value: CBOR)] = []
                while isOpenEnded ? !atBreak() : pairs.count < count {
                    guard let key = item(depth: depth + 1), let value = item(depth: depth + 1) else { return nil }
                    pairs.append((key, value))
                }
                return .map(pairs)
            default: return item(depth: depth + 1)
            }
        }
    }
}
