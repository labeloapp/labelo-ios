import SwiftUI

/// Where people can buy tags. The link opens Labelo's own page, which leads to the shop.
/// Never put an Amazon affiliate address here: Amazon only allows those in apps it has approved.
enum TagShop {
    static let url = URL(string: "https://labelo.supersonicbyte.com/tags")!
    /// Shown wherever the link is, because the page earns a commission.
    static let note: LocalizedStringKey = "Labelo may earn a commission. You pay the same."
}

/// Opens the page outside Labelo. Amazon doesn’t allow its pages inside other apps, and the page leads there.
struct TagShopLink<Label: View>: View {
    @ViewBuilder let label: Label
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { openURL(TagShop.url) } label: { label }
            .accessibilityRemoveTraits(.isButton)
            .accessibilityAddTraits(.isLink)
            .accessibilityHint("Opens a web page outside Labelo.")
    }
}

struct TagShopNote: View {
    var body: some View {
        Text(TagShop.note)
            .font(.body)
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The link with its note, for the end of a screen or an empty one.
struct TagShopOffer: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TagShopLink { Label("Buy NFC tags", systemImage: "cart.fill") }.buttonStyle(.big(.outlined))
            TagShopNote()
        }
    }
}

/// Offers new tags after a problem that only another tag solves, and shows nothing after any other.
struct TagShopRemedy: View {
    let problem: NFCProblem?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if problem?.needsAnotherTag == true {
            VStack(alignment: .leading, spacing: 4) {
                TagShopLink { Label("Buy NFC tags", systemImage: "cart.fill") }
                    .buttonStyle(.words)
                    // In line with the words above, unless it needs the whole width.
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                TagShopNote()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension NFCProblem {
    var needsAnotherTag: Bool {
        switch self {
        case .tagNotSupported, .readOnly, .tooLong, .settingsLocked: true
        default: false
        }
    }
}
