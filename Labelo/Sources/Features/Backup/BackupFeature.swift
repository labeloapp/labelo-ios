import ComposableArchitecture
import Foundation
import SwiftUI

@Reducer
struct BackupFeature {
    @ObservableState
    struct State: Equatable {
        var isWorking = false
        var export: Backup?
        var isImporting = false
        /// What happened, in words.
        var outcome: String?
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case backUpTapped
        case backupReady(Backup)
        case exported(succeeded: Bool)
        case exportClosed
        case restoreTapped
        case fileChosen(URL)
        case finished(String)
    }

    var body: some Reducer<State, Action> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .backUpTapped:
                state.isWorking = true
                state.outcome = nil
                return .run { send in
                    let backup = try await Backup.make()
                    guard !backup.labels.isEmpty else {
                        await send(.finished("There are no tags to back up yet."))
                        return
                    }
                    await send(.backupReady(backup))
                } catch: { _, send in
                    await send(.finished("The backup couldn’t be made. Try again."))
                }

            case .backupReady(let backup):
                state.isWorking = false
                state.export = backup
                return .none

            case .exported(let succeeded):
                state.export = nil
                return .send(.finished(succeeded ? "Your backup is saved." : "The backup wasn’t saved. Try again."))

            case .exportClosed:
                state.export = nil
                return .none

            case .restoreTapped:
                state.outcome = nil
                state.isImporting = true
                return .none

            case .fileChosen(let url):
                state.isWorking = true
                return .run { send in
                    let isScoped = url.startAccessingSecurityScopedResource()
                    defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                    let backup = try JSONDecoder().decode(Backup.self, from: Data(contentsOf: url))
                    let count = try await backup.restore()
                    await send(.finished(
                        count == 0 ? "Every tag in that backup is already here."
                            : count == 1 ? "1 tag is back." : "\(count) tags are back."
                    ))
                } catch: { _, send in
                    await send(.finished("That file isn’t a Labelo backup, or it couldn’t be read."))
                }

            case .finished(let words):
                state.isWorking = false
                state.outcome = words
                return .none

            case .binding:
                return .none
            }
        }
    }
}

struct BackupView: View {
    @Bindable var store: StoreOf<BackupFeature>
    @AccessibilityFocusState private var isOutcomeFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("A backup holds your tags, recordings and scan times in one file. Anyone with the file can read them, including Wi-Fi passwords, so keep it somewhere safe.")
                    .font(.title3)
                if let outcome = store.outcome {
                    Text(outcome)
                        .font(.title2.weight(.bold))
                        .accessibilityFocused($isOutcomeFocused)
                }
                Button("Save a backup", systemImage: "square.and.arrow.down") { store.send(.backUpTapped) }
                    .buttonStyle(.big(.filled))
                Button("Restore a backup", systemImage: "arrow.counterclockwise") { store.send(.restoreTapped) }
                    .buttonStyle(.big(.outlined))
                Text("Tags already on this iPhone stay as they are.")
                    .font(.title3)
            }
            .disabled(store.isWorking)
            .foregroundStyle(Theme.ink)
            .padding(20)
        }
        .background(Theme.paper)
        .navigationTitle("Backup")
        .onChange(of: store.outcome) { _, outcome in if outcome != nil { isOutcomeFocused = true } }
        .fileExporter(
            isPresented: Binding(get: { store.export != nil }, set: { if !$0 { store.send(.exportClosed) } }),
            document: store.export.map(BackupDocument.init), contentType: .json, defaultFilename: "Labelo backup"
        ) { result in
            store.send(.exported(succeeded: (try? result.get()) != nil))
        }
        .fileImporter(isPresented: $store.isImporting, allowedContentTypes: [.json]) { result in
            if let url = try? result.get() { store.send(.fileChosen(url)) }
        }
    }
}
