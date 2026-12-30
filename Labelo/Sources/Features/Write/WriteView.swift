import ComposableArchitecture
import SwiftUI

/// Everything that can go on a tag, one touch from being written.
@Reducer
struct WriteFeature {
    @ObservableState
    struct State: Equatable {
        @Presents var editor: EditorFeature.State?
    }

    enum Action {
        case kindTapped(ActionForm.Kind)
        case editor(PresentationAction<EditorFeature.Action>)
    }

    @Dependency(\.uuid) var uuid

    var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .kindTapped(let kind):
                state.editor = EditorFeature.State(tag: Tag(id: uuid(), name: ""), isNew: true, kind: kind)
                return .none
            case .editor(.presented(.delegate(.close))):
                state.editor = nil
                return .none
            case .editor:
                return .none
            }
        }
        .ifLet(\.$editor, action: \.editor) { EditorFeature() }
    }
}

struct WriteView: View {
    @Bindable var store: StoreOf<WriteFeature>

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    ForEach(ActionForm.Kind.groups, id: \.title) { group in
                        TileGroup(title: group.title) {
                            ForEach(group.kinds) { kind in
                                Button { store.send(.kindTapped(kind)) } label: { ToolTile(title: kind.shortTitle, symbol: kind.symbol) }
                                    .accessibilityHint(kind.title)
                            }
                        }
                    }
                    TileGroup(title: "Special") {
                        NavigationLink { SecretNoteView() } label: { ToolTile(title: "Secret note", symbol: "lock.doc.fill") }
                        NavigationLink { StampView() } label: { ToolTile(title: "Link that counts scans", symbol: "number.circle.fill") }
                        NavigationLink { SecureLinkView() } label: { ToolTile(title: "Link nobody can copy", symbol: "checkmark.seal.fill") }
                        NavigationLink { FilamentView() } label: { ToolTile(title: "3D printing spool", symbol: "circle.circle.fill") }
                    }
                    TagShopOffer()
                }
                .padding(20)
            }
            .background(Theme.paper)
            .navigationTitle("Write")
            .sheet(item: $store.scope(state: \.editor, action: \.editor)) { EditorView(store: $0) }
        }
    }
}
