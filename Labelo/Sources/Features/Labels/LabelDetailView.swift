import ComposableArchitecture
import SwiftUI

struct LabelDetailView: View {
    @Bindable var store: StoreOf<LabelDetailFeature>
    @Dependency(\.date.now) private var now
    @AccessibilityFocusState private var isNoteFocused: Bool

    private var today: CalendarDay { CalendarDay(now) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                label
                Button("Say it", systemImage: "speaker.wave.2.fill") { store.send(.speakTapped) }
                    .buttonStyle(.big(.filled))
                if let action = store.tag.action {
                    Button(action.buttonTitle, systemImage: action.symbol) { store.send(.actionTapped) }
                        .buttonStyle(.big(.outlined))
                }
                if let note = store.actionNote {
                    Text(note).font(.title3.weight(.bold)).accessibilityFocused($isNoteFocused)
                }
                Button("Change it") { store.send(.changeTapped) }
                    .buttonStyle(.big(.outlined))
                ShareLink(item: [store.tag.name, store.tag.details].filter { !$0.isEmpty }.joined(separator: "\n")) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.big(.outlined))
                history
                Button("Remove", role: .destructive) { store.send(.deleteTapped) }
                    .buttonStyle(.words)
            }
            .padding(20)
        }
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        .navigationBarTitleDisplayMode(.inline)
        .alert($store.scope(state: \.confirmDelete, action: \.confirmDelete))
        .sheet(item: $store.scope(state: \.editor, action: \.editor)) { EditorView(store: $0) }
        .onAppear { store.send(.onAppear) }
        .onChange(of: store.actionNote) { _, note in if note != nil { isNoteFocused = true } }
        .onDisappear { store.send(.onDisappear) }
        .accessibilityAction(.magicTap) { store.send(.speakTapped) }
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 16) {
            HeroText(store.tag.name)
            if let useBy = store.tag.useBy {
                UseByLine(status: UseByStatus(day: useBy, today: today)).font(.title3)
            }
            if !store.tag.details.isEmpty {
                Text(store.tag.details)
                    .font(.title2.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(store.tag.spoken(today: today))
        .accessibilityAddTraits(.isHeader)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Last scanned")
                .font(.headline)
            if store.entries.isEmpty {
                Text("Not scanned yet")
            }
            ForEach(store.entries.prefix(5)) { entry in
                Text(entry.readAt.formatted(date: .long, time: .shortened))
            }
        }
        .font(.body)
        .accessibilityElement(children: .combine)
    }
}
