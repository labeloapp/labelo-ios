import ComposableArchitecture
import Foundation

@Reducer
struct ResultFeature {
    @ObservableState
    struct State: Equatable {
        let content: NFCSessionClient.ReadResult
        /// Whether this label is saved on this phone.
        var isKept: Bool
        /// Opened from the list of recent scans, not from a tag in hand.
        var isFromMemory = false
        var isSpeaking = false
        /// What happened after the action button, when nothing else shows it.
        var actionNote: String?

        /// The largest words on the screen.
        var title: String {
            switch content {
            case .tag(let tag): tag.name
            case .text(let text): text
            case .content(.url(let url), "") where LabelAction(url) == .openPage(url): url.host() ?? url.absoluteString
            case .content(let payload, ""): LabelAction(payload)?.summary ?? ""
            case .content(_, let title): title
            case .empty: "This tag is blank"
            case .unknown: "This isn’t a tag with words"
            }
        }

        var details: String? {
            switch content {
            case .tag(let tag): tag.details.isEmpty ? nil : tag.details
            case .content(.url(let url), "") where LabelAction(url) == .openPage(url): url.absoluteString
            case .content(_, ""): nil
            case .content(let payload, _): LabelAction(payload)?.summary
            case .empty: "Nothing is written on it yet."
            case .unknown: "It may be a travel card, a passport, an Amiibo or a key. Tools has a page for most of those."
            case .text: nil
            }
        }

        var action: LabelAction? {
            switch content {
            case .tag(let tag): tag.action
            case .content(let payload, _): LabelAction(payload)
            default: nil
            }
        }

        func useBy(today: CalendarDay) -> UseByStatus? {
            guard case .tag(let tag) = content else { return nil }
            return tag.useBy.map { UseByStatus(day: $0, today: today) }
        }

        func spoken(today: CalendarDay) -> String {
            switch content {
            case .tag(let tag): tag.spoken(today: today)
            case .content(.url(let url), "") where LabelAction(url) == .openPage(url): "A link to \(title)"
            default: [title, details ?? ""].joinedAsSentences()
            }
        }
    }

    enum Action: Equatable {
        case onAppear
        case speakTapped
        case finishedSpeaking
        case actionTapped
        case actionFinished(String?)
        case keepTapped
        case kept
        case scanAnotherTapped
        case makeLabelTapped
        case closeTapped
        case delegate(Delegate)

        @CasePathable
        enum Delegate: Equatable {
            case scanAnother
            /// Make a label, starting from words already on the tag.
            case label(String)
        }
    }

    private enum CancelID { case speech }

    @Dependency(\.dismiss) var dismiss
    @Dependency(\.speechClient) var speech
    @Dependency(\.recording) var recording
    @Dependency(\.database) var database
    @Dependency(\.date.now) var now
    @Dependency(\.uuid) var uuid

    var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                @Shared(.appStorage("isAutoSpeechEnabled")) var readsAloud: Bool = true
                guard readsAloud else { return .none }
                let hasRecording = if case .tag(let tag) = state.content { recording.exists(tag.id) } else { false }
                return .run { send in
                    // VoiceOver reads the label itself. Only a recording adds something to that.
                    if await !speech.isVoiceOverRunning() || hasRecording {
                        await send(.speakTapped)
                    }
                }

            case .speakTapped:
                state.isSpeaking = true
                let content = state.content
                let words = state.spoken(today: CalendarDay(now))
                return .run { send in
                    if case .tag(let tag) = content {
                        await ReadAloud()(tag)
                    } else {
                        await ReadAloud()(words)
                    }
                    await send(.finishedSpeaking)
                }
                .cancellable(id: CancelID.speech, cancelInFlight: true)

            case .finishedSpeaking:
                state.isSpeaking = false
                return .none

            case .actionTapped:
                guard let action = state.action else { return .none }
                state.actionNote = nil
                return .concatenate(quiet(), .run { send in await send(.actionFinished(await ActionRunner()(action))) })

            case .actionFinished(let note):
                state.actionNote = note
                return .none

            case .keepTapped:
                guard case .tag(let tag) = state.content else { return .none }
                return .run { send in
                    try await database.save(tag)
                    // This scan is the first entry in the label's history.
                    try? await database.saveHistoryEntry(HistoryEntry(id: uuid(), tag: tag, readAt: now))
                    await send(.kept)
                }

            case .kept:
                state.isKept = true
                return .none

            case .scanAnotherTapped:
                return .concatenate(quiet(), .send(.delegate(.scanAnother)))

            case .makeLabelTapped:
                let words = if case .text(let text) = state.content { text } else { "" }
                return .concatenate(quiet(), .send(.delegate(.label(words))))

            case .closeTapped:
                return .concatenate(quiet(), .run { _ in await dismiss() })

            case .delegate:
                return .none
            }
        }
    }

    private func quiet() -> Effect<Action> {
        .merge(.cancel(id: CancelID.speech), .run { _ in await ReadAloud().stop() })
    }
}
