import ComposableArchitecture
import StoreKit
import SwiftUI

struct AppView: View {
    @Bindable var store: StoreOf<AppFeature>
    private let requests = AppRequests.shared
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        ZStack {
            if store.isWaiting {
                Theme.paper.ignoresSafeArea()
            } else if let welcome = store.scope(state: \.welcome, action: \.welcome) {
                WelcomeView(store: welcome)
            } else {
                tabs
            }
        }
        .tint(Theme.action)
        .modifier(AlarmWaiting())
        .onOpenURL { url in
            if let callback = Callback(url) { store.send(.callbackRequested(callback)) }
            else if let request = AppRequest(url) { requests.pending = request }
        }
        .onChange(of: store.reviewRequests) { requestReview() }
        .task { if requests.pending == nil { store.send(.launched) } }
        .onChange(of: requests.pending, initial: true) { _, request in
            guard let request else { return }
            requests.pending = nil
            store.send(.requested(request))
        }
    }

    private var settings: StoreOf<SettingsFeature> { store.scope(state: \.settings, action: \.settings) }

    private var tabs: some View {
        TabView(selection: $store.selectedTab.sending(\.selectTab)) {
            Tab("Scan", systemImage: "wave.3.right", value: LabeloTab.scan) {
                ScanView(store: store.scope(state: \.scan, action: \.scan), settings: settings)
            }
            Tab("Write", systemImage: "square.and.pencil", value: LabeloTab.write) {
                WriteView(store: store.scope(state: \.write, action: \.write))
            }
            Tab("Tools", systemImage: "square.grid.2x2.fill", value: LabeloTab.tools) {
                ToolboxView(store: store.scope(state: \.toolbox, action: \.toolbox), settings: settings)
            }
            Tab("My tags", systemImage: "tag.fill", value: LabeloTab.labels) {
                LabelsView(
                    store: store.scope(state: \.labels, action: \.labels),
                    recent: store.scope(state: \.recent, action: \.recent)
                )
            }
        }
    }
}
