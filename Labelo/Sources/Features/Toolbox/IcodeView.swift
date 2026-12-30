import ComposableArchitecture
import SwiftUI

struct IcodeView: View {
    private enum Job: String, CaseIterable, Identifiable {
        case alarmOff, alarmOn, family, protect, open, password
        var id: Self { self }
        var title: String {
            switch self {
            case .alarmOff: "Turn the shop alarm off"
            case .alarmOn: "Turn the shop alarm on"
            case .family: "Set the family number (AFI)"
            case .protect: "Ask for a password to change it"
            case .open: "Stop asking for a password"
            case .password: "Change the write password"
            }
        }
    }

    @State private var run = ToolRun()
    @State private var facts: [(title: String, value: String)] = []
    @State private var family = ""
    @State private var password = "00000000"
    @State private var newPassword = ""
    @State private var confirming: Job?
    @Dependency(\.nfcSession) private var nfc

    var body: some View {
        ToolPage(
            title: "ICODE", purpose: "ICODE SLIX and SLIX2 are the flat tags in library books and on clothes. They work from further away than other tags.", run: run
        ) {
            ScanButton(title: "Check a tag", run: run, action: check)
            ForEach(facts, id: \.title) { Fact($0.title, $0.value) }
            Divider()
            Text("Change a tag of your own").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            EntryField(title: "Write password, eight digits or A to F", text: $password, sample: "00000000", keyboard: .asciiCapable)
            EntryField(title: "New password", text: $newPassword, sample: "1A2B3C4D", keyboard: .asciiCapable)
            EntryField(title: "Family number, two digits or A to F", text: $family, sample: "00", keyboard: .asciiCapable)
            ForEach(Job.allCases) { job in
                Button(job.title) { confirming = job }
                    .buttonStyle(.big(.outlined))
                    .disabled(run.isWorking || !isReady(job))
            }
        }
        .alert(confirming?.title ?? "", isPresented: Binding { confirming != nil } set: { if !$0 { confirming = nil } }, presenting: confirming) { job in
            Button("Change the tag") { change(job) }
            Button("Leave it", role: .cancel) {}
        } message: { _ in
            Text("Only change tags that belong to you. A forgotten password can’t be recovered.")
        }
    }

    private func code(_ text: String, _ bytes: Int) -> Data? { Data(hexText: text).flatMap { $0.count == bytes ? $0 : nil } }

    private func isReady(_ job: Job) -> Bool {
        switch job {
        case .alarmOn, .alarmOff: true
        case .family: code(family, 1) != nil
        case .protect, .open: code(password, 4) != nil
        case .password: code(password, 4) != nil && code(newPassword, 4) != nil
        }
    }

    private static func tag(_ link: TagLink) throws -> IcodeTag {
        guard link.kind == .type5, link.serial.starts(with: [0xE0, 0x04]) else {
            throw NFCProblem.other(title: "This isn’t an ICODE tag", advice: "They are often square, thin and sewn or stuck inside things. Try the middle of the square.")
        }
        return IcodeTag(custom: link.custom)
    }

    private func check() {
        facts = []
        run {
            facts = try await nfc.use { link in
                let tag = try Self.tag(link)
                let isGenuine = await tag.signature().map { ChipSignature.isGenuineIcode(serial: link.serial, signature: $0) }
                return [
                    ("Kind", ChipNames.type5(serial: link.serial) ?? "ICODE"), ("Serial number", link.serialText),
                    ("Shop alarm", await tag.isAlarmOn() ? "On" : "Off"),
                    ("Maker’s signature", isGenuine == nil ? "This kind has none" : isGenuine == true ? "Genuine, signed by NXP" : "Couldn’t be confirmed")
                ]
            }
            return "Tag checked."
        }
    }

    private func change(_ job: Job) {
        let old = code(password, 4) ?? Data(count: 4), new = code(newPassword, 4), number = code(family, 1)?.first
        run {
            try await nfc.open("Hold the top of your iPhone on the tag.") { link in
                let tag = try Self.tag(link)
                switch job {
                case .alarmOn: try await tag.make(.alarm(true))
                case .alarmOff: try await tag.make(.alarm(false))
                case .family: if let number { try await link.writeFamily(number) }
                case .protect: try await tag.make(.protect(true, password: old))
                case .open: try await tag.make(.protect(false, password: old))
                case .password: if let new { try await tag.make(.password(.write, old: old, new: new)) }
                }
            }
            return "The tag is changed."
        }
    }
}
