import ComposableArchitecture
import SwiftUI

struct ScanView: View {
    @Bindable var store: StoreOf<ScanFeature>
    let settings: StoreOf<SettingsFeature>
    @AccessibilityFocusState private var isProblemFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize

    @State private var isReadingCode = false

    var body: some View {
        NavigationStack {
            content.toolbar { SettingsButton(store: settings) }
        }
    }

    private var content: some View {
        GeometryReader { geometry in
            ScrollView {
                layout {
                    scanButton
                        .frame(minHeight: orbHeight(in: geometry.size))
                    VStack(spacing: 16) {
                        message
                        Button("Scan a QR or barcode", systemImage: "qrcode.viewfinder") { isReadingCode = true }
                            .buttonStyle(.big(.outlined))
                        if !store.hasLabels {
                            Button("What do I need to start?") { store.send(.helpTapped) }
                                .buttonStyle(.words)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Theme.paper)
        .onAppear { store.send(.onAppear) }
        .sheet(isPresented: $isReadingCode) {
            NavigationStack { CodeScannerView().toolbar { Button("Done") { isReadingCode = false } } }
        }
        .onChange(of: store.problem) { _, problem in
            if problem != nil { isProblemFocused = true }
        }
        // A two-finger double tap anywhere starts a scan with VoiceOver.
        .accessibilityAction(.magicTap) { store.send(.scanTapped) }
        .fullScreenCover(item: $store.scope(state: \.result, action: \.result)) { ResultView(store: $0) }
        .sheet(item: $store.scope(state: \.editor, action: \.editor)) { EditorView(store: $0) }
        .sheet(item: $store.scope(state: \.help, action: \.help)) { HelpView(store: $0) }
    }

    private var layout: AnyLayout {
        verticalSize == .compact ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 16))
    }

    private func orbHeight(in size: CGSize) -> CGFloat {
        if verticalSize == .compact { return size.height - 24 }
        return size.height * (typeSize.isAccessibilitySize ? 0.5 : 0.6)
    }

    private var scanButton: some View {
        OrbButton(
            isSearching: store.isScanning,
            isCovered: store.result != nil || store.editor != nil || store.help != nil || isReadingCode
        ) { store.send(.scanTapped) } words: {
            Text(store.isScanning ? "Looking…" : "Scan")
                .font(.system(.largeTitle, weight: .heavy))
                .scaleEffect(typeSize.isAccessibilitySize ? 1 : 1.45)
                .minimumScaleFactor(0.5)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .padding(.horizontal, 60)
        }
        .accessibilityLabel(store.isScanning ? "Looking for a tag" : "Scan a tag")
        .accessibilityHint("Then hold the top of your iPhone on the tag.")
        .accessibilityInputLabels(["Scan", "Scan a tag"])
        .accessibilitySortPriority(1)
    }

    @ViewBuilder
    private var message: some View {
        if let problem = store.problem {
            ProblemNote(problem: problem)
                .accessibilityFocused($isProblemFocused)
        } else if !store.hasLabels || !typeSize.isAccessibilitySize {
            // At the largest sizes the light and the button matter more than this reminder.
            Text("Tags, cards, key rings and figures. Hold the top of your iPhone on it.")
                .font(.title3.weight(.medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ProblemNote: View {
    let problem: NFCProblem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(problem.title, systemImage: "exclamationmark.circle.fill")
                .font(.title3.weight(.bold))
            Text(problem.advice)
                .font(.body.weight(.medium))
        }
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(problem.spoken)
    }
}
