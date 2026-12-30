import ComposableArchitecture
import SwiftUI

struct TagToolsView: View {
    @Bindable var store: StoreOf<TagToolsFeature>
    let tool: TagToolsFeature.Tool
    let title: String
    @State private var hasStarted = false
    @AccessibilityFocusState private var isNewsFocused: Bool

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    news.id("news")
                    if store.copy == nil {
                        switch tool {
                        case .check: start(store.report == nil ? "Scan a tag" : "Scan another", "Everything written on it, what kind of chip it has and how much room is left.")
                        case .copy: start("Scan the tag to copy", "Then hold your iPhone on the tag that gets the same content.")
                        case .erase: start("Scan the tag to erase", "It will be blank and ready to use again. You’ll be asked first.")
                        case .lock: start("Scan the tag to lock", "Nobody will be able to change it, ever. You’ll be asked first.")
                        }
                    }
                }
                .padding(20)
            }
            .onChange(of: store.state) { old, new in
                guard new.working == nil, new.problem != nil || new.outcome != nil || new.report != nil || new.copy != nil,
                      old.working != nil || old.problem != new.problem else { return }
                scroll.scrollTo("news", anchor: .top)
                isNewsFocused = true
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        // The person already said what they want, so the first scan starts by itself.
        .task {
            guard !hasStarted else { return }
            hasStarted = true
            store.send(.stopCopyingTapped)
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            store.send(.toolTapped(tool))
        }
        .alert($store.scope(state: \.confirm, action: \.confirm))
        .sensoryFeedback(.success, trigger: store.outcome) { _, outcome in outcome != nil }
    }

    private func start(_ title: String, _ purpose: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(store.working == tool ? "Hold your iPhone on the tag…" : title, systemImage: "wave.3.right") {
                store.send(.toolTapped(tool))
            }
            .buttonStyle(.big(.filled))
            .disabled(store.working != nil)
            .accessibilityHint(purpose)
            Text(purpose)
                .font(.title3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        }
    }

    /// What just happened, always at the top.
    @ViewBuilder
    private var news: some View {
        if let problem = store.problem {
            ProblemNote(problem: problem).accessibilityFocused($isNewsFocused)
            TagShopRemedy(problem: problem)
        }
        if let outcome = store.outcome {
            HeroText(outcome).accessibilityFocused($isNewsFocused)
        }
        if let copy = store.copy {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 16) {
                    HeroText(copy.title)
                    Text("Now find the tag to copy it onto.").font(.title2.weight(.medium))
                }
                .accessibilityElement(children: .combine)
                .accessibilityFocused($isNewsFocused)
                Button(store.working == .copy ? "Hold your iPhone on the tag…" : "Write the copy") {
                    store.send(.writeCopyTapped(replacing: false))
                }
                .buttonStyle(.big(.filled))
                .disabled(store.working != nil)
                if case .occupied = store.problem {
                    Button("Replace what it says") { store.send(.writeCopyTapped(replacing: true)) }
                        .buttonStyle(.big(.outlined))
                }
                Button("Stop copying") { store.send(.stopCopyingTapped) }
                    .buttonStyle(.big(.outlined))
            }
        }
        if let report = store.report { reportView(report) }
    }

    private func reportView(_ report: TagReport) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HeroText(report.title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($isNewsFocused)
            if !report.records.isEmpty { fact("On the tag", report.records.joined(separator: "\n")) }
            if report.holdsRecords {
                fact("Can it be changed?", !report.isWritable ? "No, it is locked" : report.hasPassword ? "Only with its password" : "Yes")
                fact("Room used", "\(report.used) of \(report.capacity) bytes")
            } else {
                fact("On the tag", report.needsSetUp
                    ? "Nothing yet. It is new and has to be set up first, with Format a new tag."
                    : "It can’t be written on. Use a different sticker.")
            }
            fact("Kind", [report.chip, report.maker.map { "made by \($0)" }].compactMap { $0 }.joined(separator: ", "))
            if !report.serial.isEmpty { fact("Serial number", report.serial) }
            NavigationLink { TagDetailsView(report: report) } label: {
                Label("Technical details", systemImage: "cpu")
            }
            .buttonStyle(.big(.outlined))
        }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(value)
                .font(.title2.weight(.medium))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
