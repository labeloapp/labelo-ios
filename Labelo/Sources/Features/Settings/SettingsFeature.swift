import ComposableArchitecture
import Foundation

@Reducer
struct SettingsFeature {
    @ObservableState
    struct State: Equatable {
        @Shared(.appStorage("isAutoSpeechEnabled")) var isAutoSpeechEnabled: Bool = true
        @Shared(.appStorage("scansOnOpen")) var scansOnOpen: Bool = false
        @Shared(.appStorage("speakingSpeed")) var speakingSpeed: SpeakingSpeed = .normal
        var backup = BackupFeature.State()
        var canChangeAdChoices = false
        /// Goes up when Settings should close by itself.
        var closes = 0
    }

    enum Action {
        case sampleTapped
        case openURL(URL)
        case onAppear
        case adChoicesTapped
        case introductionTapped
        case backup(BackupFeature.Action)
    }

    @Dependency(\.openURL) var openURL
    @Dependency(\.ads) var ads

    var body: some Reducer<State, Action> {
        Scope(state: \.backup, action: \.backup) { BackupFeature() }
        Reduce { state, action in
            switch action {
            case .sampleTapped:
                return .run { _ in await ReadAloud()("This is how Labelo sounds.") }
            case .openURL(let url):
                return .run { _ in await openURL(url) }
            case .onAppear:
                state.canChangeAdChoices = ads.hasChoices()
                return .none
            case .adChoicesTapped:
                return .run { _ in await ads.showChoices() }
            case .introductionTapped:
                state.closes += 1
                return .none
            case .backup:
                return .none
            }
        }
    }
}
