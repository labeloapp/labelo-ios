import ComposableArchitecture
import SwiftUI

/// Links on NTAG 424 DNA chips. The chip signs each scan, so a photo or a copy of the link gives itself away.
struct SecureLinkView: View {
    /// Both keys of one chip, kept under its serial number.
    private struct Keys {
        let owner: Data, link: Data
        static func saved(for serial: String) -> Keys? {
            guard let data = KeyStore.load("secure-tag-" + serial), let owner = data.at(0, 16), let link = data.at(16, 16) else { return nil }
            return Keys(owner: owner, link: link)
        }
        func save(for serial: String) throws { try KeyStore.save(owner + link, as: "secure-tag-" + serial) }
    }

    private struct Found: Equatable {
        var genuine: Bool?
        var details: SecureTag.Details
        var linkKey: String?
    }

    @State private var run = ToolRun()
    @State private var address = ""
    @State private var found: Found?
    @State private var asksToReset = false
    @Dependency(\.nfcSession) private var nfc
    @Dependency(\.systemActions) private var system

    var body: some View {
        ToolPage(
            title: "Link nobody can copy",
            purpose: "An NTAG 424 DNA chip adds a new signature to its link on every scan. Labelo can tell a real scan from a copied link.",
            run: run
        ) {
            ScanButton(title: "Check a tag", run: run, action: check)
            if let found { facts(found) }
            Divider()
            Text("Set one up").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            EntryField(title: "Web address", text: $address, sample: "example.com/item/5", keyboard: .URL)
            Text("Labelo makes new keys for the chip and keeps them on this iPhone. Without them nobody can change the tag. If you delete Labelo, they are gone.")
                .font(.body)
            ScanButton(title: "Write the link and lock it with new keys", run: run, kind: .outlined, action: setUp)
                .disabled(template == nil)
            Button("Back to factory settings", role: .destructive) { asksToReset = true }.buttonStyle(.words)
        }
        .alert("Remove the link and the keys from this tag?", isPresented: $asksToReset) {
            Button("Reset the tag", role: .destructive, action: reset)
            Button("Leave it", role: .cancel) {}
        } message: {
            Text("It works for tags set up on this iPhone. Anyone can write on the tag afterwards.")
        }
    }

    private var template: SecureTag.Template? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return SecureTag.Template(text.contains("://") ? text : "https://" + text)
    }

    @ViewBuilder
    private func facts(_ found: Found) -> some View {
        if let genuine = found.genuine {
            Fact("Chip", genuine ? "Genuine, signed by NXP" : "Not signed by NXP. It may be a copy.")
        }
        if let signs = found.details.signsLink { Fact("Signs its link", signs ? "Yes" : "No") }
        if let scans = found.details.scans { Fact("Scans so far", scans.formatted()) }
        if let key = found.linkKey {
            Fact("Key for your website", key)
            Button("Copy the key", systemImage: "doc.on.doc") { Task { await system.copy(key) } }.buttonStyle(.big(.outlined))
            Text("Your website needs this key to check scans. The link carries the serial number and counter in “e” and the signature in “c”.").font(.body)
        }
    }

    private func check() {
        found = nil
        run {
            let (now, words): (Found, String) = try await nfc.use { link in
                guard link.kind == .smartCard else { throw Self.wrongChip }
                // Read the link first, which is the scan being checked.
                let contents = try? await link.contents()
                let details = try await SecureTag(send: link.send).details()
                let serial = link.serialText, keys = Keys.saved(for: serial)
                var found = Found(details: details)
                found.genuine = details.signature.map { SecureSignature.isGenuine(serial: link.serial, signature: $0) }
                found.linkKey = keys?.link.hex.replacingOccurrences(of: " ", with: "")
                guard case .content(.url(let url), _) = contents?.result, details.signsLink == true else {
                    return (found, "This tag doesn’t have a signed link.")
                }
                guard let keys else { return (found, "The link is signed, but this iPhone doesn’t have its key.") }
                guard let scan = SecureTag.check(url, key: keys.link), scan.serial == serial else {
                    return (found, "The signature is wrong. This may be a copy.")
                }
                return (found, "The signature is right. This is scan number \(scan.count).")
            }
            found = now
            return words
        }
    }

    private func setUp() {
        guard let template else { return }
        found = nil
        run {
            try await nfc.open("Hold the top of your iPhone on the tag. Keep still until it buzzes.") { link in
                guard link.kind == .smartCard else { throw Self.wrongChip }
                let tag = SecureTag(send: link.send), serial = link.serialText
                let saved = Keys.saved(for: serial)
                let new = saved ?? Keys(owner: .random(16), link: .random(16))
                // A set up that stopped part way may have changed one key and not the other.
                let owner = try await tag.key(SecureTag.ownerKey, from: [saved?.owner, SecureTag.factoryKey])
                let old = try await tag.key(SecureTag.linkKey, from: [saved?.link, SecureTag.factoryKey])
                // Saved before anything changes, so the chip never has a key nobody knows.
                try new.save(for: serial)
                try await tag.setUp(template, owner: owner, newOwner: new.owner, link: old, newLink: new.link)
            }
            return "The link is on the tag. Check it to see the first signature."
        }
    }

    private func reset() {
        found = nil
        run {
            try await nfc.open("Hold the top of your iPhone on the tag. Keep still until it buzzes.") { link in
                guard link.kind == .smartCard else { throw Self.wrongChip }
                let tag = SecureTag(send: link.send), saved = Keys.saved(for: link.serialText)
                let owner = try await tag.key(SecureTag.ownerKey, from: [saved?.owner, SecureTag.factoryKey])
                let old = try await tag.key(SecureTag.linkKey, from: [saved?.link, SecureTag.factoryKey])
                try await tag.reset(owner: owner, link: old)
                KeyStore.delete("secure-tag-" + link.serialText)
            }
            return "The tag is as it was when it was new."
        }
    }

    private static let wrongChip = NFCProblem.other(
        title: "This isn’t an NTAG 424 DNA", advice: "Shops sell them under that name, or as NTAG 424 DNA TagTamper. Ordinary stickers can’t sign their link."
    )
}
