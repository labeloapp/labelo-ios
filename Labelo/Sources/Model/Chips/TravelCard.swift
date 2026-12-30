import Foundation

/// What a travel or shopping card shows to anyone who holds it. Nothing on the card is ever changed.
struct TravelCard: Equatable, Sendable {
    struct Trip: Equatable, Identifiable, Sendable {
        let id: Int
        let title: String
        var date: Date?
        var hasTime = false
        var amount: String?
    }

    var name: String
    var place: String
    var balance: String?
    var trips: [Trip] = []

    static func money(_ amount: Int, _ currency: String, digits: Int = 2) -> String {
        let value = digits == 0 ? Decimal(amount) : Decimal(amount) / pow(10, digits)
        return value.formatted(.currency(code: currency))
    }

    // MARK: Finding out which card it is

    static func read(_ link: TagLink) async throws -> TravelCard {
        let found: TravelCard? = switch link.kind {
        case .feliCa: await feliCa(link)
        case .smartCard: await smartCard(link)
        case .type2, .type5: nil
        }
        guard let found else {
            throw NFCProblem.other(
                title: "Labelo doesn’t know this card",
                advice: "It may be an access card, or a city whose cards are private. Read any tag shows what kind of chip it is."
            )
        }
        return found
    }

    // MARK: Japan and Hong Kong

    private static func feliCa(_ link: TagLink) async -> TravelCard? {
        func blocks(_ service: UInt16, _ range: Range<Int> = 0..<1) async -> [Data]? { try? await link.readFeliCa(service, range) }

        if link.systemCode == Data([0x80, 0x08]), let block = await blocks(0x0117)?.first {
            return octopus(block)
        }
        var history: [Data] = []
        // A phone may only ask for a few blocks at a time.
        for start in stride(from: 0, to: 20, by: 10) {
            guard let more = await blocks(0x090F, start..<(start + 10)) else { break }
            history += more
        }
        if !history.isEmpty { return japan(history) }
        if let edy = await blocks(0x1317)?.first, let balance = edy.at(0, 4)?.number(lowFirst: true) {
            return TravelCard(name: "Edy", place: "Japan", balance: money(balance, "JPY", digits: 0))
        }
        if let nanaco = await blocks(0x5597)?.first, let balance = nanaco.at(0, 4)?.number(lowFirst: true) {
            return TravelCard(name: "nanaco", place: "Japan", balance: money(balance, "JPY", digits: 0))
        }
        if let waon = await blocks(0x6817)?.first, let balance = waon.at(0, 2)?.number(lowFirst: true) {
            return TravelCard(name: "WAON", place: "Japan", balance: money(balance, "JPY", digits: 0))
        }
        return nil
    }

    static func octopus(_ block: Data) -> TravelCard? {
        // The card counts in tens of cents and starts 50 dollars up, so it never has to hold a minus.
        block.at(0, 4).map {
            TravelCard(name: "Octopus", place: "Hong Kong", balance: money(($0.number() - 500) * 10, "HKD"))
        }
    }

    /// Suica, PASMO, ICOCA and the others that work together. Each line holds the balance after it, not the fare.
    static func japan(_ history: [Data]) -> TravelCard? {
        let lines = history.filter { $0.count == 16 && $0.contains { $0 != 0 } }
        guard let first = lines.first else {
            return TravelCard(name: "Japan IC card", place: "Japan")
        }
        func balance(_ line: Data) -> Int { line.at(10, 2)!.number(lowFirst: true) }
        let trips = lines.enumerated().map { index, line in
            let day = line.at(4, 2)!.number()
            let before = index + 1 < lines.count ? balance(lines[index + 1]) : nil
            let change = before.map { balance(line) - $0 }
            let title = switch [UInt8](line)[0] {
            case 0xC7, 0xC8: "Shopping"
            case 0x05: "Bus"
            case 0x03, 0x07, 0x08, 0x12, 0x13, 0x14, 0x15: "Ticket machine"
            case 0x02, 0x1F: "Money added"
            default: "Train"
            }
            return Trip(
                id: index, title: (change ?? 0) > 0 ? "Money added" : title,
                date: date(year: 2000 + day >> 9, month: day >> 5 & 0x0F, day: day & 0x1F, zone: "Asia/Tokyo"),
                amount: change.map { money($0, "JPY", digits: 0) }
            )
        }
        return TravelCard(name: "Japan IC card", place: "Suica, PASMO, ICOCA and others", balance: money(balance(first), "JPY", digits: 0), trips: trips)
    }

    // MARK: Smart cards

    /// Applications a card can answer with, listed in the app's settings so iOS looks for them.
    private static func smartCard(_ link: TagLink) async -> TravelCard? {
        switch link.application {
        case "D4100000030001", "D4100000300001", "D4106509900020": return await korea(link, "T-money")
        case "D4100000140001": return await korea(link, "Cashbee")
        case "A000000632010105": return await china(link, "China T-Union", "China")
        case "5041592E535A54": return await china(link, "Shenzhen Tong", "Shenzhen")
        case "4150312E5748435443": return await china(link, "Wuhan Tong", "Wuhan")
        case "315449432E494341", "334D54522E494341":
            return TravelCard(name: "Calypso travel card", place: "Navigo, Lisboa Viva, Venezia Unica and others")
        case "A0000006472F0001": return TravelCard(name: "Security key", place: "For signing in to websites and apps (FIDO)")
        case "A000000308000010000100": return TravelCard(name: "Work or government ID card", place: "For signing in to computers and buildings (PIV)")
        default: break
        }
        if let singapore = await cepas(link) { return singapore }
        return await desfire(link)
    }

    private static func korea(_ link: TagLink, _ name: String) async -> TravelCard? {
        guard let data = try? await link.apdu("904C000004"), let balance = data.at(0, 4)?.number() else { return nil }
        var card = TravelCard(name: name, place: "South Korea", balance: money(balance, "KRW", digits: 0))
        for index in 1...5 {
            guard let line = try? await link.apdu("00B2" + String(format: "%02X", index) + "2400") else { break }
            if let trip = koreaTrip(line, index) { card.trips.append(trip) }
        }
        return card
    }

    static func koreaTrip(_ line: Data, _ index: Int) -> Trip? {
        guard let kind = line.first, let cost = line.at(10, 4)?.number(), let time = line.at(26, 7), cost > 0 else { return nil }
        return Trip(
            id: index, title: kind == 2 ? "Money added" : "Paid", date: date(digits: time, zone: "Asia/Seoul"), hasTime: true,
            amount: money(kind == 2 ? cost : -cost, "KRW", digits: 0)
        )
    }

    private static func china(_ link: TagLink, _ name: String, _ place: String) async -> TravelCard? {
        guard let data = try? await link.apdu("805C000204"), let balance = data.at(0, 4)?.number() else { return nil }
        // The top bit isn't part of the amount.
        var card = TravelCard(name: name, place: place, balance: money(balance & 0x7FFFFFFF, "CNY"))
        for index in 1...10 {
            guard let line = try? await link.apdu("00B2" + String(format: "%02X", index) + "C400") else { break }
            if let trip = chinaTrip(line, index) { card.trips.append(trip) }
        }
        return card
    }

    static func chinaTrip(_ line: Data, _ index: Int) -> Trip? {
        guard let cost = line.at(5, 4)?.number(), let kind = line.at(9, 1)?.first, let time = line.at(16, 7), cost > 0 else { return nil }
        return Trip(
            id: index, title: kind == 2 ? "Money added" : "Paid", date: date(digits: time, zone: "Asia/Shanghai"), hasTime: true,
            amount: money(kind == 2 ? cost : -cost, "CNY")
        )
    }

    private static func cepas(_ link: TagLink) async -> TravelCard? {
        guard (try? await link.apdu("00A40000024000")) != nil,
              let purse = try? await link.apdu("9032030000"), let raw = purse.at(2, 3)?.number() else { return nil }
        let balance = raw >= 1 << 23 ? raw - 1 << 24 : raw
        var card = TravelCard(name: "EZ-Link or NETS FlashPay", place: "Singapore", balance: money(balance, "SGD"))
        let lines = (try? await link.apdu("90320300010000"))?.chunks(of: 16) ?? []
        card.trips = lines.enumerated().compactMap { singaporeTrip($0.element, $0.offset) }
        return card
    }

    static func singaporeTrip(_ line: Data, _ index: Int) -> Trip? {
        guard line.count == 16, let kind = line.first, let raw = line.at(1, 3)?.number(), let seconds = line.at(4, 4)?.number(), seconds > 0 else { return nil }
        let title = switch kind {
        case 0x30: "Train"
        case 0x31: "Bus"
        case 0x75, 0x03: "Money added"
        case 0x76: "Bus refund"
        case 0x01: "Shopping"
        default: "Other"
        }
        let start = date(year: 1995, month: 1, day: 1, zone: "Asia/Singapore")
        return Trip(
            id: index, title: title, date: start?.addingTimeInterval(Double(seconds)), hasTime: true,
            amount: money(raw >= 1 << 23 ? raw - 1 << 24 : raw, "SGD")
        )
    }

    // MARK: DESFire

    private static func desfire(_ link: TagLink) async -> TravelCard? {
        func choose(_ application: String) async -> Bool { (try? await link.apdu("905A000003" + application + "00")) != nil }
        /// Large files come in pieces: the chip says there is more until there isn't.
        func file(_ number: UInt8, _ length: Int) async -> Data? {
            var command = Data([0x90, 0xBD, 0, 0, 7, number, 0, 0, 0]) + length.lowFirst(3) + Data([0])
            var all = Data()
            while let answer = try? await link.send(command), answer.count >= 2 {
                all += answer.dropLast(2)
                switch answer.suffix(2).number() {
                case 0x9100: return all
                case 0x91AF: command = Data([0x90, 0xAF, 0, 0, 0])
                default: return nil
                }
            }
            return nil
        }

        if await choose("314553"), let data = await file(7, 16) { return opal(data) }
        if await choose("9011F2") {
            let trips = await file(0x0E, 512)
            return clipper(balance: await file(2, 32), trips: trips)
        }
        if await choose("3010F2"), let data = await file(4, 64), let balance = data.at(41, 2)?.number() {
            return TravelCard(name: "ORCA", place: "Seattle", balance: money(balance, "USD"))
        }
        for (application, name, place) in [("1120EF", "HSL", "Helsinki"), ("1420EF", "HSL", "Helsinki"), ("0010AB", "Waltti", "Finland")] where await choose(application) {
            guard let data = await file(2, 13), let raw = data.at(0, 3)?.number() else { continue }
            return TravelCard(name: name, place: place, balance: money(raw >> 4, "EUR"))
        }
        // These keep the rest to themselves, but say who they are.
        for (application, name, place) in [
            ("F010F2", "Myki", "Melbourne"), ("0011F2", "Myki", "Melbourne"), ("E010F2", "Hop Fastpass", "Portland"), ("AF1122", "Leap", "Dublin")
        ] where await choose(application) {
            return TravelCard(name: name, place: place)
        }
        return nil
    }

    /// Sixteen bytes, read back to front, with fields that don't line up with the bytes.
    static func opal(_ data: Data) -> TravelCard? {
        guard data.count >= 16 else { return nil }
        let bits = data.prefix(16).reversed().flatMap { byte in (0..<8).map { Int(byte >> (7 - $0) & 1) } }
        func field(_ start: Int, _ length: Int) -> Int { bits[start..<(start + length)].reduce(0) { $0 << 1 | $1 } }
        let raw = field(54, 21), balance = raw >= 1 << 20 ? raw - 1 << 21 : raw
        let start = date(year: 1980, month: 1, day: 1, zone: "Australia/Sydney")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        let day = start.flatMap { calendar.date(byAdding: .day, value: field(39, 15), to: $0) }
        let when = day.flatMap { calendar.date(byAdding: .minute, value: field(28, 11), to: $0) }
        let mode = switch field(25, 3) { case 0: "Train"; case 1: "Ferry or light rail"; case 2: "Bus"; default: "Last trip" }
        return TravelCard(
            name: "Opal", place: "Sydney", balance: money(balance, "AUD"),
            trips: [Trip(id: 0, title: mode, date: when, hasTime: true)]
        )
    }

    static func clipper(balance: Data?, trips: Data?) -> TravelCard? {
        let raw = balance?.at(18, 2)?.number()
        var card = TravelCard(name: "Clipper", place: "San Francisco Bay Area", balance: raw.map { money($0 >= 1 << 15 ? $0 - 1 << 16 : $0, "USD") })
        // Seconds since 1900.
        let start = Date(timeIntervalSince1970: -2_208_988_800)
        let agencies = [0x01: "AC Transit", 0x04: "BART", 0x06: "Caltrain", 0x0B: "Golden Gate Transit", 0x0C: "SMART", 0x0F: "SamTrans", 0x11: "VTA", 0x12: "Muni", 0x19: "Golden Gate Ferry", 0x1B: "San Francisco Bay Ferry"]
        card.trips = (trips?.chunks(of: 32) ?? []).enumerated().compactMap { index, line in
            guard let agency = line.at(2, 2)?.number(), agency != 0, let fare = line.at(6, 2)?.number(),
                  let seconds = line.at(12, 4)?.number(), seconds > 0 else { return nil }
            return Trip(id: index, title: agencies[agency] ?? "Trip", date: start.addingTimeInterval(Double(seconds)), hasTime: true, amount: money(-fare, "USD"))
        }
        .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return card
    }

    // MARK: Dates

    private static func date(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0, zone: String) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
    }

    /// Seven bytes whose digits read as a date, such as 20 26 12 29 08 15 00.
    private static func date(digits: Data, zone: String) -> Date? {
        let parts = digits.map { Int($0 >> 4) * 10 + Int($0 & 0x0F) }
        guard parts.count == 7 else { return nil }
        return date(year: parts[0] * 100 + parts[1], month: parts[2], day: parts[3], hour: parts[4], minute: parts[5], zone: zone)
    }
}
