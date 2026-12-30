import Foundation

/// Checks the signature NXP puts in its chips at the factory: the serial number, signed on the curve secp128r1.
/// A copied chip can hold the same words but not a signature for its own serial number.
enum ChipSignature {
    enum Key {
        case ntag21x, ultralightEV1, icode

        fileprivate var point: Point {
            switch self {
            case .ntag21x: Point(0x494E1A386D3D3CFE3DC10E5DE68A499B, 0x1C202DB5B132393E89ED19FE5BE8BC61)
            case .icode: Point(0x8878A2A2D3EEC336B4F261A082BD71F9, 0xBE11C4E2E896648B32EFA59CEA6E59F0)
            case .ultralightEV1: Point(0x90933BDCD6E99B4E255E3DA55389A827, 0x564E11718E017292FAF23226A96614B8)
            }
        }
    }

    static func isGenuine(serial: Data, signature: Data, key: Key) -> Bool {
        guard [7, 8].contains(serial.count), signature.count == 32 else { return false }
        let r = number(signature.prefix(16)), s = number(signature.suffix(16))
        guard (1..<n).contains(r), (1..<n).contains(s) else { return false }
        let inverse = power(s, n - 2, n)
        let sum = add(
            multiply(generator, times(number(serial), inverse, n)),
            multiply(key.point, times(r, inverse, n))
        )
        return sum.map { $0.x % n == r } ?? false
    }

    /// ICODE chips send numbers lowest byte first, and readers don't agree on which ones to turn round.
    /// Trying each order is safe: a wrong one never matches by chance.
    static func isGenuineIcode(serial: Data, signature: Data) -> Bool {
        let serials = [serial, Data(serial.reversed())]
        let signatures = [signature, Data(signature.reversed()), Data(signature.prefix(16).reversed()) + Data(signature.suffix(16).reversed())]
        return serials.contains { serial in signatures.contains { isGenuine(serial: serial, signature: $0, key: .icode) } }
    }

    // MARK: The curve

    fileprivate struct Point {
        let x, y: UInt128
        init(_ x: UInt128, _ y: UInt128) { (self.x, self.y) = (x, y) }
    }

    private static let p: UInt128 = 0xFFFFFFFDFFFFFFFFFFFFFFFFFFFFFFFF
    private static let n: UInt128 = 0xFFFFFFFE0000000075A30D1B9038A115
    private static let generator = Point(0x161FF7528B899B2D0C28607CA52C5B86, 0xCF5AC8395BAFEB13C02DA292DDED7A83)

    private static func number(_ data: Data) -> UInt128 { data.reduce(0) { $0 << 8 | UInt128($1) } }

    private static func times(_ a: UInt128, _ b: UInt128, _ m: UInt128) -> UInt128 {
        // The high half has to be below the modulus, which it is when both numbers are.
        m.dividingFullWidth((a % m).multipliedFullWidth(by: b % m)).remainder
    }

    private static func minus(_ a: UInt128, _ b: UInt128) -> UInt128 { a >= b ? a - b : p - (b - a) }

    private static func power(_ base: UInt128, _ exponent: UInt128, _ m: UInt128) -> UInt128 {
        var result: UInt128 = 1, base = base, exponent = exponent
        while exponent > 0 {
            if exponent & 1 == 1 { result = times(result, base, m) }
            base = times(base, base, m)
            exponent >>= 1
        }
        return result
    }

    /// Nil is the point at infinity.
    private static func add(_ a: Point?, _ b: Point?) -> Point? {
        guard let a else { return b }
        guard let b else { return a }
        let slope: UInt128
        if a.x == b.x {
            guard a.y == b.y, a.y != 0 else { return nil }
            // The curve's a is -3, so the top is 3(x - 1)(x + 1).
            let top = times(3, times(minus(a.x, 1), minus(a.x, p - 1), p), p)
            slope = times(top, power(times(2, a.y, p), p - 2, p), p)
        } else {
            slope = times(minus(b.y, a.y), power(minus(b.x, a.x), p - 2, p), p)
        }
        let x = minus(minus(times(slope, slope, p), a.x), b.x)
        return Point(x, minus(times(slope, minus(a.x, x), p), a.y))
    }

    private static func multiply(_ point: Point, _ factor: UInt128) -> Point? {
        var result: Point?, step: Point? = point, factor = factor
        while factor > 0 {
            if factor & 1 == 1 { result = add(result, step) }
            step = add(step, step)
            factor >>= 1
        }
        return result
    }
}
