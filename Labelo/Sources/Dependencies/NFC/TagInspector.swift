import CoreNFC
import Foundation

/// Asks a connected tag for everything it will tell a phone. Nothing here writes to the tag.
///
/// A chip that doesn't know a command can stop answering, so the safest questions come first
/// and each unanswered one just leaves its lines out.
struct TagInspector {
    struct Findings {
        var chip: String
        var maker: String?
        var facts: [TagReport.Fact] = []
        var memory: [String] = []
        var password: TagReport.Password = .notAvailable
        var countsScans: Bool?
        var needsSetUp = false

        mutating func add(_ title: String, _ value: String?) {
            if let value, !value.isEmpty { facts.append(.init(title: title, value: value)) }
        }
    }

    /// - Parameter reconnect: wakes a chip that stopped answering after a command it doesn't know.
    static func inspect(_ tag: NFCTag, reconnect: @escaping () async -> Void) async -> Findings {
        switch tag {
        case .miFare(let tag): await miFare(tag, reconnect: reconnect)
        case .iso7816(let tag): await iso7816(tag)
        case .iso15693(let tag): await iso15693(tag)
        case .feliCa(let tag): await feliCa(tag)
        @unknown default: Findings(chip: "NFC tag")
        }
    }

    // MARK: MIFARE and NTAG

    private static func miFare(_ tag: any NFCMiFareTag, reconnect: () async -> Void) async -> Findings {
        let id = tag.identifier
        var found = Findings(chip: "NFC Type 2 tag", maker: id.count == 7 ? ChipNames.maker(id[id.startIndex]) : nil)

        switch tag.mifareFamily {
        case .desfire, .plus:
            found.chip = tag.mifareFamily == .desfire ? "MIFARE DESFire" : "MIFARE Plus"
            found.add("Tag type", "NFC Forum Type 4")
            found.add("Standard", "ISO/IEC 14443-4, Type A")
            found.add("Historical bytes", tag.historicalBytes?.hex)
            let answer = try? await tag.sendMiFareISO7816Command(nxpVersionCommand)
            if let answer { describe(nxpVersion: answer.0, status: (answer.1, answer.2), in: &found) }
        default:
            found.add("Tag type", "NFC Forum Type 2")
            found.add("Standard", "ISO/IEC 14443-3, Type A")
            found.add("Historical bytes", tag.historicalBytes?.hex)
            await type2(serial: id, in: &found, reconnect: reconnect) { try await tag.sendMiFareCommand(commandPacket: $0) }
        }
        return found
    }

    static func type2(serial: Data, in found: inout Findings, reconnect: () async -> Void, send: SendToTag) async {
        /// Four pages of four bytes.
        func read(_ page: UInt8) async -> Data? {
            let data = try? await send(Data([0x30, page]))
            return data?.count == 16 ? data : nil
        }

        guard let header = await read(0) else { return }
        let start = [UInt8](header)
        // The capability container is only there on a tag set up for NFC records.
        let isSetUp = start[12] == 0xE1
        var pages = [Data](header.chunks(of: 4))
        let last = isSetUp ? min(3 + Int(start[14]) * 2, 255) : 3
        while pages.count <= last, let more = await read(UInt8(pages.count)) {
            pages += more.chunks(of: 4)
        }
        let isPartlyHidden = pages.count <= last
        if isPartlyHidden { await reconnect() }
        pages = Array(pages.prefix(last + 1))
        found.memory = pages.enumerated().map { "Page \($0.offset): \($0.element.hex)" }
        found.add("Static lock bytes", Data(start[10...11]).hex)
        found.add("Capability container", isSetUp ? Data(start[12...15]).hex : nil)
        found.add("NFC record version", isSetUp ? "\(start[13] >> 4).\(start[13] & 0x0F)" : nil)

        guard let version = try? await send(Data([0x60])), version.count == 8 else {
            if !isSetUp { found.chip = "MIFARE Ultralight or similar" }
            return
        }
        found.chip = ChipNames.type2(version: version)
        found.add("Chip version", version.hex)
        guard let chip = ChipFamily(version: version) else { return }

        if let signature = try? await send(Data([0x3C, 0x00])), signature.count == 32 {
            let isGenuine = ChipSignature.isGenuine(serial: serial, signature: signature, key: chip.key)
            found.add("Genuine chip", isGenuine ? "Yes, NXP’s signature matches" : "NXP’s signature doesn’t match. It may be a copy.")
            found.add("Maker’s signature", signature.hex)
        }
        guard let data = await read(chip.settings) else {
            // The settings themselves are hidden, which only a password does.
            found.password = .set(tries: nil)
            found.add("Password", "Needed to read or change")
            return
        }
        let settings = NTAGSettings(data, isNTAG: chip.key == .ntag21x)
        let hasPassword = data[data.startIndex + 3] <= chip.settings + 3
        found.password = hasPassword ? .set(tries: settings.tries) : settings.isLocked ? .notAvailable : .none
        found.needsSetUp = !hasPassword && start[10...15].allSatisfy { $0 == 0 }
        found.add("Password", settings.password)
        found.add("Settings locked", settings.isLocked ? "Yes" : "No")
        found.add("Adds to its link", settings.mirror)
        guard chip.countsScans else { return }
        found.countsScans = settings.countsScans
        found.add("Scan counter", settings.countsScans ? "On" : "Off")
        // Asking for a counter that is off makes the chip stop answering, so this is last.
        if settings.countsScans, let count = try? await send(Data([0x39, 0x02])), count.count == 3 {
            let bytes = [UInt8](count)
            found.add("Times scanned", "\(Int(bytes[0]) | Int(bytes[1]) << 8 | Int(bytes[2]) << 16)")
        }
    }

    // MARK: Smart cards

    private static let nxpVersionCommand = NFCISO7816APDU(
        instructionClass: 0x90, instructionCode: 0x60, p1Parameter: 0, p2Parameter: 0, data: Data(), expectedResponseLength: 256
    )

    private static func iso7816(_ tag: any NFCISO7816Tag) async -> Findings {
        var found = Findings(chip: "NFC Type 4 tag")
        found.add("Tag type", "NFC Forum Type 4")
        found.add("Standard", tag.applicationData == nil ? "ISO/IEC 14443-4, Type A" : "ISO/IEC 14443-4, Type B")
        found.add("Application selected", tag.initialSelectedAID)
        found.add("Historical bytes", tag.historicalBytes?.hex)
        found.add("Application data", tag.applicationData?.hex)
        if let answer = try? await tag.sendCommand(apdu: nxpVersionCommand) {
            describe(nxpVersion: answer.0, status: (answer.1, answer.2), in: &found)
        }
        return found
    }

    private static func describe(nxpVersion data: Data, status: (UInt8, UInt8), in found: inout Findings) {
        guard status == (0x91, 0xAF), data.count == 7 else { return }
        found.maker = ChipNames.maker(data[data.startIndex])
        found.chip = ChipNames.type4(version: data) ?? found.chip
        found.add("Chip version", data.hex)
    }

    // MARK: ISO 15693

    private static func iso15693(_ tag: any NFCISO15693Tag) async -> Findings {
        var found = Findings(chip: "NFC Type 5 tag", maker: ChipNames.maker(UInt8(clamping: tag.icManufacturerCode)))
        found.add("Tag type", "NFC Forum Type 5")
        found.add("Standard", "ISO/IEC 15693")
        found.add("Chip serial number", tag.icSerialNumber.hex)
        if let chip = ChipNames.type5(serial: tag.identifier) { found.chip = chip }
        guard let info = try? await tag.systemInfo(requestFlags: .highDataRate) else { return found }
        func known(_ value: Int) -> String? { value < 0 ? nil : String(format: "%02X", value) }
        found.add("Chip reference", known(info.icReference))
        found.add("Application family (AFI)", known(info.applicationFamilyIdentifier))
        found.add("Data format (DSFID)", known(info.dataStorageFormatIdentifier))
        guard info.totalBlocks > 0, info.blockSize > 0 else { return found }
        found.add("Memory", "\(info.totalBlocks) blocks of \(info.blockSize) bytes, \(info.totalBlocks * info.blockSize) bytes in all")
        for block in 0..<min(info.totalBlocks, 256) {
            guard let data = try? await tag.readSingleBlock(requestFlags: .highDataRate, blockNumber: UInt8(block)) else { break }
            found.memory.append("Block \(block): \(data.hex)")
            if block == 0 { found.needsSetUp = TagSetUp.canSetUp(first: data, info: info) }
        }
        return found
    }

    // MARK: FeliCa

    private static func feliCa(_ tag: any NFCFeliCaTag) async -> Findings {
        var found = Findings(chip: "FeliCa", maker: "Sony")
        let current = tag.currentSystemCode
        if current == Data([0x88, 0xB4]) { found.chip = "FeliCa Lite-S" }
        found.add("Tag type", "NFC Forum Type 3")
        found.add("Standard", "JIS X 6319-4")
        found.add("System code", current.hex)
        if let codes = try? await tag.requestSystemCode() {
            found.add("All system codes", codes.map(\.hex).joined(separator: ", "))
        }
        if let answer = try? await tag.polling(systemCode: current, requestCode: .noRequest, timeSlot: .max1) {
            found.add("Maker’s parameters (PMm)", answer.0.hex)
        }
        if let version = try? await tag.requestSpecificationVersion() {
            found.add("Card version", version.2.hex)
        }
        return found
    }
}

/// Gets a Type 5 tag from the factory ready to hold a label.
enum TagSetUp {
    static func canSetUp(first: Data, info: NFCISO15693SystemInfo) -> Bool {
        info.blockSize == 4 && first.allSatisfy { $0 == 0 } && description(blocks: info.totalBlocks) != nil
    }

    /// The first block of a tag ready for labels, or nil when the memory is too big for the short form.
    static func description(blocks: Int) -> Data? {
        let eighths = blocks * 4 / 8
        return (2...255).contains(eighths) && blocks <= 256 ? Data([0xE1, 0x40, UInt8(eighths), 0x00]) : nil
    }

    static func setUp(_ tag: any NFCISO15693Tag) async throws {
        guard let info = try? await tag.systemInfo(requestFlags: .highDataRate),
              let first = try? await tag.readSingleBlock(requestFlags: .highDataRate, blockNumber: 0) else { throw NFCProblem.movedAway }
        guard canSetUp(first: first, info: info), let description = description(blocks: info.totalBlocks) else {
            throw NFCProblem.tagNotSupported
        }
        do {
            // The empty message goes first, so the tag only says it is ready once it is.
            try await tag.writeSingleBlock(requestFlags: .highDataRate, blockNumber: 1, dataBlock: Data([0x03, 0x00, 0xFE, 0x00]))
            try await tag.writeSingleBlock(requestFlags: .highDataRate, blockNumber: 0, dataBlock: description)
        } catch { throw NFCProblem.movedAway }
        let after = try? await tag.readSingleBlock(requestFlags: .highDataRate, blockNumber: 0)
        guard after == description else { throw NFCProblem.writeNotConfirmed }
    }
}

/// The settings pages of an NTAG21x. Only what they say, never the password: the chip hides that.
struct NTAGSettings: Equatable {
    let password: String
    let isLocked: Bool
    let countsScans: Bool
    let mirror: String?
    /// Wrong passwords allowed before the tag locks for good, or nil when there is no limit.
    let tries: Int?

    /// - Parameter isNTAG: only NTAG chips can add their number to a link.
    init(_ data: Data, isNTAG: Bool = true) {
        let bytes = [UInt8](data)
        let firstProtected = bytes[3], access = bytes[4]
        let tries = Int(access & 0x07)
        self.tries = tries == 0 ? nil : tries
        if firstProtected == 0xFF {
            password = "None"
        } else {
            password = (access & 0x80 == 0 ? "Needed to change" : "Needed to read or change")
                + " from page \(firstProtected)" + (tries == 0 ? "" : ", locks for good after \(tries) wrong \(tries == 1 ? "try" : "tries")")
        }
        isLocked = access & 0x40 != 0
        countsScans = access & 0x10 != 0
        // It is only on when it also says where in the memory to start.
        mirror = switch isNTAG && bytes[2] > 3 ? bytes[0] >> 6 : 0 {
        case 1: "Its serial number"
        case 2: "Its scan counter"
        case 3: "Its serial number and scan counter"
        default: nil
        }
    }
}

enum ChipNames {
    /// The second-to-last byte of an NXP version answer gives the memory size.
    static func type2(version: Data) -> String {
        let bytes = [UInt8](version)
        guard bytes.count == 8 else { return "NFC Type 2 tag" }
        if let chip = ChipFamily(version: version) { return chip.name }
        guard bytes[1] == 0x04 else { return "NFC Type 2 tag" }
        // Family, coil, model, size.
        switch (bytes[2], bytes[3], bytes[4], bytes[6]) {
        case (0x04, 0x04, 1, 0x0F): return "NTAG213F"
        case (0x04, 0x04, 1, 0x11): return "NTAG215F"
        case (0x04, 0x04, 1, 0x13): return "NTAG216F"
        case (0x04, _, 1, 0x0F): return "NTAG213"
        case (0x04, _, 2, 0x0B): return "NTAG210µ"
        case (0x04, _, 3, 0x0F): return "NTAG213 TagTamper"
        case (0x04, _, 4, 0x0F): return "NTAG223 DNA"
        case (0x04, _, 5, 0x10): return "NTAG224 DNA"
        case (0x03, _, 1, _): return "MIFARE Ultralight EV1"
        case (0x03, _, 2, _), (0x03, _, 3, _): return "MIFARE Ultralight Nano"
        case (0x03, _, 4, 0x0F): return "MIFARE Ultralight AES"
        case (0x04, _, _, _): return "NTAG"
        case (0x03, _, _, _): return "MIFARE Ultralight"
        default: return "NFC Type 2 tag"
        }
    }

    /// Type 5 serial numbers start E0, then the maker, then the kind of chip.
    static func type5(serial: Data) -> String? {
        let bytes = [UInt8](serial)
        guard bytes.count == 8, bytes[0] == 0xE0 else { return nil }
        switch (bytes[1], bytes[2]) {
        case (0x04, 0x01):
            if bytes[3] & 0x78 == 0x20 { return "ICODE 3" }
            return switch bytes[3] & 0x18 {
            case 0x00: "ICODE SLI"
            case 0x10: "ICODE SLIX"
            case 0x08: "ICODE SLIX2"
            default: "ICODE DNA or NTAG 5"
            }
        case (0x04, 0x02): return bytes[3] & 0x10 == 0 ? "ICODE SLI-S" : "ICODE SLIX-S"
        case (0x04, 0x03): return bytes[3] & 0x10 == 0 ? "ICODE SLI-L" : "ICODE SLIX-L"
        case (0x02, 0x23): return "ST25TV02K or ST25TV512"
        case (0x02, 0x08): return "ST25TV02KC, ST25TV512C or LRI2K"
        case (0x02, 0x35): return "ST25TV04K-P"
        case (0x02, 0x48): return "ST25TV16K or ST25TV64K"
        case (0x07, 0x00...0xC7): return "Tag-it HF-I"
        case (0x05, _): return "Infineon my-d"
        case (0x16, 0x24), (0x16, 0x7C): return "EM4233"
        case (0x16, 0x3C), (0x16, 0xBC): return "EM4237"
        default: return nil
        }
    }

    static func type4(version: Data) -> String? {
        let bytes = [UInt8](version)
        guard bytes.count == 7, bytes[0] == 0x04 else { return nil }
        switch (bytes[1], bytes[3]) {
        case (0x01, 0x00): return "MIFARE DESFire"
        case (0x01, 0x01): return "MIFARE DESFire EV1"
        case (0x01, 0x12): return "MIFARE DESFire EV2"
        case (0x01, 0x33): return "MIFARE DESFire EV3"
        case (0x04, 0x30): return "NTAG 424 DNA"
        case (0x04, _): return "NTAG for secure links"
        default: return nil
        }
    }

    static func maker(_ code: UInt8) -> String? {
        switch code {
        case 0x02: "STMicroelectronics"
        case 0x04: "NXP"
        case 0x05: "Infineon"
        case 0x07: "Texas Instruments"
        case 0x16: "EM Microelectronic"
        default: nil
        }
    }
}

extension Data {
    var hex: String { map { String(format: "%02X", $0) }.joined(separator: " ") }

    func chunks(of size: Int) -> [Data] {
        stride(from: 0, to: count, by: size).map { Data(dropFirst($0).prefix(size)) }
    }
}
