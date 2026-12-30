import ComposableArchitecture
import SwiftUI

struct AdvancedToolsView: View {
    @Bindable var store: StoreOf<AdvancedToolsFeature>
    let tool: AdvancedToolsFeature.Tool
    let title: String
    @AccessibilityFocusState private var isNewsFocused: Bool
    @FocusState private var isTyping: Bool

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    news.id("news")
                    if let asking = store.asking {
                        passwordForm(asking)
                    } else {
                        Text("This changes the chip itself, so try a spare sticker first.")
                            .font(.title3.weight(.bold))
                            .fixedSize(horizontal: false, vertical: true)
                        switch tool {
                        case .addPassword: start("Anyone can read the tag, but only someone with the password can change it. For NTAG and MIFARE Ultralight EV1.")
                        case .removePassword: start("Do this before changing a tag that has one.")
                        case .countScans: start("Turn the chip’s own counter on or off. Read everything shows the number, under Technical details. For NTAG213, 215 and 216.")
                        case .setUp: start("For a tag that can’t hold anything yet because it came straight from the factory.")
                        }
                    }
                }
                .padding(20)
            }
            .onChange(of: store.state) { old, new in
                guard new.working == nil, new.problem != nil || new.outcome != nil || new.asking != nil,
                      old.working != nil || old.problem != new.problem else { return }
                scroll.scrollTo("news", anchor: .top)
                isNewsFocused = true
            }
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .alert($store.scope(state: \.confirm, action: \.confirm))
        .sensoryFeedback(.success, trigger: store.outcome) { _, outcome in outcome != nil }
    }

    @ViewBuilder
    private var news: some View {
        if let problem = store.problem {
            ProblemNote(problem: problem).accessibilityFocused($isNewsFocused)
            TagShopRemedy(problem: problem)
        }
        if let outcome = store.outcome {
            HeroText(outcome).accessibilityFocused($isNewsFocused)
        }
    }

    private func passwordForm(_ asking: AdvancedToolsFeature.Asking) -> some View {
        let isNew = asking.tool == .addPassword
        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                Text(asking.report.title).font(.largeTitle.weight(.heavy))
                Text(isNew ? "Choose a password for this tag" : "What is this tag’s password?").font(.title2.weight(.bold))
            }
            .accessibilityElement(children: .combine)
            .accessibilityFocused($isNewsFocused)
            if case .set(let tries?) = asking.report.password {
                Label("This tag locks for good after \(tries) wrong \(tries == 1 ? "try" : "tries").", systemImage: "exclamationmark.triangle.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.warningText)
            }
            // Shown as it is typed, because a mistake nobody noticed would shut them out.
            TextField("Password", text: $store.password, prompt: Text("Password").foregroundStyle(Theme.ink.opacity(0.65)))
                .font(.title2)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isTyping)
                .accessibilityLabel("Password")
                .padding(16)
                .overlay { RoundedRectangle(cornerRadius: Theme.cornerRadius).strokeBorder(Theme.ink, lineWidth: 2) }
            Text(isNew
                ? "Write it down somewhere safe. Labelo doesn’t keep it, and a forgotten password can’t be recovered. It stops people changing the tag by accident or as a joke. It isn’t strong enough for secrets."
                : "Capital letters matter. For a password from another app, type its eight digits, such as 1A2B3C4D.")
                .font(.title3)
            Button(store.working != nil ? "Hold your iPhone on the tag…" : isNew ? "Add this password" : "Remove the password") {
                isTyping = false
                store.send(.passwordEntered)
            }
            .buttonStyle(.big(.filled))
            .disabled(store.working != nil || TagPassword(store.password) == nil)
            Button("Leave it as it is") { store.send(.stopTapped) }
                .buttonStyle(.big(.outlined))
                .disabled(store.working != nil)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func start(_ purpose: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(store.working == tool ? "Hold your iPhone on the tag…" : "Scan the tag", systemImage: "wave.3.right") {
                store.send(.toolTapped(tool))
            }
            .buttonStyle(.big(.outlined))
            .disabled(store.working != nil)
            .accessibilityHint(purpose)
            Text(purpose)
                .font(.title3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        }
    }
}

struct RawCommandsView: View {
    @Bindable var store: StoreOf<RawCommandsFeature>
    @AccessibilityFocusState private var isNewsFocused: Bool
    @FocusState private var isTyping: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Label("For experts only. A wrong command can ruin a tag for good.", systemImage: "exclamationmark.triangle.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.warningText)

                    VStack(spacing: 12) {
                        ForEach(RawCommand.Kind.allCases) { kind in
                            ChoiceButton(title: kind.title, isChosen: store.kind == kind) { store.kind = kind }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Kind of tag")

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Commands, one on each line").font(.headline).accessibilityHidden(true)
                        TextField("Commands, one on each line", text: $store.text, prompt: Text(verbatim: store.kind.samples[0].command).foregroundStyle(Theme.ink.opacity(0.65)), axis: .vertical)
                            .font(.title3.monospaced())
                            .lineLimit(2...10)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .focused($isTyping)
                            .accessibilityLabel("Commands, one on each line")
                            .padding(16)
                            .overlay { RoundedRectangle(cornerRadius: Theme.cornerRadius).strokeBorder(Theme.ink, lineWidth: 2) }
                        Text(store.kind.help).font(.body)
                    }

                    Menu {
                        ForEach(store.kind.samples, id: \.command) { sample in
                            Button(sample.title) { store.send(.sampleTapped(sample.command)) }
                        }
                    } label: {
                        Label("Add a ready-made command", systemImage: "plus")
                    }
                    .buttonStyle(.big(.outlined))

                    if let mistake = store.mistake {
                        Label(mistake, systemImage: "exclamationmark.circle.fill")
                            .font(.title3.weight(.bold))
                            .accessibilityFocused($isNewsFocused)
                        .id("problem")
                    }
                    if let problem = store.problem {
                        ProblemNote(problem: problem).accessibilityFocused($isNewsFocused).id("problem")
                        TagShopRemedy(problem: problem)
                    }

                    Button(store.isWorking ? "Hold your iPhone on the tag…" : "Run on a tag") {
                        isTyping = false
                        store.send(.runTapped)
                    }
                    .buttonStyle(.big(.filled))
                    .disabled(store.isWorking)

                    if !store.answers.isEmpty { answers.id("answers") }
                }
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Theme.ink)
                .padding(20)
            }
            .onChange(of: store.isWorking) { _, isWorking in if !isWorking { showNews(scroll) } }
            .onChange(of: store.mistake) { _, mistake in if mistake != nil { showNews(scroll) } }
        }
        .background(Theme.paper)
        .navigationTitle("Raw commands")
        .alert($store.scope(state: \.confirm, action: \.confirm))
    }

    /// Answers and problems can land below the edge of the screen.
    private func showNews(_ scroll: ScrollViewProxy) {
        let isAnswered = !store.answers.isEmpty
        withAnimation(reduceMotion ? nil : .default) {
            scroll.scrollTo(isAnswered ? "answers" : "problem", anchor: isAnswered ? .top : .center)
        }
        isNewsFocused = true
    }

    private var answers: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Answers")
                .font(.title.weight(.bold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($isNewsFocused)
            ForEach(store.answers) { answer in
                VStack(alignment: .leading, spacing: 4) {
                    Text(answer.command).font(.headline.monospaced())
                    Text(answer.answer).font(.title3.monospaced()).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
            ShareLink(item: store.answers.map { "\($0.command)\n\($0.answer)" }.joined(separator: "\n\n")) {
                Label("Share the answers", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.big(.outlined))
        }
    }
}
