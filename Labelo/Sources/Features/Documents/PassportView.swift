import AVFoundation
import NFCPassportReader
import SwiftUI
import VisionKit

struct PassportView: View {
    private struct Holder {
        var picture: UIImage?
        var facts: [(title: String, value: String)]
    }

    @State private var run = ToolRun()
    @State private var key = TravelDocumentKey()
    @State private var holder: Holder?
    @State private var isScanning = false
    @State private var needsCamera = false

    var body: some View {
        ToolPage(
            title: "Passport or ID card",
            purpose: "Reads the chip in passports and many ID cards. The lines with < signs on the document are the key to it. Nothing is saved or sent.", run: run
        ) {
            if let holder {
                if let picture = holder.picture {
                    Image(uiImage: picture).resizable().scaledToFit().frame(maxHeight: 260).clipShape(.rect(cornerRadius: 16)).accessibilityLabel("Photo from the chip")
                }
                ForEach(holder.facts, id: \.title) { Fact($0.title, $0.value) }
                Button("Forget this document") { (self.holder, key) = (nil, TravelDocumentKey()) }.buttonStyle(.big(.outlined))
            } else {
                if DataScannerViewController.isSupported {
                    Button("Read the lines with the camera", systemImage: "text.viewfinder") {
                        Task { if await AVCaptureDevice.requestAccess(for: .video) { isScanning = true } else { needsCamera = true } }
                    }
                    .buttonStyle(.big(key.value == nil ? .filled : .outlined))
                }
                if needsCamera { Text("Labelo can’t use the camera. You can type the three things below instead.").font(.title3.weight(.semibold)) }
                EntryField(title: "Document number", text: $key.number, sample: "L898902C3", keyboard: .asciiCapable)
                EntryField(title: "Date of birth, as year, month, day", text: $key.birth, sample: "740812", keyboard: .numberPad)
                EntryField(title: "Valid until, as year, month, day", text: $key.expiry, sample: "320415", keyboard: .numberPad)
                ScanButton(title: "Read the chip", run: run, action: read).disabled(key.value == nil)
                Text("Close the passport and lay your iPhone on the front cover. Keep both still for up to twenty seconds. Some passports have the chip in the back cover or the photo page.").font(.body)
            }
        }
        .fullScreenCover(isPresented: $isScanning) {
            LiveScanner(kind: .documentLines) { code in
                let parts = code.text.components(separatedBy: "\n")
                if parts.count == 3 { key = TravelDocumentKey(number: parts[0], birth: parts[1], expiry: parts[2]) }
            }
        }
        // Someone else's hands are often next.
        .onDisappear { if !isScanning { (holder, key) = (nil, TravelDocumentKey()) } }
    }

    private func read() {
        guard let value = key.value else { return }
        run {
            do {
                let passport = try await PassportReader().readPassport(accessKey: .mrz(value), tags: [.COM, .SOD, .DG1, .DG2, .DG11, .DG12, .DG14, .DG15]) { message in
                    switch message {
                    case .requestPresentPassport: "Lay your iPhone on the closed passport or the card."
                    case .successfulRead: "Done."
                    case .error: "That didn’t work."
                    default: "Reading. Keep still…"
                    }
                }
                holder = Self.describe(passport)
                return "Chip read."
            } catch let error as NFCPassportReaderError {
                throw Self.problem(error)
            }
        }
    }

    private static func describe(_ passport: NFCPassportModel) -> Holder {
        func date(_ text: String) -> String {
            guard text.count == 6 else { return text }
            let digits = Array(text)
            return "\(String(digits[4...5])).\(String(digits[2...3])).\(String(digits[0...1])) (day.month.year)"
        }
        var facts: [(String, String)] = [
            ("Name", "\(passport.firstName) \(passport.lastName)".replacing("<", with: " ").trimmingCharacters(in: .whitespaces)),
            ("Document number", passport.documentNumber), ("Nationality", passport.nationality), ("Issued by", passport.issuingAuthority),
            ("Date of birth", date(passport.dateOfBirth)), ("Valid until", date(passport.documentExpiryDate)), ("Sex", passport.gender)
        ]
        if let place = passport.placeOfBirth { facts.append(("Place of birth", place)) }
        if let number = passport.personalNumber { facts.append(("Personal number", number)) }
        facts.append(("Unchanged since it was issued", passport.passportDataNotTampered ? "Yes, everything matches the chip’s own list" : "Couldn’t be confirmed"))
        let isOriginal = passport.activeAuthenticationPassed || passport.chipAuthenticationStatus == .success
        facts.append(("Original chip", isOriginal ? "Yes, not a copy" : "This chip can’t prove it"))
        facts.append(("Issuer", "Not checked. That needs a list of certificates from each country, so don’t use this to decide whether a document is real."))
        return Holder(picture: passport.passportImage, facts: facts.filter { !$0.1.isEmpty && $0.1 != "?" }.map { (title: $0.0, value: $0.1) })
    }

    private static func problem(_ error: NFCPassportReaderError) -> NFCProblem {
        switch error {
        case .UserCanceled: .cancelled
        case .InvalidMRZKey: .other(title: "The chip didn’t accept the key", advice: "Check the document number and both dates. The letter O and the number 0 look alike.")
        case .NFCNotSupported: .tagNotSupported
        case .MoreThanOneTagFound: .other(title: "There are two chips here", advice: "Move other cards away and try again.")
        case .TagNotValid: .other(title: "This isn’t a passport chip", advice: "Look for the small gold chip symbol on the cover.")
        default: .movedAway
        }
    }
}
