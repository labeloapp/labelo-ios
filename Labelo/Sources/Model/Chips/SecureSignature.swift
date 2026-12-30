import Foundation

/// The factory signature on NTAG 424 DNA and other secure chips: the serial number, signed on the curve P-224.
/// CryptoKit has no P-224.
enum SecureSignature {
    static func isGenuine(serial: Data, signature: Data) -> Bool {
        guard serial.count == 7, signature.count == 56 else { return false }
        let r = Number(signature.prefix(28)), s = Number(signature.suffix(28))
        guard r != .zero, s != .zero, max(r, s) < n else { return false }
        let inverse = power(s, n.minus(Number(2)), n)
        let sum = add(
            multiply(generator, times(Number(serial), inverse, n)),
            multiply(maker, times(r, inverse, n))
        )
        guard let sum else { return false }
        let depth = power(sum.z, p.minus(Number(2)), p)
        let x = times(sum.x, times(depth, depth, p), p)
        return (x < n ? x : x.minus(n)) == r
    }

    // MARK: Numbers up to 256 bits. The ones here are 224 bits at most, so doubling never overflows.

    struct Number: Comparable {
        var high: UInt128, low: UInt128
        static let zero = Number(0)

        init(_ low: UInt128) { (high, self.low) = (0, low) }
        init(_ data: Data) {
            (high, low) = (0, 0)
            for byte in data {
                high = high << 8 | low >> 120
                low = low << 8 | UInt128(byte)
            }
        }
        init(_ hex: String) { self.init(Data(hexText: hex) ?? Data()) }

        static func < (a: Number, b: Number) -> Bool { a.high == b.high ? a.low < b.low : a.high < b.high }

        func plus(_ other: Number) -> Number {
            var sum = self
            let (low, carried) = self.low.addingReportingOverflow(other.low)
            sum.low = low
            sum.high = high &+ other.high &+ (carried ? 1 : 0)
            return sum
        }

        func minus(_ other: Number) -> Number {
            var rest = self
            let (low, borrowed) = self.low.subtractingReportingOverflow(other.low)
            rest.low = low
            rest.high = high &- other.high &- (borrowed ? 1 : 0)
            return rest
        }

        func bit(_ index: Int) -> Bool { (index < 128 ? low >> UInt128(index) : high >> UInt128(index - 128)) & 1 == 1 }
    }

    private static func sum(_ a: Number, _ b: Number, _ m: Number) -> Number {
        let sum = a.plus(b)
        return sum < m ? sum : sum.minus(m)
    }

    private static func difference(_ a: Number, _ b: Number) -> Number { a < b ? a.plus(p).minus(b) : a.minus(b) }

    private static func times(_ a: Number, _ b: Number, _ m: Number) -> Number {
        var result = Number.zero
        for index in stride(from: 223, through: 0, by: -1) {
            result = sum(result, result, m)
            if b.bit(index) { result = sum(result, a, m) }
        }
        return result
    }

    private static func power(_ base: Number, _ exponent: Number, _ m: Number) -> Number {
        var result = Number(1)
        for index in stride(from: 223, through: 0, by: -1) {
            result = times(result, result, m)
            if exponent.bit(index) { result = times(result, base, m) }
        }
        return result
    }

    // MARK: The curve. A third number per point saves a slow division at every step.

    private struct Point { var x, y, z: Number }

    private static let p = Number("FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF000000000000000000000001")
    private static let n = Number("FFFFFFFFFFFFFFFFFFFFFFFFFFFF16A2E0B8F03E13DD29455C5C2A3D")
    private static let generator = Point(
        x: Number("B70E0CBD6BB4BF7F321390B94A03C1D356C21122343280D6115C1D21"),
        y: Number("BD376388B5F723FB4C22DFE6CD4375A05A07476444D5819985007E34"), z: Number(1)
    )
    /// From NXP's application note AN12196.
    private static let maker = Point(
        x: Number("8A9B380AF2EE1B98DC417FECC263F8449C7625CECE82D9B916C992DA"),
        y: Number("209D68422B81EC20B65A66B5102A61596AF3379200599316A00A1410"), z: Number(1)
    )

    private static func double(_ a: Point) -> Point {
        let zz = times(a.z, a.z, p), yy = times(a.y, a.y, p)
        let s = times(Number(4), times(a.x, yy, p), p)
        let slope = times(Number(3), times(difference(a.x, zz), sum(a.x, zz, p), p), p)
        let x = difference(times(slope, slope, p), sum(s, s, p))
        let y = difference(times(slope, difference(s, x), p), times(Number(8), times(yy, yy, p), p))
        return Point(x: x, y: y, z: times(Number(2), times(a.y, a.z, p), p))
    }

    /// Nil is the point at infinity.
    private static func add(_ a: Point?, _ b: Point?) -> Point? {
        guard let a else { return b }
        guard let b else { return a }
        let az = times(a.z, a.z, p), bz = times(b.z, b.z, p)
        let u1 = times(a.x, bz, p), u2 = times(b.x, az, p)
        let s1 = times(a.y, times(bz, b.z, p), p), s2 = times(b.y, times(az, a.z, p), p)
        if u1 == u2 { return s1 == s2 ? double(a) : nil }
        let h = difference(u2, u1), slope = difference(s2, s1)
        let hh = times(h, h, p), hhh = times(hh, h, p), v = times(u1, hh, p)
        let x = difference(difference(times(slope, slope, p), hhh), sum(v, v, p))
        let y = difference(times(slope, difference(v, x), p), times(s1, hhh, p))
        return Point(x: x, y: y, z: times(h, times(a.z, b.z, p), p))
    }

    private static func multiply(_ point: Point, _ factor: Number) -> Point? {
        var result: Point?
        for index in stride(from: 223, through: 0, by: -1) {
            result = result.map(double)
            if factor.bit(index) { result = add(result, point) }
        }
        return result
    }
}
