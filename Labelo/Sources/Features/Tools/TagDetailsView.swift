import SwiftUI

/// Everything a phone can learn about a tag, for people who want the technical side.
struct TagDetailsView: View {
    let report: TagReport

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                ShareLink(item: report.fullText) {
                    Label("Share these details", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.big(.outlined))

                heading("Chip")
                ForEach(report.facts) { fact($0.title, $0.value) }

                if !report.rawRecords.isEmpty { heading("Records") }
                ForEach(Array(report.rawRecords.enumerated()), id: \.offset) { index, record in
                    fact("Record \(index + 1)", record, isCode: true)
                }

                if !report.memory.isEmpty {
                    heading("Memory")
                    Text(report.memory.joined(separator: "\n"))
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(20)
        }
        .background(Theme.paper)
        .navigationTitle("Technical details")
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.title.weight(.bold))
            .accessibilityAddTraits(.isHeader)
    }

    private func fact(_ title: String, _ value: String, isCode: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(value)
                .font(isCode ? .body.monospaced() : .title3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What the kinds of tags are, and what an iPhone can do with each.
struct TagKindsView: View {
    private struct Kind: Identifiable {
        let name: String
        let chips: String
        let use: String
        let phone: String
        var id: String { name }
    }

    private let kinds = [
        Kind(name: "Type 2", chips: "NTAG213 holds 144 bytes, NTAG215 holds 504 and NTAG216 holds 888. NTAG210 and the small MIFARE Ultralight hold 48. NTAG212 and the larger Ultralight EV1 hold 128. There are also NTAG213 TagTamper, NTAG223 and 224 DNA, and Ultralight Nano and AES.",
             use: "Stickers, cards and key rings. The best choice for most things.", phone: "Reads, writes, erases and locks. Also passwords, a scan counter and a genuine-chip check, on the chips that have them."),
        Kind(name: "Type 3", chips: "FeliCa and FeliCa Lite-S, by Sony.",
             use: "Travel and payment cards, mostly in Japan.", phone: "Reads the details. Writes only to those set up for NFC records."),
        Kind(name: "Type 4", chips: "MIFARE DESFire EV1, EV2 and EV3, and NTAG 424 DNA.",
             use: "Secure cards, tickets and proof that something is genuine.", phone: "Reads the details. Writes only to those set up for NFC records."),
        Kind(name: "Type 5", chips: "ICODE SLI, SLIX, SLIX2, DNA and 3, by NXP. ST25TV and ST25DV, by STMicroelectronics. Tag-it, by Texas Instruments. my-d, by Infineon.",
             use: "Library books, factories and tags read from further away.", phone: "Reads, writes, erases and locks."),
        Kind(name: "Type 1", chips: "Topaz.", use: "Older stickers, now rare.", phone: "Labelo can’t read these."),
        Kind(name: "MIFARE Classic", chips: "Classic 1K and 4K.",
             use: "Older door and travel cards. It isn’t a standard NFC type.", phone: "iPhone can’t read these. Avoid them."),
        Kind(name: "Bank cards and passports", chips: "Secure chips that keep their contents private.",
             use: "Paying and travelling.", phone: "Labelo doesn’t read these."),
        Kind(name: "125 kHz fobs", chips: "EM4100, HID Prox and T5577.",
             use: "Older door fobs. They use a different radio, not NFC.", phone: "iPhone can’t read these.")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                ForEach(kinds) { kind in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(kind.name)
                            .font(.title.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Text(kind.use).font(.title3)
                        Text(kind.chips).font(.title3)
                        Text(kind.phone).font(.title3.weight(.bold))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                TagShopOffer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Theme.ink)
            .padding(20)
        }
        .background(Theme.paper)
        .navigationTitle("Kinds of tags")
    }
}
