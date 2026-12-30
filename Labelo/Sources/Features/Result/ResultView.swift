import ComposableArchitecture
import SwiftUI

/// The answer. The label fills the screen, in the largest type that fits.
struct ResultView: View {
    let store: StoreOf<ResultFeature>
    @State private var secret: SecretNote?
    @AccessibilityFocusState private var isAnswerFocused: Bool
    @AccessibilityFocusState private var isNoteFocused: Bool
    @Dependency(\.date.now) private var now
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize

    private var today: CalendarDay { CalendarDay(now) }

    /// Very large text or a phone on its side leaves room for only one pinned button.
    private var isTight: Bool { typeSize.isAccessibilitySize || verticalSize == .compact }

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                answer
                    .padding(.horizontal, 4)
                // Only one button stays pinned when space is tight, so it never covers the answer.
                if isTight {
                    VStack(spacing: 12) { otherActions }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, verticalSize == .compact ? 24 : 72)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        // VoiceOver meets the answer first, then the buttons, then Close.
        .accessibilitySortPriority(2)
        .safeAreaInset(edge: .bottom) { actions }
        .overlay(alignment: .topTrailing) { closeButton }
        .foregroundStyle(.white)
        .background(Theme.focus.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.success, trigger: true, condition: { _, _ in true })
        .onAppear { store.send(.onAppear) }
        .sheet(item: $secret) { note in
            NavigationStack { SecretNoteView(note: note).toolbar { Button("Done") { secret = nil } } }
        }
        .onChange(of: store.actionNote) { _, note in if note != nil { isNoteFocused = true } }
        .task {
            // Wait for the system scan sheet to go, or VoiceOver's focus is taken back.
            try? await Task.sleep(for: .milliseconds(600))
            isAnswerFocused = true
        }
        .accessibilityAction(.magicTap) { store.send(.speakTapped) }
        .accessibilityAction(.escape) { store.send(.closeTapped) }
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 20) {
            HeroText(store.title)
            if let status = store.state.useBy(today: today) {
                UseByLine(status: status, isOnLabel: true)
                    .font(.title2)
            }
            if let details = store.details {
                Text(details)
                    .font(.title.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .comesIntoFocus()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(store.state.spoken(today: today))
        .accessibilityAddTraits(.isHeader)
        .accessibilityFocused($isAnswerFocused)
    }

    private var closeButton: some View {
        Button { store.send(.closeTapped) } label: {
            Image(systemName: "xmark")
                .font(.title2.weight(.bold))
                .frame(width: 60, height: 60)
                .contentShape(.rect)
        }
        .padding(.trailing, 8)
        .accessibilityLabel("Close")
    }

    private var actions: some View {
        VStack(spacing: 12) {
            if !isTight { otherActions }
            if store.isFromMemory {
                Button("Done") { store.send(.closeTapped) }
                    .buttonStyle(.big(.onLabel))
            } else if store.content == .empty {
                Button("Write on it") { store.send(.makeLabelTapped) }
                    .buttonStyle(.big(.onLabel))
            } else {
                scanAnother(.onLabel)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Theme.focus)
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(1)
    }

    @ViewBuilder
    private var otherActions: some View {
        if let action = store.action {
            Button(action.buttonTitle, systemImage: action.symbol) {
                if case .secret(let note) = action { secret = note } else { store.send(.actionTapped) }
            }
                .buttonStyle(.big(.onLabelQuiet))
        }
        if let note = store.actionNote {
            Text(note)
                .font(.title3.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityFocused($isNoteFocused)
        }
        switch store.content {
        case .tag where !store.isKept:
            Button("Keep in My tags") { store.send(.keepTapped) }
                .buttonStyle(.big(.onLabelQuiet))
        case .text where !store.isFromMemory:
            Button("Put it on a new tag") { store.send(.makeLabelTapped) }
                .buttonStyle(.big(.onLabelQuiet))
        default:
            EmptyView()
        }
        if store.content == .empty {
            scanAnother(.onLabelQuiet)
        } else {
            Button("Say it again", systemImage: store.isSpeaking ? "speaker.wave.3.fill" : "speaker.wave.2.fill") {
                store.send(.speakTapped)
            }
            .buttonStyle(.big(.onLabelQuiet))
        }
    }

    private func scanAnother(_ kind: BigButtonStyle.Kind) -> some View {
        Button("Scan another") { store.send(.scanAnotherTapped) }
            .buttonStyle(.big(kind))
    }
}
