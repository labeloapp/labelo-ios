import ComposableArchitecture
import Foundation

@Reducer
struct LabelDetailFeature {
    @ObservableState
    struct State: Equatable {
        var tag: Tag
        var entries: [HistoryEntry] = []
        var actionNote: String?
        @Presents var editor: EditorFeature.State?
        @Presents var confirmDelete: AlertState<Action.Delete>?
    }

    enum Action {
        case onAppear
        case historyLoaded([HistoryEntry])
        case speakTapped
        case actionTapped
        case actionFinished(String?)
        case changeTapped
        case deleteTapped
        case onDisappear
        case editor(PresentationAction<EditorFeature.Action>)
        case confirmDelete(PresentationAction<Delete>)
        case delegate(Delegate)

        enum Delete: Equatable { case confirm }
        @CasePathable
        enum Delegate: Equatable { case deleted, changed }
    }

    private enum CancelID { case speech }

    @Dependency(\.database) var database
    @Dependency(\.recording) var recording

    var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                return .run { [tag = state.tag] send in
                    await send(.historyLoaded(try await database.getHistory(tag)))
                }

            case .historyLoaded(let entries):
                state.entries = entries
                return .none

            case .speakTapped:
                return .run { [tag = state.tag] _ in await ReadAloud()(tag) }
                    .cancellable(id: CancelID.speech, cancelInFlight: true)

            case .onDisappear:
                return .merge(.cancel(id: CancelID.speech), .run { _ in await ReadAloud().stop() })

            case .actionTapped:
                guard let action = state.tag.action else { return .none }
                state.actionNote = nil
                return .run { send in await send(.actionFinished(await ActionRunner()(action))) }

            case .actionFinished(let note):
                state.actionNote = note
                return .none

            case .changeTapped:
                state.editor = EditorFeature.State(tag: state.tag, isNew: false)
                return .none

            case .editor(.presented(.delegate(.saved(let tag)))):
                // "Make another" in the same sheet saves a different label.
                if tag.id == state.tag.id { state.tag = tag }
                return .send(.delegate(.changed))

            case .editor(.presented(.delegate(.close))):
                state.editor = nil
                return .none

            case .deleteTapped:
                state.confirmDelete = AlertState {
                    TextState("Remove “\(state.tag.name)” from this iPhone?")
                } actions: {
                    ButtonState(role: .destructive, action: .confirm) { TextState("Remove") }
                    ButtonState(role: .cancel) { TextState("Keep it") }
                } message: {
                    TextState("Its voice recording and history go too. The words stay on the tag.")
                }
                return .none

            case .confirmDelete(.presented(.confirm)):
                return .run { [tag = state.tag] send in
                    try await database.delete(tag)
                    await recording.delete(tag.id)
                    await send(.delegate(.deleted))
                }

            case .editor, .confirmDelete, .delegate:
                return .none
            }
        }
        .ifLet(\.$editor, action: \.editor) { EditorFeature() }
        .ifLet(\.$confirmDelete, action: \.confirmDelete)
    }
}
