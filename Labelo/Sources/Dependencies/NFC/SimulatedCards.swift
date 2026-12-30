#if targetEnvironment(simulator)
import Foundation

/// Cards and things that are not stickers, answering the way real ones do.
enum SimulatedCards {
    static func link(_ kind: String) -> TagLink? {
        switch kind {
        case "suica":
            var link = TagLink(kind: .feliCa, serial: Data(repeating: 1, count: 8), send: { _ in throw NFCProblem.tagNotSupported }, systemCode: Data([0, 3]))
            link.readFeliCa = { service, blocks in
                guard service == 0x090F else { throw NFCProblem.tagNotSupported }
                return blocks.map { $0 < history.count ? history[$0] : Data(count: 16) }
            }
            return link
        case "amiibo":
            return TagLink(kind: .type2, serial: Data(repeating: 4, count: 7)) { command in
                command == Data([0x30, 0x15]) ? Data(hexText: "00000000000000020000000000000000")! : Data(hexText: "F110FFEE000000000000000000000000")!
            }
        case "brush":
            return TagLink(kind: .type2, serial: Data(repeating: 4, count: 7)) { command in
                command == Data([0x30, 0x20]) ? Data(hexText: "000000026054323231323134 2031324B")! : Data(hexText: "28230200000000000000000000000001")!
            }
        default: return nil
        }
    }

    private static let history = [
        "160100023598E326E5290C0800003A00", "C74600003597A1B2C3D4CE08 00003900", "1601000235965221E326FC0A00003800", "0802000035950000 0000100E00003700",
        "16010002359502 05E326400600003600"
    ].compactMap(Data.init(hexText:)).filter { $0.count == 16 }
}
#endif
