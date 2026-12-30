import ComposableArchitecture
import Foundation

/// Changes to the chip itself. Kept apart from the everyday tools, because a mistake here can spoil a tag.
@Reducer
struct AdvancedToolsFeature {
    enum Tool: Equatable, Sendable { case addPassword, removePassword, countScans, setUp }

    @ObservableState
    struct State: Equatable {
        var working: Tool?
        /// A tag already read, waiting for its new or old password.
        var asking: Asking?
        var password = ""
        var problem: NFCProblem?
        var outcome: String?
        var commands = RawCommandsFeature.State()
        @Presents var confirm: AlertState<Action.Confirm>?

        /// Something here would be lost or confused by a scan starting now.
        var isBusy: Bool {
            working != nil || asking != nil || confirm != nil || commands.isWorking || commands.confirm != nil
        }
    }

    struct Asking: Equatable {
        let tool: Tool
        let report: TagReport
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case toolTapped(Tool)
        case inspected(Tool, TagReport)
        case passwordEntered
        case stopTapped
        case finished(String)
        case failed(NFCProblem)
        case commands(RawCommandsFeature.Action)
        case confirm(PresentationAction<Confirm>)

        @CasePathable
        enum Confirm: Equatable {
            case addPassword(serial: String)
            case countScans(Bool, serial: String)
            case setUp(serial: String)
        }
    }

    @Dependency(\.nfcSession) var nfcSession

    var body: some Reducer<State, Action> {
        BindingReducer()
        Scope(state: \.commands, action: \.commands) { RawCommandsFeature() }
        Reduce { state, action in
            switch action {
            case .toolTapped(let tool):
                guard state.working == nil else { return .none }
                state = State(working: tool, commands: state.commands)
                return attempt { send in await send(.inspected(tool, try await nfcSession.inspect())) }

            case .inspected(let tool, let report):
                state.working = nil
                switch tool {
                case .setUp:
                    if report.holdsRecords { return .send(.finished("This tag is already set up.")) }
                    guard report.needsSetUp else { return .send(.failed(.tagNotSupported)) }
                    state.confirm = .setUp(report)
                case .addPassword:
                    if let problem = problem(changing: report) { return .send(.failed(problem)) }
                    state.asking = Asking(tool: tool, report: report)
                case .removePassword:
                    switch report.password {
                    case .set: state.asking = Asking(tool: tool, report: report)
                    case .none: return .send(.finished("This tag has no password."))
                    case .notAvailable: return .send(.failed(.tagNotSupported))
                    }
                case .countScans:
                    guard let isOn = report.countsScans else { return .send(.failed(.tagNotSupported)) }
                    if let problem = problem(changing: report) { return .send(.failed(problem)) }
                    state.confirm = .countScans(!isOn, report)
                }
                return .none

            case .passwordEntered:
                guard state.working == nil, let asking = state.asking, let password = TagPassword(state.password) else { return .none }
                state.problem = nil
                if asking.tool == .addPassword {
                    state.confirm = .addPassword(asking.report)
                    return .none
                }
                return change(.removePassword(password), .removePassword, asking.report.serial, "The password is gone.", &state)

            case .confirm(.presented(.addPassword(let serial))):
                guard let password = TagPassword(state.password) else { return .none }
                return change(.addPassword(password), .addPassword, serial, "The tag has a password.", &state)

            case .confirm(.presented(.countScans(let isOn, let serial))):
                let words = isOn ? "The tag counts its scans." : "The tag stopped counting."
                return change(.countScans(isOn), .countScans, serial, words, &state)

            case .confirm(.presented(.setUp(let serial))):
                return change(.setUp, .setUp, serial, "The tag is ready to write on.", &state)

            case .stopTapped:
                state = State(commands: state.commands)
                return .none

            case .finished(let words):
                state = State(outcome: words, commands: state.commands)
                return .none

            case .failed(let problem):
                state.working = nil
                guard problem != .cancelled else { return .none }
                state.problem = problem
                return .run { _ in await ReadAloud().problem(problem) }

            case .binding, .commands, .confirm:
                return .none
            }
        }
        .ifLet(\.$confirm, action: \.confirm)
    }

    private func problem(changing report: TagReport) -> NFCProblem? {
        if !report.holdsRecords { return .tagNotSupported }
        switch report.password {
        case .set: return .passwordProtected
        case .notAvailable: return .tagNotSupported
        case .none: return report.isWritable ? nil : .readOnly
        }
    }

    private func change(
        _ change: TagChange, _ tool: Tool, _ serial: String, _ words: String, _ state: inout State
    ) -> Effect<Action> {
        state.working = tool
        state.problem = nil
        return attempt { send in
            try await nfcSession.change(change, serial)
            await send(.finished(words))
        }
    }

    private func attempt(_ work: @escaping @Sendable (Send<Action>) async throws -> Void) -> Effect<Action> {
        .run { send in
            try await work(send)
        } catch: { error, send in
            await send(.failed(error as? NFCProblem ?? .movedAway))
        }
    }
}

extension AlertState where Action == AdvancedToolsFeature.Action.Confirm {
    static func addPassword(_ report: TagReport) -> Self {
        ask("Put this password on the tag?", "Add the password", .addPassword(serial: report.serial), """
            Write it down first. If you forget it, nobody can change this tag again, and Labelo can’t get it back. \
            Anyone can still read the tag. You’ll hold your iPhone on the same tag again.
            """)
    }

    static func countScans(_ isOn: Bool, _ report: TagReport) -> Self {
        ask(isOn ? "Count scans on this tag?" : "Stop counting scans on this tag?",
            isOn ? "Start counting" : "Stop counting", .countScans(isOn, serial: report.serial),
            "It doesn’t change what the tag says, and you can switch it back. You’ll hold your iPhone on the same tag again.")
    }

    static func setUp(_ report: TagReport) -> Self {
        ask("Format this new tag?", "Format it", .setUp(serial: report.serial),
            "This can’t be undone, but the tag can be written and erased as often as you like afterwards. You’ll hold your iPhone on the same tag again.")
    }

    private static func ask(_ title: String, _ yes: String, _ action: Action, _ message: String) -> Self {
        Self { TextState(title) } actions: {
            ButtonState(action: action) { TextState(yes) }
            ButtonState(role: .cancel) { TextState("Leave it") }
        } message: { TextState(message) }
    }
}

@Reducer
struct RawCommandsFeature {
    @ObservableState
    struct State: Equatable {
        var kind: RawCommand.Kind = .type2
        var text = ""
        var isWorking = false
        var mistake: String?
        var problem: NFCProblem?
        var answers: [RawCommand.Answer] = []
        @Presents var confirm: AlertState<Action.Confirm>?
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case sampleTapped(String)
        case runTapped
        case answered([RawCommand.Answer])
        case failed(NFCProblem)
        case confirm(PresentationAction<Confirm>)

        @CasePathable
        enum Confirm: Equatable { case run([Data]) }
    }

    @Dependency(\.nfcSession) var nfcSession

    var body: some Reducer<State, Action> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .sampleTapped(let command):
                state.text = state.text.isEmpty ? command : state.text + "\n" + command
                state.mistake = nil
                return .none

            case .runTapped:
                guard !state.isWorking else { return .none }
                state.mistake = nil
                state.problem = nil
                state.answers = []
                do throws(RawCommand.Mistake) {
                    let commands = try RawCommand.parse(state.text, kind: state.kind)
                    if commands.allSatisfy(state.kind.onlyReads) { return run(commands, &state) }
                    state.confirm = .run(commands)
                } catch {
                    state.mistake = switch error {
                    case .empty: "Type a command first."
                    case .tooMany: "Run 20 commands or fewer at a time."
                    case .line(let number): "Check command \(number). Use pairs of digits from 0 to F, one command on each line."
                    }
                }
                return .none

            case .confirm(.presented(.run(let commands))):
                return run(commands, &state)

            case .answered(let answers):
                state.isWorking = false
                state.answers = answers
                return .none

            case .failed(let problem):
                state.isWorking = false
                guard problem != .cancelled else { return .none }
                state.problem = problem
                return .run { _ in await ReadAloud().problem(problem) }

            case .binding(\.kind):
                state.answers = []
                state.mistake = nil
                return .none

            case .binding, .confirm:
                return .none
            }
        }
        .ifLet(\.$confirm, action: \.confirm)
    }

    private func run(_ commands: [Data], _ state: inout State) -> Effect<Action> {
        state.isWorking = true
        return .run { [kind = state.kind] send in
            await send(.answered(try await nfcSession.run(commands, kind)))
        } catch: { error, send in
            await send(.failed(error as? NFCProblem ?? .movedAway))
        }
    }
}

extension AlertState where Action == RawCommandsFeature.Action.Confirm {
    static func run(_ commands: [Data]) -> Self {
        Self { TextState("This could ruin the tag") } actions: {
            ButtonState(role: .destructive, action: .run(commands)) { TextState("Run it anyway") }
            ButtonState(role: .cancel) { TextState("Go back") }
        } message: {
            TextState("At least one of these commands can change a tag, sometimes for good. Labelo can’t check or undo it. Use a spare tag.")
        }
    }
}
