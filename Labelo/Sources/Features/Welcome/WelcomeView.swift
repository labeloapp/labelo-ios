import ComposableArchitecture
import SwiftUI

struct WelcomeView: View {
    let store: StoreOf<WelcomeFeature>
    @AccessibilityFocusState private var isHeadingFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize

    var body: some View {
        Group {
            switch store.step {
            case .practice: practice
            case .answer: answer
            case .voice: voice
            case .start: start
            }
        }
        .transition(.opacity)
        .animation(reduceMotion ? nil : Theme.focusing, value: store.step)
        .onChange(of: store.step) { _, _ in
            isHeadingFocused = false
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                isHeadingFocused = true
            }
        }
    }

    // MARK: Try it

    private var practice: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 20) {
                    skip
                    Text("One touch, and a tag does the rest.")
                        .font(.title.weight(.heavy))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    OrbButton { store.send(.lightTapped) } words: {
                        Text("Try a\nscan")
                            .font(.system(.largeTitle, weight: .heavy))
                            .scaleEffect(typeSize.isAccessibilitySize ? 1 : 1.45)
                            .minimumScaleFactor(0.5)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 60)
                    }
                    .frame(height: max(260, geometry.size.height * (typeSize.isAccessibilitySize ? 0.45 : 0.62)))
                    .accessibilityLabel("Try a scan")
                    .accessibilityHint("Shows what a tag can do. You don’t need one.")
                    .accessibilityInputLabels(["Try a scan", "Scan"])
                    Text("Tags are small NFC stickers. They can hold a link, a Wi-Fi password, a contact and much more. Touch the light to scan one.")
                        .font(.title3.weight(.medium))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .accessibilityAction(.magicTap) { store.send(.lightTapped) }
    }

    /// Looks just like a real answer, so the first real one is already familiar.
    private var answer: some View {
        page(.onLabel) {
            VStack(alignment: .leading, spacing: 20) {
                HeroText(WelcomeFeature.sample.name)
                Text(WelcomeFeature.sample.details).font(.title.weight(.medium))
            }
            .comesIntoFocus()
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($isHeadingFocused)
            Text("With a real tag, hold the top of your iPhone on it until it buzzes. Most links open on other phones too, without Labelo.")
                .font(.title2.weight(.medium))
        } actions: {
            Button("Next") { store.send(.nextTapped) }.buttonStyle(.big(.onLabel))
        }
        .foregroundStyle(.white)
        .background(Theme.focus.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.success, trigger: true, condition: { _, _ in true })
    }

    // MARK: Make it yours

    private var voice: some View {
        page {
            skip
            heading("Should Labelo read tags aloud?")
            VStack(spacing: 12) {
                ChoiceButton(title: "Yes, read them aloud", isChosen: store.readsAloud == true) { store.send(.readAloudTapped(true)) }
                    .accessibilityHint("Plays a sample.")
                ChoiceButton(title: "No, just show them", isChosen: store.readsAloud == false) { store.send(.readAloudTapped(false)) }
            }
            Text("You can change this in Settings.").font(.title3)
        } actions: {
            Button("Next") { store.send(.nextTapped) }.buttonStyle(.big(.filled))
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
    }

    private var start: some View {
        page {
            heading("What first?")
            Text("Labelo reads and writes tags, checks travel cards, passports and Amiibo, scans QR codes, and more. It’s all under Tools.")
                .font(.title2.weight(.medium))
            VStack(alignment: .leading, spacing: 8) {
                TagShopLink { Label("Buy NFC tags", systemImage: "cart.fill") }
                    .buttonStyle(.words)
                    // In line with the words above, unless it needs the whole width.
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                TagShopNote()
            }
            if typeSize.isAccessibilitySize || verticalSize == .compact { otherEndings }
        } actions: {
            Button("Scan a tag or card") { store.send(.finished(.scan)) }.buttonStyle(.big(.filled))
            if !typeSize.isAccessibilitySize, verticalSize != .compact { otherEndings }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
    }

    private var otherEndings: some View {
        VStack(spacing: 12) {
            Button("Write a tag") { store.send(.finished(.makeLabel)) }.buttonStyle(.big(.outlined))
            Button("I don’t have a tag yet") { store.send(.finished(.learnAboutTags)) }.buttonStyle(.words)
            Button("Look around first") { store.send(.finished(.lookAround)) }.buttonStyle(.words)
        }
    }

    // MARK: Pieces

    private var skip: some View {
        Button("Skip") { store.send(.finished(.lookAround)) }
            .buttonStyle(.words)
            .fixedSize()
            .padding(.leading, 20)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityHint("Goes straight to Labelo. You can see this again from Settings.")
    }

    private func heading(_ words: String) -> some View {
        Text(words)
            .font(.largeTitle.weight(.heavy))
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($isHeadingFocused)
    }

    private func page(
        _ kind: BigButtonStyle.Kind = .filled,
        @ViewBuilder content: () -> some View, @ViewBuilder actions: () -> some View
    ) -> some View {
        let actions = VStack(spacing: 12) { actions() }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(kind == .onLabel ? Theme.focus : Theme.paper)
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) { content() }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .padding(.top, kind == .onLabel && verticalSize != .compact ? 52 : 0)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilitySortPriority(1)
        .safeAreaInset(edge: .bottom) { actions }
    }
}
