import ComposableArchitecture

/// The first launch. People see what a tag can do by scanning a pretend one.
@Reducer
struct WelcomeFeature {
    static let sample = (name: "Guest Wi-Fi", details: "Join the network without typing the password.")

    @ObservableState
    struct State: Equatable {
        enum Step: Equatable { case practice, answer, voice, start }
        var step: Step = .practice
        /// Shown again from Settings, so nothing chosen before may change by itself.
        var isReplay = false
        /// Nil until the person says whether tags should be read aloud.
        var readsAloud: Bool?
    }

    enum Action {
        case lightTapped
        case nextTapped
        case showStep(State.Step)
        case readAloudTapped(Bool)
        case finished(Ending)
    }

    enum Ending: Equatable { case scan, makeLabel, learnAboutTags, lookAround }

    @Dependency(\.speechClient) var speech

    var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .lightTapped:
                state.step = .answer
                return .none

            case .nextTapped:
                guard state.step == .answer else {
                    state.step = .start
                    return .run { _ in await ReadAloud().stop() }
                }
                return .run { send in
                    await ReadAloud().stop()
                    // VoiceOver has a voice of its own, so there is nothing to choose.
                    await send(.showStep(await speech.isVoiceOverRunning() ? .start : .voice))
                }

            case .showStep(let step):
                state.step = step
                return .none

            case .readAloudTapped(let on):
                state.readsAloud = on
                Self.setReadsAloud(on)
                return on ? say("This is how Labelo sounds.") : .run { _ in await ReadAloud().stop() }

            case .finished:
                let isUndecided = state.readsAloud == nil && !state.isReplay
                return .run { _ in
                    await ReadAloud().stop()
                    // Quiet unless asked for. With VoiceOver only recordings are played, and those are wanted.
                    if isUndecided, await !speech.isVoiceOverRunning() { Self.setReadsAloud(false) }
                }
            }
        }
    }

    private static func setReadsAloud(_ on: Bool) {
        @Shared(.appStorage("isAutoSpeechEnabled")) var readsAloud: Bool = true
        $readsAloud.withLock { $0 = on }
    }

    private func say(_ words: String) -> Effect<Action> {
        .run { _ in
            guard await !speech.isVoiceOverRunning() else { return }
            await ReadAloud()(words)
        }
        .cancellable(id: "say", cancelInFlight: true)
    }
}
