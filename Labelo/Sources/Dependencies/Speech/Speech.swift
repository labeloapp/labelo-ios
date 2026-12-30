import ComposableArchitecture

@DependencyClient
struct SpeechClient {
    /// Returns when the words have been spoken or were stopped.
    var speak: @Sendable (_ text: String, _ speed: SpeakingSpeed) async -> Void
    var stop: @Sendable () async -> Void
    /// While VoiceOver is on it does the reading, so the app stays quiet and doesn't talk over it.
    var isVoiceOverRunning: @Sendable () async -> Bool = { false }
}

enum SpeakingSpeed: String, CaseIterable, Equatable, Sendable {
    case slow, normal, fast

    var title: String { rawValue.capitalized }
}

extension SpeechClient: DependencyKey {
    static let liveValue = SpeechClient.live
}

extension DependencyValues {
    var speechClient: SpeechClient {
        get { self[SpeechClient.self] }
        set { self[SpeechClient.self] = newValue }
    }
}
