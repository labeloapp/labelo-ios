import ComposableArchitecture
import SwiftUI

struct LabelsView: View {
    @Bindable var store: StoreOf<LabelsFeature>
    let recent: StoreOf<RecentScansFeature>
    @Dependency(\.date.now) private var now

    private var today: CalendarDay { CalendarDay(now) }

    var body: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
            Group {
                if store.isLoaded, store.tags.isEmpty { empty } else { list }
            }
            .navigationTitle("My tags")
            .toolbar {
                NavigationLink { RecentScansView(store: recent) } label: { Label("Recent scans", systemImage: "clock.arrow.circlepath") }
                Button("Write a tag", systemImage: "plus") { store.send(.makeLabelTapped) }
            }
            .onAppear { store.send(.onAppear) }
            .sheet(item: $store.scope(state: \.editor, action: \.editor)) { EditorView(store: $0) }
        } destination: { LabelDetailView(store: $0) }
    }

    private var list: some View {
        let soon = store.state.useSoon(today: today)
        let soonIDs = Set(soon.map(\.id))

        return List {
            if !soon.isEmpty {
                Section { ForEach(soon, content: row) } header: { header("Check these first") }
            }
            Section { ForEach(store.matches.filter { !soonIDs.contains($0.id) }, content: row) } header: {
                if !soon.isEmpty { header("Everything else") }
            }
            // Last, so it never comes between someone and their tags.
            if store.isLoaded, store.search.isEmpty { AdRow() }
        }
        .listStyle(.plain)
        .searchable(text: $store.search, prompt: "Find a tag")
        .overlay {
            if store.isLoaded, store.matches.isEmpty { ContentUnavailableView.search(text: store.search) }
        }
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(Theme.ink)
    }

    private func row(_ tag: Tag) -> some View {
        NavigationLink(state: LabelDetailFeature.State(tag: tag)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tag.name)
                    .font(.title2.weight(.bold))
                if let useBy = tag.useBy {
                    UseByLine(status: UseByStatus(day: useBy, today: today))
                }
                if !tag.details.isEmpty {
                    Text(tag.details)
                        .font(.body)
                        .lineLimit(2)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.vertical, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tag.spoken(today: today))
        }
    }

    private var empty: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HeroText("No tags yet")
                Text("Tags you write are listed here, so you can look at them or change them later. Everything you scan is under Recent scans.")
                    .font(.title2.weight(.medium))
                Button("Write a tag") { store.send(.makeLabelTapped) }
                    .buttonStyle(.big(.filled))
                TagShopOffer()
            }
            .foregroundStyle(Theme.ink)
            .padding(20)
        }
    }
}
