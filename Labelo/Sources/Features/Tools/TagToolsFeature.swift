import ComposableArchitecture
import Foundation

@Reducer
struct TagToolsFeature {
    enum Tool: Equatable, Sendable { case check, copy, erase, lock }

    @ObservableState
    struct State: Equatable {
        /// The tool whose first scan, or whose change, is under way.
        var working: Tool?
        /// What was on the last tag checked.
        var report: TagReport?
        /// A tag already read, waiting to be written to another one.
        var copy: TagReport?
        var problem: NFCProblem?
        var outcome: String?
        @Presents var confirm: AlertState<Action.Confirm>?
    }

    enum Action {
        case toolTapped(Tool)
        case inspected(Tool, TagReport)
        case writeCopyTapped(replacing: Bool)
        case stopCopyingTapped
        case finished(String)
        case failed(NFCProblem)
        case confirm(PresentationAction<Confirm>)

        @CasePathable
        enum Confirm: Equatable { case erase(serial: String), lock(serial: String) }
    }

    @Dependency(\.nfcSession) var nfcSession

    var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            // Every tool reads the tag first, so nobody changes a sticker they didn't mean to.
            case .toolTapped(let tool):
                guard state.working == nil else { return .none }
                state = State(working: tool)
                return attempt { send in await send(.inspected(tool, try await nfcSession.inspect())) }

            case .inspected(let tool, let report):
                state.working = nil
                if tool == .check {
                    state.report = report
                    return .none
                }
                if !report.holdsRecords { return .send(.failed(.tagNotSupported)) }
                if report.message == nil { return .send(.failed(.blank)) }
                if tool == .copy {
                    state.copy = report
                    return .none
                }
                if !report.isWritable { return .send(.failed(.readOnly)) }
                if report.hasPassword { return .send(.failed(.passwordProtected)) }
                state.confirm = tool == .erase ? .erase(report) : .lock(report)
                return .none

            case .writeCopyTapped(let replacing):
                guard state.working == nil, let message = state.copy?.message else { return .none }
                state.working = .copy
                state.problem = nil
                return attempt { send in
                    try await nfcSession.copy(message, replacing)
                    await send(.finished("The copy is ready."))
                }

            case .stopCopyingTapped:
                state = State()
                return .none

            case .confirm(.presented(.erase(let serial))):
                state.working = .erase
                return attempt { send in
                    try await nfcSession.erase(serial)
                    await send(.finished("The tag is blank."))
                }

            case .confirm(.presented(.lock(let serial))):
                state.working = .lock
                return attempt { send in
                    try await nfcSession.lock(serial)
                    await send(.finished("The tag is locked."))
                }

            case .finished(let words):
                state = State(outcome: words)
                return .none

            case .failed(let problem):
                state.working = nil
                guard problem != .cancelled else { return .none }
                state.problem = problem
                return .run { _ in await ReadAloud().problem(problem) }

            case .confirm:
                return .none
            }
        }
        .ifLet(\.$confirm, action: \.confirm)
    }

    private func attempt(_ work: @escaping @Sendable (Send<Action>) async throws -> Void) -> Effect<Action> {
        .run { send in
            try await work(send)
        } catch: { error, send in
            await send(.failed(error as? NFCProblem ?? .movedAway))
        }
    }
}

extension AlertState where Action == TagToolsFeature.Action.Confirm {
    static func erase(_ report: TagReport) -> Self {
        Self {
            TextState("Erase the tag that says “\(report.title)”?")
        } actions: {
            ButtonState(role: .destructive, action: .erase(serial: report.serial)) { TextState("Erase it") }
            ButtonState(role: .cancel) { TextState("Leave it") }
        } message: {
            TextState("You’ll hold your iPhone on the same tag again. A copy saved on this iPhone stays in My tags.")
        }
    }

    static func lock(_ report: TagReport) -> Self {
        Self {
            TextState("Lock the tag that says “\(report.title)” forever?")
        } actions: {
            ButtonState(role: .destructive, action: .lock(serial: report.serial)) { TextState("Lock it forever") }
            ButtonState(role: .cancel) { TextState("Leave it") }
        } message: {
            TextState("Nobody can ever change or erase it again, not even you. It can still be read. You’ll hold your iPhone on the same tag again.")
        }
    }
}
