import ComposableArchitecture
import SwiftUI

/// Every tool, in groups by what a person has in their hand.
@Reducer
struct ToolboxFeature {
    @ObservableState
    struct State: Equatable {
        var tools = TagToolsFeature.State()
        var advanced = AdvancedToolsFeature.State()

        /// Something here would be lost or confused by a scan starting now.
        var isBusy: Bool { advanced.isBusy || tools.working != nil || tools.confirm != nil }
    }

    enum Action {
        case tools(TagToolsFeature.Action)
        case advanced(AdvancedToolsFeature.Action)
    }

    var body: some Reducer<State, Action> {
        Scope(state: \.tools, action: \.tools) { TagToolsFeature() }
        Scope(state: \.advanced, action: \.advanced) { AdvancedToolsFeature() }
    }
}

struct ToolboxView: View {
    let store: StoreOf<ToolboxFeature>
    let settings: StoreOf<SettingsFeature>

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    TileGroup(title: "Tags") {
                        tagTool(.check, "Read everything", "magnifyingglass")
                        tagTool(.copy, "Copy", "doc.on.doc.fill")
                        tagTool(.erase, "Erase", "eraser.fill")
                        tagTool(.lock, "Lock forever", "lock.fill")
                        chipTool(.addPassword, "Add a password", "key.fill")
                        chipTool(.removePassword, "Remove a password", "key.slash.fill")
                        chipTool(.countScans, "Scan counter", "number")
                        chipTool(.setUp, "Format a new tag", "sparkles")
                    }
                    TileGroup(title: "Cards and things") {
                        NavigationLink { TravelCardView() } label: { ToolTile(title: "Travel card balance", symbol: "tram.fill") }
                        NavigationLink { PassportView() } label: { ToolTile(title: "Passport or ID card", symbol: "person.text.rectangle.fill") }
                        NavigationLink { FigureView() } label: { ToolTile(title: "Amiibo", symbol: "gamecontroller.fill") }
                        NavigationLink { FilamentView() } label: { ToolTile(title: "3D printing spool", symbol: "circle.circle.fill") }
                        NavigationLink { BrushHeadView() } label: { ToolTile(title: "Toothbrush head", symbol: "gauge.with.needle.fill") }
                    }
                    TileGroup(title: "Camera") {
                        NavigationLink { CodeScannerView() } label: { ToolTile(title: "Scan a QR or barcode", symbol: "qrcode.viewfinder") }
                        NavigationLink { CodeMakerView() } label: { ToolTile(title: "Make a QR code", symbol: "qrcode") }
                        NavigationLink { DocumentView() } label: { ToolTile(title: "Scan a document", symbol: "doc.viewfinder.fill") }
                        NavigationLink { ObjectScanView() } label: { ToolTile(title: "3D scan of an object", symbol: "cube.transparent.fill") }
                        NavigationLink { RoomScanView() } label: { ToolTile(title: "3D plan of a room", symbol: "square.split.bottomrightquarter.fill") }
                    }
                    TileGroup(title: "Security chips") {
                        NavigationLink { SecureLinkView() } label: { ToolTile(title: "NTAG 424 DNA", symbol: "checkmark.seal.fill") }
                        NavigationLink { IcodeView() } label: { ToolTile(title: "ICODE", symbol: "books.vertical.fill") }
                        NavigationLink { SecretNoteView() } label: { ToolTile(title: "Secret note", symbol: "lock.doc.fill") }
                        NavigationLink { RawCommandsView(store: store.scope(state: \.advanced.commands, action: \.advanced.commands)) } label: {
                            ToolTile(title: "Raw commands", symbol: "terminal.fill")
                        }
                    }
                    TileGroup(title: "Automation and more") {
                        NavigationLink { AfterScanView() } label: { ToolTile(title: "After every scan", symbol: "bolt.fill") }
                        NavigationLink { TagAlarmView() } label: { ToolTile(title: "Alarm you stop with a tag", symbol: "alarm.fill") }
                        NavigationLink { TagKindsView() } label: { ToolTile(title: "Kinds of tags", symbol: "tag.fill") }
                        TagShopLink { ToolTile(title: "Buy NFC tags", symbol: "cart.fill") }
                    }
                    TagShopNote()
                }
                .padding(20)
            }
            .background(Theme.paper)
            .navigationTitle("Tools")
            .toolbar { SettingsButton(store: settings) }
        }
    }

    private func tagTool(_ tool: TagToolsFeature.Tool, _ title: String, _ symbol: String) -> some View {
        NavigationLink {
            TagToolsView(store: store.scope(state: \.tools, action: \.tools), tool: tool, title: title)
        } label: { ToolTile(title: title, symbol: symbol) }
    }

    private func chipTool(_ tool: AdvancedToolsFeature.Tool, _ title: String, _ symbol: String) -> some View {
        NavigationLink {
            AdvancedToolsView(store: store.scope(state: \.advanced, action: \.advanced), tool: tool, title: title)
        } label: { ToolTile(title: title, symbol: symbol) }
    }
}

/// Settings opens over any tab that shows this.
struct SettingsButton: View {
    let store: StoreOf<SettingsFeature>
    @State private var isOpen = false

    var body: some View {
        Button("Settings", systemImage: "gearshape.fill") { isOpen = true }
            .sheet(isPresented: $isOpen) { SettingsView(store: store) }
            .onChange(of: store.closes) { isOpen = false }
    }
}
