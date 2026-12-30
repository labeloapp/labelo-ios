import Foundation

/// What a QR code or barcode says, in the same terms as a tag.
struct ScannedCode: Equatable, Sendable {
    let text: String
    /// Set when it is the number on a product.
    var product: String?

    init(text: String, isProduct: Bool = false) {
        self.text = text
        product = isProduct && (8...14).contains(text.count) && text.allSatisfy(\.isNumber) ? text : nil
    }

    var payload: Tag.Payload {
        let upper = text.prefix(24).uppercased()
        if product != nil { return .text(text) }
        if upper.hasPrefix("WIFI:"), let network = WiFiNetwork(code: text) { return .data(network.stored) }
        if upper.hasPrefix("BEGIN:VCARD") { return .data(Data(text.utf8)) }
        if upper.hasPrefix("BEGIN:VCALENDAR") || upper.hasPrefix("BEGIN:VEVENT") {
            let whole = upper.hasPrefix("BEGIN:VEVENT") ? "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n\(text)\r\nEND:VCALENDAR" : text
            return .data(Data(whole.utf8))
        }
        if upper.hasPrefix("SMSTO:") {
            let parts = text.dropFirst(6).split(separator: ":", maxSplits: 1).map(String.init)
            return LabelAction.message(number: parts.first ?? "", text: parts.count > 1 ? parts[1] : "").payload ?? .text(text)
        }
        // Only kinds of links that a tag could hold too. Anything else is shown as text, not opened.
        let known = ["tel", "mailto", "sms", "geo", "facetime"] + Coin.allCases.map(\.rawValue)
        if let url = URL(string: text), let scheme = url.scheme?.lowercased(), known.contains(scheme) { return .url(url) }
        return Tag.payload(fromDetails: text)
    }

    var action: LabelAction? { LabelAction(payload) }
}

extension WiFiNetwork {
    /// The way networks are written in QR codes: WIFI:T:WPA;S:Home;P:secret;;
    init?(code: String) {
        guard code.uppercased().hasPrefix("WIFI:") else { return nil }
        var fields: [String: String] = [:], key = "", value = "", isKey = true, isEscaped = false
        for character in code.dropFirst(5) {
            if isEscaped {
                value.append(character)
                isEscaped = false
            } else if character == "\\" {
                isEscaped = true
            } else if isKey, character == ":" {
                isKey = false
            } else if character == ";" {
                if !key.isEmpty { fields[key.uppercased()] = value }
                (key, value, isKey) = ("", "", true)
            } else if isKey {
                key.append(character)
            } else {
                value.append(character)
            }
        }
        guard let name = fields["S"], !name.isEmpty else { return nil }
        self.init(name: name, password: fields["P"] ?? "")
    }

    var code: String {
        func escape(_ text: String) -> String { text.reduce(into: "") { $0 += #"\;,:""#.contains($1) ? "\\\($1)" : "\($1)" } }
        return "WIFI:T:\(password.isEmpty ? "nopass" : "WPA");S:\(escape(name));P:\(escape(password));;"
    }
}

/// The two or three lines at the bottom of a passport or ID card, which also unlock its chip.
struct TravelDocumentKey: Equatable, Sendable {
    var number = ""
    /// Year, month and day as six digits.
    var birth = ""
    var expiry = ""

    /// With the check digits the chip expects.
    var value: String? {
        let number = self.number.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard !number.isEmpty, [birth, expiry].allSatisfy({ $0.count == 6 && $0.allSatisfy(\.isNumber) }) else { return nil }
        let padded = number.padding(toLength: max(9, number.count), withPad: "<", startingAt: 0)
        return [padded, birth, expiry].map { $0 + String(Self.check($0)) }.joined()
    }

    init(number: String = "", birth: String = "", expiry: String = "") {
        (self.number, self.birth, self.expiry) = (number, birth, expiry)
    }

    /// Finds the lines in what the camera read. Wrong readings fail their check digits, so they are never used.
    init?(lines: [String]) {
        let rows = lines.flatMap { $0.split(separator: "\n") }.map { Array($0.uppercased().filter { !$0.isWhitespace }.replacing("«", with: "<<")) }
        func field(_ row: [Character], _ start: Int, _ length: Int, digits: Bool = false) -> String? {
            guard row.count > start + length else { return nil }
            var text = String(row[start..<start + length])
            // Cameras mix these up, and dates only have digits.
            if digits { for (wrong, right) in [("O", "0"), ("I", "1"), ("S", "5"), ("B", "8"), ("Z", "2")] { text = text.replacing(wrong, with: right) } }
            let digit = row[start + length] == "O" ? "0" : row[start + length]
            return digit.wholeNumberValue == Self.check(text) || (digit == "<" && text.allSatisfy { $0 == "<" }) ? text : nil
        }
        // Passports: two lines of 44. Older and smaller documents: two of 36. The second one has everything.
        for row in rows where row.count == 44 || row.count == 36 {
            if let number = field(row, 0, 9), let birth = field(row, 13, 6, digits: true), let expiry = field(row, 21, 6, digits: true) {
                self.init(number: number.replacing("<", with: ""), birth: birth, expiry: expiry)
                return
            }
        }
        // ID cards: three lines of 30.
        for (first, second) in zip(rows, rows.dropFirst()) where first.count == 30 && second.count == 30 {
            if let number = field(first, 5, 9), let birth = field(second, 0, 6, digits: true), let expiry = field(second, 8, 6, digits: true) {
                self.init(number: number.replacing("<", with: ""), birth: birth, expiry: expiry)
                return
            }
        }
        return nil
    }

    static func check(_ text: String) -> Int {
        text.enumerated().reduce(0) { sum, item in
            let value = item.element.isNumber ? item.element.wholeNumberValue! : item.element == "<" ? 0 : Int(item.element.asciiValue ?? 55) - 55
            return sum + value * [7, 3, 1][item.offset % 3]
        } % 10
    }
}
