import ComposableArchitecture
import Foundation

@Reducer
struct LabelsFeature {
    @ObservableState
    struct State: Equatable {
        var tags: [Tag] = []
        var isLoaded = false
        var search = ""
        @Presents var editor: EditorFeature.State?
        var path = StackState<LabelDetailFeature.State>()

        var matches: [Tag] {
            let found = search.isEmpty ? tags : tags.filter {
                $0.name.localizedStandardContains(search) || $0.details.localizedStandardContains(search)
            }
            return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }

        /// Labels whose date has passed or is within a week, most urgent first.
        func useSoon(today: CalendarDay) -> [Tag] {
            matches
                .filter { $0.useBy.map { UseByStatus(day: $0, today: today).urgency != .later } ?? false }
                .sorted { ($0.useBy ?? today) < ($1.useBy ?? today) }
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case loaded([Tag])
        case makeLabelTapped
        case editor(PresentationAction<EditorFeature.Action>)
        case path(StackActionOf<LabelDetailFeature>)
    }

    @Dependency(\.database) var database
    @Dependency(\.uuid) var uuid

    var body: some Reducer<State, Action> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .onAppear:
                return .run { send in await send(.loaded(try await database.getTags())) }

            case .loaded(let tags):
                state.tags = tags
                state.isLoaded = true
                return .none

            case .makeLabelTapped:
                state.editor = EditorFeature.State(tag: Tag(id: uuid(), name: ""), isNew: true)
                return .none

            case .editor(.presented(.delegate(.close))):
                state.editor = nil
                return .send(.onAppear)

            case .path(.element(let id, .delegate(.deleted))):
                state.path.pop(from: id)
                return .send(.onAppear)

            case .path(.element(_, .delegate(.changed))):
                return .send(.onAppear)

            case .binding, .editor, .path:
                return .none
            }
        }
        .ifLet(\.$editor, action: \.editor) { EditorFeature() }
        .forEach(\.path, action: \.path) { LabelDetailFeature() }
    }
}
