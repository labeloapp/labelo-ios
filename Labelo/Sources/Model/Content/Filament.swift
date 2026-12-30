import Foundation

/// A spool of 3D printing material, in the open OpenPrintTag format that Prusa started.
struct Filament: Equatable, Sendable {
    static let recordType = Data("application/vnd.openprinttag".utf8)

    /// The place of each name is its number in the format.
    static let materials: [(id: Int, name: String)] = [
        "PLA", "PETG", "TPU", "ABS", "ASA", "PC", "PCTG", "PP", "PA6", "PA11", "PA12", "PA66", "CPE", "TPE", "HIPS", "PHA", "PET", "PEI",
        "PBT", "PVB", "PVA", "PEKK", "PEEK", "BVOH", "TPC", "PPS", "PPSU", "PVC", "PEBA", "PVDF", "PPA", "PCL", "PES", "PMMA", "POM", "PPE",
        "PS", "PSU", "TPI", "SBS", "OBC", "EVA", "PA612"
    ].enumerated().map { ($0.offset, $0.element) }

    var brand = ""
    var name = ""
    var material = 0
    var isResin = false
    /// Red, green and blue.
    var color: Data?
    var weight: Int?
    var emptySpool: Int?
    var used: Int?
    var print: ClosedRange<Int>?
    var bed: ClosedRange<Int>?
    var density: Double?
    var diameter: Double?

    var materialName: String { isResin ? "Resin" : Self.materials.first { $0.id == material }?.name ?? "Unknown material" }
    var title: String { [brand, name].filter { !$0.isEmpty }.joined(separator: " ").nonEmpty ?? materialName }
    var remaining: Int? { weight.map { max(0, $0 - (used ?? 0)) } }

    /// One fact on each line, for reading out.
    var facts: [(title: String, value: String)] {
        [
            ("Material", materialName),
            ("Weight", weight.map { "\($0) g" }),
            ("Left", used == nil ? nil : remaining.map { "\($0) g" }),
            ("Nozzle", print.map(Self.degrees)),
            ("Bed", bed.map(Self.degrees)),
            ("Diameter", diameter.map { "\($0.formatted()) mm" }),
            ("Density", density.map { "\($0.formatted()) g/cm³" }),
            ("Empty spool", emptySpool.map { "\($0) g" })
        ].compactMap { title, value in value.map { (title, $0) } }
    }

    private static func degrees(_ range: ClosedRange<Int>) -> String {
        range.lowerBound == range.upperBound ? "\(range.lowerBound) °C" : "\(range.lowerBound) to \(range.upperBound) °C"
    }

    init() {}

    init?(record: Data) {
        guard let meta = CBOR.read(record) else { return nil }
        let regions = meta.item.fields
        let start = regions[0]?.asInt ?? meta.length
        guard start >= 0, start < record.count, let main = CBOR.read(Data(record.dropFirst(start)))?.item, case .map = main else { return nil }
        let fields = main.fields
        brand = fields[11]?.asText ?? ""
        name = fields[10]?.asText ?? ""
        material = fields[9]?.asInt ?? -1
        isResin = fields[8]?.asInt == 1
        color = fields[19]?.asBytes.flatMap { $0.at(0, 3) }
        weight = fields[17]?.asInt ?? fields[16]?.asInt
        emptySpool = fields[18]?.asInt
        print = Self.range(fields[34], fields[35])
        bed = Self.range(fields[37], fields[38])
        density = fields[29]?.asNumber.map { ($0 * 1000).rounded() / 1000 }
        diameter = fields[30]?.asNumber.map { ($0 * 1000).rounded() / 1000 }
        if let place = regions[2]?.asInt, place > 0, place < record.count {
            used = CBOR.read(Data(record.dropFirst(place)))?.item.fields[0]?.asInt
        }
    }

    private static func range(_ low: CBOR?, _ high: CBOR?) -> ClosedRange<Int>? {
        guard let first = low?.asInt ?? high?.asInt, let last = high?.asInt ?? low?.asInt, first <= last else { return nil }
        return first...last
    }

    var record: Data {
        let fields: [(Int, CBOR?)] = [
            (8, .int(isResin ? 1 : 0)), (9, isResin || material < 0 ? nil : .int(material)),
            (10, name.nonEmpty.map(CBOR.text)), (11, brand.nonEmpty.map(CBOR.text)),
            (16, weight.map(CBOR.int)), (18, emptySpool.map(CBOR.int)), (19, color.map { .bytes($0 + Data([0xFF])) }),
            (29, density.map(CBOR.number)), (30, diameter.map(CBOR.number)),
            (34, print.map { .int($0.lowerBound) }), (35, print.map { .int($0.upperBound) }),
            (37, bed.map { .int($0.lowerBound) }), (38, bed.map { .int($0.upperBound) })
        ]
        // An empty first part says that the main part follows straight away.
        return CBOR.map([]).encoded + CBOR.map(fields.compactMap { key, value in value.map { (.int(key), $0) } }).encoded
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
