import ComposableArchitecture

enum LabeloTab: String, Equatable {
    case scan
    case write
    case tools
    case labels
}

@Reducer
struct AppFeature {
    @ObservableState
    struct State: Equatable {
        var selectedTab: LabeloTab = .scan
        var scan = ScanFeature.State()
        var labels = LabelsFeature.State()
        var write = WriteFeature.State()
        var toolbox = ToolboxFeature.State()
        var recent = RecentScansFeature.State()
        var settings = SettingsFeature.State()
        @Shared(.appStorage("hasSeenWelcome")) var hasSeenWelcome = false
        var welcome: WelcomeFeature.State?
        /// Still finding out whether this person is new, so nothing flashes past first.
        var isDeciding = true
        @Shared(.reviewMoment) var reviewMoment
        /// Goes up when it is a good time to ask for a review.
        var reviewRequests = 0
        var isWaiting: Bool { isDeciding && !hasSeenWelcome }
        /// Nothing is half done that a scan would throw away.
        var isFree: Bool {
            scan.editor == nil && labels.editor == nil && write.editor == nil && !toolbox.isBusy && labels.path.allSatisfy { $0.editor == nil }
        }
    }

    enum Action {
        case launched
        case foundLabels(Bool)
        case welcome(WelcomeFeature.Action)
        case selectTab(LabeloTab)
        case requested(AppRequest)
        case callbackRequested(Callback)
        /// Something just ended well, and the person is back at a quiet screen.
        case settledDown
        case scan(ScanFeature.Action)
        case labels(LabelsFeature.Action)
        case write(WriteFeature.Action)
        case toolbox(ToolboxFeature.Action)
        case recent(RecentScansFeature.Action)
        case settings(SettingsFeature.Action)
    }

    @Dependency(\.database) var database
    @Dependency(\.continuousClock) var clock
    @Dependency(\.date.now) var now

    var body: some Reducer<State, Action> {
        Scope(state: \.scan, action: \.scan) { ScanFeature() }
        Scope(state: \.labels, action: \.labels) { LabelsFeature() }
        Scope(state: \.write, action: \.write) { WriteFeature() }
        Scope(state: \.toolbox, action: \.toolbox) { ToolboxFeature() }
        Scope(state: \.recent, action: \.recent) { RecentScansFeature() }
        Scope(state: \.settings, action: \.settings) { SettingsFeature() }

        Reduce { state, action in
            switch action {
            case .launched:
                guard !state.hasSeenWelcome else {
                    state.isDeciding = false
                    return state.settings.scansOnOpen ? .send(.scan(.scanTapped)) : .none
                }
                // People who already have labels from an earlier version know their way around.
                return .run { send in
                    await send(.foundLabels(try await !database.getTags().isEmpty))
                } catch: { _, send in await send(.foundLabels(false)) }

            case .foundLabels(let hasLabels):
                guard state.isDeciding else { return .none }
                state.isDeciding = false
                if hasLabels {
                    state.$hasSeenWelcome.withLock { $0 = true }
                } else {
                    state.welcome = WelcomeFeature.State()
                }
                return .none

            case .welcome(.finished(let ending)):
                state.$hasSeenWelcome.withLock { $0 = true }
                state.welcome = nil
                state.selectedTab = .scan
                return switch ending {
                case .scan: .send(.scan(.scanTapped))
                case .makeLabel: .send(.selectTab(.write))
                case .learnAboutTags: .send(.scan(.helpTapped))
                case .lookAround: .none
                }

            case .settings(.introductionTapped):
                state.welcome = WelcomeFeature.State(isReplay: true)
                return .none

            case .selectTab(let tab):
                state.selectedTab = tab
                return .none
            case .callbackRequested(let callback):
                guard state.isFree, !state.scan.isScanning else { return .none }
                state.scan.callback = callback
                return .send(.requested(.scan))
            case .requested(let request):
                // A label someone is part way through making is never thrown away.
                guard state.isFree else { return .none }
                // Someone who asks for something this way doesn't need the introduction first.
                state.isDeciding = false
                state.welcome = nil
                state.recent.result = nil
                state.settings.closes += 1
                state.selectedTab = .scan
                switch request {
                case .scan: return .send(.scan(.scanTapped))
                case .makeLabel:
                    state.scan.result = nil
                    state.scan.help = nil
                    return .send(.scan(.makeLabelTapped))
                }
            case .scan(.scanned(let result, _)):
                if result != .empty, result != .unknown { state.$reviewMoment.withLock { $0.succeeded(at: now) } }
                return .none

            case .scan(.editor(.presented(.delegate(.saved)))),
                 .write(.editor(.presented(.delegate(.saved)))),
                 .labels(.editor(.presented(.delegate(.saved)))):
                state.$reviewMoment.withLock { $0.succeeded(at: now) }
                return .none

            case .scan(.result(.dismiss)),
                 .scan(.editor(.presented(.delegate(.close)))),
                 .write(.editor(.presented(.delegate(.close)))),
                 .labels(.editor(.presented(.delegate(.close)))):
                guard state.reviewMoment.isRight(at: now, version: ReviewMoment.currentVersion) else { return .none }
                return .run { send in
                    try await clock.sleep(for: .seconds(1))
                    await send(.settledDown)
                }

            case .settledDown:
                // Never over something else, and never right after something went wrong.
                guard state.isFree, state.welcome == nil, !state.scan.isScanning, state.scan.result == nil, state.scan.help == nil,
                      state.scan.problem == nil, state.scan.callback == nil, state.recent.result == nil,
                      state.reviewMoment.isRight(at: now, version: ReviewMoment.currentVersion)
                else { return .none }
                state.$reviewMoment.withLock { $0.asked(version: ReviewMoment.currentVersion) }
                state.reviewRequests += 1
                return .none

            case .welcome, .scan, .write, .toolbox, .recent, .labels, .settings:
                return .none
            }
        }
        .ifLet(\.welcome, action: \.welcome) { WelcomeFeature() }
    }
}
