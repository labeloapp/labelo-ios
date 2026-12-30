import ComposableArchitecture
import SwiftUI

@Reducer
struct RecentScansFeature {
    @ObservableState
    struct State: Equatable {
        @Shared(.recentScans) var scans
        @Presents var result: ResultFeature.State?
        @Presents var confirmClear: AlertState<Action.Clear>?
    }

    enum Action {
        case scanTapped(RecentScan)
        case clearTapped
        case result(PresentationAction<ResultFeature.Action>)
        case confirmClear(PresentationAction<Clear>)

        enum Clear: Equatable { case confirm }
    }

    var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .scanTapped(let scan):
                state.result = ResultFeature.State(content: scan.content, isKept: true, isFromMemory: true)
                return .none

            case .clearTapped:
                state.confirmClear = AlertState {
                    TextState("Clear the list of recent scans?")
                } actions: {
                    ButtonState(role: .destructive, action: .confirm) { TextState("Clear list") }
                    ButtonState(role: .cancel) { TextState("Keep it") }
                } message: {
                    TextState("Your saved tags stay.")
                }
                return .none

            case .confirmClear(.presented(.confirm)):
                state.$scans.withLock { $0 = [] }
                return .none

            case .result, .confirmClear:
                return .none
            }
        }
        .ifLet(\.$result, action: \.result) { ResultFeature() }
        .ifLet(\.$confirmClear, action: \.confirmClear)
    }
}

struct RecentScansView: View {
    @Bindable var store: StoreOf<RecentScansFeature>

    var body: some View {
        List {
            ForEach(store.scans) { scan in
                Button { store.send(.scanTapped(scan)) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(scan.content.summary ?? "")
                            .font(.title2.weight(.bold))
                            .lineLimit(3)
                        Text(scan.readAt.formatted(date: .long, time: .shortened))
                            .font(.body)
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !store.scans.isEmpty {
                Button("Clear list", role: .destructive) { store.send(.clearTapped) }
                    .buttonStyle(.words)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .overlay {
            if store.scans.isEmpty {
                Text("Tags you scan are listed here.")
                    .font(.title2.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .padding(20)
            }
        }
        .navigationTitle("Recent scans")
        .alert($store.scope(state: \.confirmClear, action: \.confirmClear))
        .fullScreenCover(item: $store.scope(state: \.result, action: \.result)) { ResultView(store: $0) }
    }
}
