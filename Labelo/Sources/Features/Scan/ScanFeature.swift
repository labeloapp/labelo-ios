import ComposableArchitecture
import Foundation

@Reducer
struct ScanFeature {
    @ObservableState
    struct State: Equatable {
        var isScanning = false
        var hasLabels = true
        var problem: NFCProblem?
        /// The app that asked for this scan, if one did.
        var callback: Callback?
        @Presents var result: ResultFeature.State?
        @Presents var editor: EditorFeature.State?
        @Presents var help: HelpFeature.State?
    }

    enum Action {
        case onAppear
        case labelsCounted(Int)
        case scanTapped
        case scanned(NFCSessionClient.ReadResult, isKept: Bool)
        case scanFailed(NFCProblem)
        case makeLabelTapped
        case openEditor(Tag)
        case helpTapped
        case result(PresentationAction<ResultFeature.Action>)
        case editor(PresentationAction<EditorFeature.Action>)
        case help(PresentationAction<HelpFeature.Action>)
    }

    @Dependency(\.database) var database
    @Dependency(\.nfcSession) var nfcSession
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now
    @Dependency(\.continuousClock) var clock
    @Dependency(\.openURL) var openURL

    var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                return .run { send in
                    await send(.labelsCounted(try await database.getTags().count))
                }

            case .labelsCounted(let count):
                state.hasLabels = count > 0
                return .none

            case .scanTapped:
                guard !state.isScanning, state.editor == nil else { return .none }
                state.isScanning = true
                state.problem = nil
                state.result = nil
                state.help = nil
                return .run { send in
                    do {
                        let result = try await nfcSession.read()
                        await send(.scanned(result, isKept: try await remember(result)))
                    } catch {
                        await send(.scanFailed(error as? NFCProblem ?? .movedAway))
                    }
                }

            case .scanned(let result, let isKept):
                state.isScanning = false
                state.result = ResultFeature.State(content: result, isKept: isKept)
                if let answer = state.callback?.answer(.init(result, at: now)) {
                    state.callback = nil
                    return .run { _ in _ = await openURL(answer) }
                }
                @Shared(.afterScan) var steps
                guard steps.isOn else { return .none }
                return .run { [steps] send in
                    if let problem = await steps(result, at: now) { await send(.result(.presented(.actionFinished(problem)))) }
                }

            case .scanFailed(let problem):
                state.isScanning = false
                state.callback = nil
                guard problem != .cancelled else { return .none }
                state.problem = problem
                return .run { _ in await ReadAloud().problem(problem) }

            case .makeLabelTapped:
                guard !state.isScanning else { return .none }
                state.problem = nil
                state.editor = EditorFeature.State(tag: Tag(id: uuid(), name: ""), isNew: true)
                return .none

            case .helpTapped:
                state.help = HelpFeature.State()
                return .none

            case .result(.presented(.delegate(.scanAnother))):
                state.result = nil
                return .run { send in
                    // The system scan sheet can't open while the label is still closing.
                    try await clock.sleep(for: .milliseconds(500))
                    await send(.scanTapped)
                }

            case .result(.presented(.delegate(.label(let words)))):
                state.result = nil
                let tag = Tag(id: uuid(), name: words)
                return .run { send in
                    try await clock.sleep(for: .milliseconds(500))
                    await send(.openEditor(tag))
                }

            case .openEditor(let tag):
                state.editor = EditorFeature.State(tag: tag, isNew: true, replaces: !tag.name.isEmpty)
                return .none

            case .editor(.presented(.delegate(.close))):
                state.editor = nil
                return .send(.onAppear)

            case .editor(.presented(.delegate(.saved))):
                return .send(.onAppear)

            case .help(.presented(.doneTapped)):
                state.help = nil
                return .none

            case .result, .editor, .help:
                return .none
            }
        }
        .ifLet(\.$result, action: \.result) { ResultFeature() }
        .ifLet(\.$editor, action: \.editor) { EditorFeature() }
        .ifLet(\.$help, action: \.help) { HelpFeature() }
    }

    /// Brings this phone's copy up to date with the tag and notes when it was read.
    /// Returns whether the label is kept on this phone.
    private func remember(_ result: NFCSessionClient.ReadResult) async throws -> Bool {
        if result != .empty, result != .unknown {
            @Shared(.recentScans) var recent
            $recent.withLock {
                $0.insert(RecentScan(id: uuid(), content: result, readAt: now), at: 0)
                $0 = Array($0.prefix(RecentScan.limit))
            }
        }
        guard case .tag(let tag) = result else { return false }
        // The answer matters more than the bookkeeping, so a storage error doesn't hide it.
        guard let known = try? await database.getTags().first(where: { $0.id == tag.id }) else { return false }
        if known != tag { try? await database.save(tag) }
        try? await database.saveHistoryEntry(HistoryEntry(id: uuid(), tag: tag, readAt: now))
        return true
    }
}
