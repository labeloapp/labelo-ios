import ComposableArchitecture
import SwiftUI

// MARK: Secret note

extension SecretNote: Identifiable { var id: Data { record } }

struct SecretNoteView: View {
    /// A note already read, waiting for its password.
    @State var note: SecretNote?
    @State private var run = ToolRun()
    @State private var words = ""
    @State private var password = ""
    @State private var opened: String?
    @State private var asksToReplace = false
    @Dependency(\.nfcSession) private var nfc

    var body: some View {
        ToolPage(
            title: "Secret note",
            purpose: note == nil ? "The words are encrypted with a password before they go on the tag. Anyone else who scans it sees nothing useful." : "Type the password to read this note.",
            run: run
        ) {
            SecretField(title: "Password", text: $password)
            if let note {
                if let opened { Fact("The note says", opened) }
                Button(run.isWorking ? "Unlocking…" : "Unlock") { unlock(note) }
                    .buttonStyle(.big(.filled))
                    .disabled(password.isEmpty || run.isWorking)
                Button("Write a new one") { (self.note, opened, password) = (nil, nil, "") }.buttonStyle(.words)
            } else {
                EntryField(title: "What to keep secret", text: $words, sample: "A door code, a recovery phrase…", lines: 3...10)
                Text("Choose a long password and remember it. Without it the words are gone for good. A long note needs an NTAG215 or NTAG216.").font(.body)
                ScanButton(title: "Encrypt and write", run: run) { write(replacing: false) }.disabled(words.isEmpty || password.count < 6)
                if case .occupied = run.problem {
                    Button("Replace what it says") { write(replacing: true) }.buttonStyle(.big(.outlined))
                }
                ScanButton(title: "Read a secret note", run: run, kind: .outlined, action: read)
            }
        }
        .onDisappear { (opened, password) = (nil, "") }
    }

    private func write(replacing: Bool) {
        run { [words, password] in
            // The slow part comes first, so the tag is only needed for a moment.
            let note = try await Task.detached { try SecretNote.lock(words, password: password) }.value
            guard let payload = LabelAction.secret(note).payload, let message = TagCodec.message(for: Tag(name: "Secret note", payload: payload)) else {
                throw NFCProblem.writeNotConfirmed
            }
            try await nfc.open("Hold the top of your iPhone on the tag.") { try await $0.write(LiveNFCSession.bytes(of: message), replacing: replacing) }
            self.words = ""
            self.password = ""
            return "The secret is on the tag."
        }
    }

    private func read() {
        run {
            guard let action = ResultFeature.State(content: try await nfc.read(), isKept: true).action, case .secret(let note) = action else {
                throw NFCProblem.other(title: "There is no secret note here", advice: "Labelo reads notes that were encrypted with Labelo.")
            }
            self.note = note
            return nil
        }
    }

    private func unlock(_ note: SecretNote) {
        opened = nil
        run { [password] in
            guard let words = await Task.detached(operation: { note.open(password: password) }).value else {
                throw NFCProblem.other(title: "That password didn’t work", advice: "Capital letters matter. Try again.")
            }
            opened = words
            return "Unlocked."
        }
    }
}

// MARK: A link the chip stamps

struct StampView: View {
    @State private var run = ToolRun()
    @State private var address = ""
    @Dependency(\.nfcSession) private var nfc

    var body: some View {
        ToolPage(
            title: "Link that counts scans",
            purpose: "The chip adds its serial number and how often it was scanned to the end of your link. Your website can tell tags apart and see which are used.",
            run: run
        ) {
            EntryField(title: "Web address", text: $address, sample: "example.com/menu", keyboard: .URL)
            Text("Your website gets it as nfc=04A1B2C3D4E5F6x00002A: the serial number, an x, then the count in base 16. For NTAG213, 215 and 216.").font(.body)
            ScanButton(title: "Write the link", run: run) { write(replacing: false) }.disabled(url == nil)
            if case .occupied = run.problem {
                Button("Replace what it says") { write(replacing: true) }.buttonStyle(.big(.outlined))
            }
            Divider()
            Text("Before you write anything else on the tag, turn this off. Otherwise the chip types over it.").font(.title3)
            ScanButton(title: "Turn it off", run: run, kind: .outlined) {
                run {
                    try await nfc.open("Hold the top of your iPhone on the tag.") { link in
                        guard link.kind == .type2 else { throw NFCProblem.tagNotSupported }
                        try await TagChanger(send: link.send).stopStamping()
                    }
                    return "The chip no longer adds anything."
                }
            }
        }
    }

    private var url: URL? {
        guard case .url(let url) = Tag.payload(fromDetails: address.contains("://") ? address : "https://" + address), url.fragment() == nil else { return nil }
        return URL(string: url.absoluteString + (url.query() == nil ? "?" : "&") + "nfc=" + TagChanger.stamp)
    }

    private func write(replacing: Bool) {
        guard let url else { return }
        run {
            try await nfc.open("Hold the top of your iPhone on the tag. Keep still until it buzzes.") { link in
                guard link.kind == .type2 else { throw NFCProblem.tagNotSupported }
                let changer = TagChanger(send: link.send)
                // An old stamp would change the new link while it is being checked.
                try await changer.stopStamping()
                guard let message = TagCodec.link(url) else { throw NFCProblem.writeNotConfirmed }
                try await link.write(message, replacing: replacing)
                try await changer.stampLink()
            }
            return "The link is on the tag, and it counts."
        }
    }
}

// MARK: 3D printing

struct FilamentView: View {
    @State private var run = ToolRun()
    @State private var spool = Filament()
    @State private var found: Filament?
    @State private var color = Color.orange
    @State private var numbers: [String: String] = ["weight": "1000", "nozzle low": "200", "nozzle high": "220", "bed low": "50", "bed high": "60"]
    @Dependency(\.nfcSession) private var nfc

    var body: some View {
        ToolPage(
            title: "3D printing spool", purpose: "Reads and writes OpenPrintTag, the open format for filament and resin that Prusa started.", run: run
        ) {
            ScanButton(title: "Read a spool", run: run, action: read)
            if let found {
                HStack(spacing: 14) {
                    if let color = found.color.map({ [UInt8]($0) }) {
                        Circle()
                            .fill(Color(red: Double(color[0]) / 255, green: Double(color[1]) / 255, blue: Double(color[2]) / 255))
                            .strokeBorder(Theme.ink, lineWidth: 2)
                            .frame(width: 44, height: 44)
                            .accessibilityHidden(true)
                    }
                    Text(found.title).font(.title2.weight(.bold))
                }
                ForEach(found.facts, id: \.title) { Fact($0.title, $0.value) }
            }
            Divider()
            Text("Write a spool").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            EntryField(title: "Brand", text: $spool.brand, sample: "Prusament")
            EntryField(title: "Name", text: $spool.name, sample: "Galaxy Black")
            Picker("Material", selection: $spool.material) { ForEach(Filament.materials, id: \.id) { Text($0.name) } }
                .pickerStyle(.navigationLink)
                .font(.title3)
                .frame(minHeight: 44)
            ColorPicker("Color", selection: $color, supportsOpacity: false).font(.title3).frame(minHeight: 44)
            number("Weight in grams", "weight")
            number("Lowest nozzle temperature, °C", "nozzle low")
            number("Highest nozzle temperature, °C", "nozzle high")
            number("Lowest bed temperature, °C", "bed low")
            number("Highest bed temperature, °C", "bed high")
            ScanButton(title: "Write to tag", run: run, kind: .outlined) { write(replacing: false) }
            if case .occupied = run.problem {
                Button("Replace what it says") { write(replacing: true) }.buttonStyle(.big(.outlined))
            }
            Text("Printers with an OpenPrintTag reader need an ICODE SLIX2 tag. Phones also read the format from other tags.").font(.body)
        }
    }

    private func number(_ title: String, _ key: String) -> some View {
        EntryField(title: title, text: Binding { numbers[key] ?? "" } set: { numbers[key] = $0 }, keyboard: .numberPad)
    }

    private func range(_ name: String) -> ClosedRange<Int>? {
        guard let low = numbers[name + " low"].flatMap(Int.init), let high = numbers[name + " high"].flatMap(Int.init), low <= high else { return nil }
        return low...high
    }

    private func read() {
        found = nil
        run {
            guard let action = ResultFeature.State(content: try await nfc.read(), isKept: true).action, case .filament(let spool) = action else {
                throw NFCProblem.other(title: "This isn’t an OpenPrintTag", advice: "Some brands use a format of their own, which only their printers read.")
            }
            found = spool
            return "Spool read."
        }
    }

    private func write(replacing: Bool) {
        var new = spool
        (new.weight, new.print, new.bed, new.diameter) = (numbers["weight"].flatMap(Int.init), range("nozzle"), range("bed"), 1.75)
        var (red, green, blue) = (CGFloat.zero, CGFloat.zero, CGFloat.zero)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
        new.color = Data([red, green, blue].map { UInt8(max(0, min(1, $0)) * 255) })
        run { [new] in
            guard let message = TagCodec.record(Filament.recordType, new.record) else { throw NFCProblem.writeNotConfirmed }
            try await nfc.open("Hold the top of your iPhone on the tag.") { try await $0.write(message, replacing: replacing) }
            return "\(new.title) is on the tag."
        }
    }
}
