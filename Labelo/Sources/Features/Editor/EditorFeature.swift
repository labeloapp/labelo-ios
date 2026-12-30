import ComposableArchitecture
import Foundation

@Reducer
struct EditorFeature {
    enum Recording: Equatable { case none, recording, ready }

    @ObservableState
    struct State: Equatable {
        var tag: Tag
        let isNew: Bool
        /// True once the person has agreed to replace what is on the tag.
        var replaces = false
        var form: ActionForm
        var hasUseBy: Bool
        var useByDate: Date
        var recording: Recording = .none
        /// A recording saved earlier for this label.
        var hasSavedRecording = false
        var microphoneDenied = false
        var isNameMissing = false
        /// The action needs something the person hasn't typed yet.
        var isTargetMissing = false
        var isWriting = false
        var isWritten = false
        var problem: NFCProblem?
        var couldNotSave = false
        @Presents var discard: AlertState<Action.Discard>?
        /// How many tags have been written in a row.
        var written = 0
        private let original: Tag
        private let originalForm: ActionForm

        init(tag: Tag, isNew: Bool, replaces: Bool = false, kind: ActionForm.Kind? = nil, now: Date = Date()) {
            self.tag = tag
            self.isNew = isNew
            self.replaces = replaces
            var form = ActionForm(tag.payload)
            if let kind { form.kind = kind }
            self.form = form
            originalForm = form
            hasUseBy = tag.useBy != nil
            useByDate = tag.useBy?.date ?? now
            original = tag
        }

        /// The label as it stands in the form.
        var draft: Tag {
            var draft = tag
            draft.name = typedName
            draft.payload = form.payload(name: draft.name) ?? .text("")
            // A link or a number says enough by itself, so a name is only needed for a text or an event.
            if draft.name.isEmpty, !needsName { draft.name = LabelAction(draft.payload)?.summary ?? "" }
            draft.useBy = hasUseBy ? CalendarDay(useByDate) : nil
            return draft
        }

        var typedName: String {
            tag.name.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        }

        var needsName: Bool { [.note, .event, .contact].contains(form.kind) }

        /// The nth tag of a row. A {n} anywhere becomes its number.
        func draft(number: Int) -> Tag {
            var copy = self
            copy.tag.name = tag.name.replacingOccurrences(of: "{n}", with: "\(number)")
            for field in [\ActionForm.note, \.target, \.extra] {
                copy.form[keyPath: field] = form[keyPath: field].replacingOccurrences(of: "{n}", with: "\(number)")
            }
            return copy.draft
        }

        var hasChanges: Bool {
            !isWritten && (tag.name != original.name || form != originalForm
                || draft.useBy != original.useBy || recording != .none)
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case recordTapped
        case recordingStarted(Bool)
        case playTapped
        case removeRecordingTapped
        case writeTapped
        case replaceTapped
        case writeManyTapped
        case writtenMany(Int)
        case written
        case writeFailed(NFCProblem)
        case saveFailed
        case makeAnotherTapped
        case closeTapped
        case discard(PresentationAction<Discard>)
        case delegate(Delegate)

        enum Discard: Equatable { case confirm }
        @CasePathable
        enum Delegate: Equatable { case close, saved(Tag) }
    }

    @Dependency(\.nfcSession) var nfcSession
    @Dependency(\.database) var database
    @Dependency(\.recording) var recording
    @Dependency(\.speechClient) var speech
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now

    var body: some Reducer<State, Action> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding(\.tag):
                // A field saves its text again when it gets focus, so only a real answer clears the message.
                if !state.draft.name.isEmpty { state.isNameMissing = false }
                return .none

            case .binding(\.form):
                if state.form.payload(name: state.draft.name) != nil { state.isTargetMissing = false }
                return .none

            case .binding:
                return .none

            case .onAppear:
                state.hasSavedRecording = recording.exists(state.tag.id)
                return .none

            case .recordTapped:
                if state.recording == .recording {
                    state.recording = .ready
                    return .run { _ in await recording.finish() }
                }
                return .run { send in
                    await speech.stop()
                    await send(.recordingStarted(recording.start()))
                }

            case .recordingStarted(let started):
                state.recording = started ? .recording : .none
                state.microphoneDenied = !started
                return .none

            case .playTapped:
                let id = state.recording == .ready ? nil : state.tag.id
                return .run { _ in await recording.play(id) }

            case .removeRecordingTapped:
                if state.recording == .ready {
                    state.recording = .none
                    return .run { _ in await recording.discardDraft() }
                }
                state.hasSavedRecording = false
                return .run { [id = state.tag.id] _ in await recording.delete(id) }

            case .writeTapped:
                guard !state.isWriting else { return .none }
                guard isComplete(&state) else { return .none }
                let wasRecording = state.recording == .recording
                if wasRecording { state.recording = .ready }
                state.isWriting = true
                state.problem = nil
                state.couldNotSave = false
                return .run { [draft = state.draft, replaces = state.replaces, keeps = state.recording == .ready] send in
                    if wasRecording { await recording.finish() }
                    do {
                        try await nfcSession.write(draft, replaces)
                    } catch {
                        await send(.writeFailed(error as? NFCProblem ?? .movedAway))
                        return
                    }
                    do {
                        try await database.save(draft)
                        if keeps { try await recording.keepDraft(draft.id) }
                        await send(.written)
                    } catch {
                        await send(.saveFailed)
                    }
                }

            case .writeManyTapped:
                guard !state.isWriting, isComplete(&state) else { return .none }
                state.isWriting = true
                state.problem = nil
                return .run { [state] send in
                    let count = LockIsolated(0)
                    do {
                        try await nfcSession.each("Hold your iPhone on the first tag. Then move on to the next.") { link in
                            let number = count.value + 1
                            do {
                                guard let message = TagCodec.message(for: state.draft(number: number)) else { throw NFCProblem.writeNotConfirmed }
                                try await link.write(LiveNFCSession.bytes(of: message), replacing: state.replaces)
                                count.setValue(number)
                                return .another("\(number) written. Next tag, or close when you’re done.")
                            } catch {
                                return .another("\((error as? NFCProblem ?? .movedAway).title). Try it again, or use another.")
                            }
                        }
                        if count.value > 0 { try await database.save(state.draft(number: 1)) }
                        await send(.writtenMany(count.value))
                    } catch {
                        await send(.writeFailed(error as? NFCProblem ?? .movedAway))
                    }
                }

            case .writtenMany(let count):
                state.isWriting = false
                guard count > 0 else { return .none }
                state.written = count
                return .send(.written)

            case .replaceTapped:
                state.replaces = true
                return .send(.writeTapped)

            case .written:
                state.isWriting = false
                state.isWritten = true
                state.tag = state.written > 1 ? state.draft(number: 1) : state.draft
                state.recording = .none
                return .send(.delegate(.saved(state.tag)))

            case .writeFailed(let problem):
                state.isWriting = false
                guard problem != .cancelled else { return .none }
                state.problem = problem
                return .run { _ in await ReadAloud().problem(problem) }

            case .saveFailed:
                state.isWriting = false
                state.couldNotSave = true
                return .none

            case .makeAnotherTapped:
                state = State(tag: Tag(id: uuid(), name: ""), isNew: true, kind: state.form.kind, now: now)
                return .none

            case .closeTapped:
                guard state.hasChanges else { return close() }
                state.discard = AlertState {
                    TextState("Leave without writing this tag?")
                } actions: {
                    ButtonState(role: .destructive, action: .confirm) { TextState("Leave") }
                    ButtonState(role: .cancel) { TextState("Keep editing") }
                }
                return .none

            case .discard(.presented(.confirm)):
                return close()

            case .discard, .delegate:
                return .none
            }
        }
        .ifLet(\.$discard, action: \.discard)
    }

    private func isComplete(_ state: inout State) -> Bool {
        if state.needsName, state.typedName.isEmpty {
            state.isNameMissing = true
        } else if state.form.payload(name: state.typedName) == nil {
            state.isTargetMissing = true
        } else {
            return true
        }
        return false
    }

    private func close() -> Effect<Action> {
        .concatenate(
            .run { _ in await recording.discardDraft() },
            .send(.delegate(.close))
        )
    }
}
