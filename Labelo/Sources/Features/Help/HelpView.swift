import ComposableArchitecture
import SwiftUI

@Reducer
struct HelpFeature {
    @ObservableState
    struct State: Equatable {}
    enum Action { case doneTapped }
    var body: some Reducer<State, Action> { EmptyReducer() }
}

struct HelpView: View {
    let store: StoreOf<HelpFeature>

    var body: some View {
        NavigationStack {
            HelpText()
                .toolbar { Button("Done") { store.send(.doneTapped) } }
        }
    }
}

struct HelpText: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                part("Get some tags", """
                    Shops sell NFC stickers as NTAG213, NTAG215 or NTAG216. The small NTAG213 holds a link or a \
                    Wi-Fi password. The others hold more. NTAG215 suits almost everything.
                    """)
                TagShopOffer()
                part("Know where to hold it", """
                    The reader is at the top edge of your iPhone, on the back. \
                    Rest that edge on the tag and keep still until it buzzes.
                    """)
                part("Keep tags off metal", """
                    Metal blocks ordinary tags. For a laptop, a fridge or a tin, buy tags made for metal.
                    """)
                part("Let any phone use it", """
                    Links, numbers, contacts and places open on other phones without Labelo. \
                    An iPhone shows a notification when it is unlocked and near the tag.
                    """)
                part("Scan without opening Labelo first", """
                    Say “Scan with Labelo” to Siri, or choose Scan a tag for the Action button in the Settings app. \
                    There is also a widget, and a button for Control Center.
                    """)
                part("Make it do more", """
                    Under Tools, After every scan can open links, run a shortcut or send each scan to a web address.
                    """)
                part("Keep others from changing it", """
                    Under Tools, a password can be taken off again. Lock forever can’t be undone.
                    """)
                part("With VoiceOver", """
                    Double tap with two fingers to scan. When a tag is open, the same gesture reads it again.
                    """)
            }
            .foregroundStyle(Theme.ink)
            .padding(20)
        }
        .background(Theme.paper)
        .navigationTitle("Getting started")
    }

    private func part(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.title3)
        }
    }
}
