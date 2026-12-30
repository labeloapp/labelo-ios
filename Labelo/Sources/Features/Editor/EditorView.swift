import ComposableArchitecture
import SwiftUI

struct EditorView: View {
    @Bindable var store: StoreOf<EditorFeature>
    @FocusState private var focus: Field?
    @AccessibilityFocusState private var spokenFocus: Spoken?

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize

    enum Field { case name, details, extra }
    private enum Spoken { case nameError, targetError, problem, done }

    /// Very large text or a phone on its side leaves room for only one pinned button.
    private var isTight: Bool { typeSize.isAccessibilitySize || verticalSize == .compact }

    var body: some View {
        NavigationStack {
            Group {
                if store.isWritten { done } else { form }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !store.isWritten {
                        Button("Cancel") { store.send(.closeTapped) }
                    }
                }
            }
            .alert($store.scope(state: \.discard, action: \.discard))
        }
        .interactiveDismissDisabled(store.hasChanges || store.isWriting)
        .onAppear {
            store.send(.onAppear)
            if store.tag.name.isEmpty { focus = store.state.needsName ? .name : .details }
        }
        .onChange(of: store.isNameMissing) { _, missing in
            if missing {
                focus = .name
                spokenFocus = .nameError
            }
        }
        .onChange(of: store.isTargetMissing) { _, missing in
            if missing {
                focus = .details
                spokenFocus = .targetError
            }
        }
        .onChange(of: store.problem) { _, problem in if problem != nil { spokenFocus = .problem } }
        .onChange(of: store.isWritten) { _, written in
            if written { spokenFocus = .done } else { focus = store.state.needsName ? .name : .details }
        }
        .sensoryFeedback(.success, trigger: store.isWritten) { _, written in written }
        .sensoryFeedback(.error, trigger: store.isNameMissing || store.isTargetMissing) { _, missing in missing }
    }

    // MARK: Form

    private var form: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    // When space is tight this scrolls with the form, so it can't cover it.
                    if isTight {
                        VStack(spacing: 12) { problems }.id("problems")
                    }
                    if store.state.needsName { nameField }
                    kindPicker
                    // Above the field, where the keyboard and the button can't cover it.
                    if store.isTargetMissing {
                        Label(store.form.kind.missing, systemImage: "exclamationmark.circle.fill")
                            .font(.headline)
                            .accessibilityFocused($spokenFocus, equals: .targetError)
                    }
                    ActionFields(form: $store.form, focus: $focus, example: example) { title, content in field(title, content: content) }
                    if !store.state.needsName { nameField }
                    useBy
                    voice
                    if isTight, store.isNew { writeMany }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.problem) { _, problem in if problem != nil { scroll.scrollTo("problems", anchor: .top) } }
        }
        .background(Theme.paper)
        .safeAreaInset(edge: .bottom) { writeArea }
        .navigationTitle(store.isNew ? "New tag" : "Change tag")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var nameTitle: String { store.state.needsName ? "Name" : "Name, if you like" }

    @ViewBuilder
    private var nameField: some View {
        field(nameTitle) {
            TextField(nameTitle, text: $store.tag.name, prompt: example("Kitchen"), axis: .vertical)
                .font(.title.weight(.bold))
                .focused($focus, equals: .name)
                .submitLabel(.next)
                .onChange(of: store.tag.name) { _, name in
                    // The name is one line, so Return moves on instead of adding another.
                    if name.contains(where: \.isNewline) {
                        store.tag.name = name.filter { !$0.isNewline }
                        focus = .details
                    }
                }
                .accessibilityLabel(nameTitle)
        }
        if store.isNameMissing {
            Label("Give it a name first.", systemImage: "exclamationmark.circle.fill")
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .accessibilityFocused($spokenFocus, equals: .nameError)
        }
    }

    /// Darker than the system's placeholder grey, which is too faint for low vision.
    private func example(_ text: LocalizedStringKey) -> Text {
        Text(text).foregroundStyle(Theme.ink.opacity(0.65))
    }

    private func field(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .accessibilityHidden(true)
            content()
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.ink.opacity(0.6), lineWidth: 2) }
        }
        .foregroundStyle(Theme.ink)
    }

    /// Most labels only say a note, so that is what this starts on.
    private var kindPicker: some View {
        NavigationLink {
            ChoiceList(
                title: "When scanned", groups: ActionForm.Kind.groups.map { ($0.title, $0.kinds) }, choice: $store.form.kind,
                name: \.title, symbol: \.symbol
            )
        } label: {
            field("When scanned") {
                HStack {
                    // The icon would break words apart at the largest sizes.
                    if !typeSize.isAccessibilitySize { Image(systemName: store.form.kind.symbol) }
                    Text(store.form.kind.title)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("When scanned")
        .accessibilityValue(store.form.kind.title)
    }

    private var useBy: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Use-by date", isOn: $store.hasUseBy)
                .toggleStyle(.wholeRow)
                .font(.headline)
                .frame(minHeight: 44)
            if store.hasUseBy {
                // Wheels rather than a calendar grid: three adjustable values are far easier with VoiceOver.
                DatePicker("Use-by date", selection: $store.useByDate, displayedComponents: .date)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var voice: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your voice")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Record a message and Labelo plays it when you scan. The recording stays on this iPhone.")
                .font(.body)
            Button(recordTitle, systemImage: store.recording == .recording ? "stop.fill" : "mic.fill") {
                store.send(.recordTapped)
            }
            .buttonStyle(.big(store.recording == .recording ? .filled : .outlined))
            // Starts and stops recording without VoiceOver talking into it.
            .accessibilityAddTraits(.startsMediaSession)
            if store.recording == .ready || (store.recording == .none && store.hasSavedRecording) {
                Button("Play recording", systemImage: "play.fill") { store.send(.playTapped) }
                    .buttonStyle(.big(.outlined))
                    .accessibilityAddTraits(.startsMediaSession)
                Button("Remove recording", role: .destructive) { store.send(.removeRecordingTapped) }
                    .buttonStyle(.words)
            }
            if store.microphoneDenied {
                Text("Labelo can’t use the microphone. You can allow it in the Settings app, under Labelo.")
                    .font(.headline)
            }
        }
        .foregroundStyle(Theme.ink)
    }

    private var recordTitle: String {
        switch store.recording {
        case .recording: "Stop recording"
        case .ready: "Record again"
        case .none: store.hasSavedRecording ? "Record again" : "Record"
        }
    }

    @ViewBuilder
    private var problems: some View {
        if let problem = store.problem {
            ProblemNote(problem: problem)
                .accessibilityFocused($spokenFocus, equals: .problem)
            TagShopRemedy(problem: problem)
            if case .occupied = problem {
                Button("Replace what it says") { store.send(.replaceTapped) }
                    .buttonStyle(.big(.outlined))
            }
        }
        if store.couldNotSave {
            Text("The tag is written, but this iPhone couldn’t save its copy. Scan the tag to keep it.")
                .font(.headline)
        }
    }

    private var writeArea: some View {
        VStack(spacing: 12) {
            if !isTight { problems }
            if !isTight, store.isNew { writeMany }
            Button(store.isWriting ? "Hold your iPhone on the tag…" : "Write to tag") {
                focus = nil
                store.send(.writeTapped)
            }
            .buttonStyle(.big(.filled))
            .disabled(store.isWriting)
            .accessibilityHint("Then hold the top of your iPhone on the tag.")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Theme.paper)
    }

    private var writeMany: some View {
        Button("Write several tags") {
            focus = nil
            store.send(.writeManyTapped)
        }
        .buttonStyle(.words)
        .disabled(store.isWriting)
        .accessibilityHint("Writes one tag after another in a single scan. Put {n} in the text to number them.")
    }

    // MARK: Done

    private var done: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HeroText(store.tag.name)
                Text(store.written > 1 ? "is on \(store.written) tags." : "is on the tag. Stick it anywhere but on metal.")
                    .font(.title.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .comesIntoFocus()
            .padding(24)
            .accessibilityElement(children: .combine)
            .accessibilityFocused($spokenFocus, equals: .done)
            if isTight { makeAnother.padding(.horizontal, 20) }
        }
        .foregroundStyle(.white)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                if !isTight { makeAnother }
                Button("Done") { store.send(.closeTapped) }
                    .buttonStyle(.big(.onLabel))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Theme.focus)
        }
        .background(Theme.focus.ignoresSafeArea())
        .toolbarBackground(.hidden, for: .navigationBar)
    }

    private var makeAnother: some View {
        Button("Make another") { store.send(.makeAnotherTapped) }
            .buttonStyle(.big(.onLabelQuiet))
    }
}

/// The one or two things the chosen action needs.
private struct ActionFields<Box: View>: View {
    @Binding var form: ActionForm
    let focus: FocusState<EditorView.Field?>.Binding
    let example: (LocalizedStringKey) -> Text
    let field: (String, () -> AnyView) -> Box

    var body: some View {
        switch form.kind {
        case .note:
            input("Details, if you like", $form.note, "How to cook it, how many to take, or a web link", lines: 2...8)
        case .webPage:
            input("Web address", $form.target, "example.com", keyboard: .URL)
        case .call:
            input("Phone number", $form.target, "033 123 456", keyboard: .phonePad, content: .telephoneNumber)
        case .faceTime:
            input("Phone number or email", $form.target, "033 123 456", keyboard: .emailAddress)
        case .message:
            input("Phone number", $form.target, "033 123 456", keyboard: .phonePad, content: .telephoneNumber)
            input("Message, if you like", $form.extra, "I’m home", at: .extra, lines: 1...5)
        case .email:
            input("Email address", $form.target, "ana@example.com", keyboard: .emailAddress, content: .emailAddress)
            input("Subject, if you like", $form.extra, "Repeat prescription", at: .extra)
        case .place:
            input("Address or place", $form.target, "Main Street 5", content: .fullStreetAddress)
        case .contact:
            input("Phone number", $form.target, "033 123 456", keyboard: .phonePad, content: .telephoneNumber)
            input("Email address", $form.extra, "ana@example.com", at: .extra, keyboard: .emailAddress, content: .emailAddress)
        case .wiFi:
            input("Network name", $form.target, "Home", keyboard: .asciiCapable)
            input("Password", $form.extra, "Leave empty if there is none", at: .extra, keyboard: .asciiCapable)
            Text("Anyone who scans the tag can read the password.").font(.body)
        case .shortcut:
            input("Name of the shortcut", $form.target, "Good night")
            Text("Type the name exactly as it is in the Shortcuts app.").font(.body)
        case .whatsApp:
            input("Phone number with country code", $form.target, "+387 61 222 333", keyboard: .phonePad, content: .telephoneNumber)
            input("Message, if you like", $form.extra, "I’m home", at: .extra, lines: 1...5)
        case .directions:
            input("Address or place", $form.target, "Main Street 5", content: .fullStreetAddress)
        case .event:
            DatePicker("Date and time", selection: $form.date)
                .font(.headline)
                .frame(minHeight: 44)
            input("Place, if you like", $form.target, "Main Street 5")
        case .profile:
            choice("Site", $form.network, SocialNetwork.social, \.title)
            input("Name of the profile", $form.target, "ana.maric", keyboard: .asciiCapable)
        case .payment:
            choice("Service", $form.payment, SocialNetwork.payments, \.title)
            input("Your name there", $form.target, "ana.maric", keyboard: .asciiCapable)
        case .review:
            input("Google Place ID", $form.target, "ChIJ…", keyboard: .asciiCapable)
            Text("Search for “Google Place ID finder” to look up the ID of your business.").font(.body)
        case .appLink:
            input("Link", $form.target, "spotify:album:123", keyboard: .URL)
            Text("The app has to be on the phone. iPhones open these from Labelo only, not from the Lock Screen.").font(.body)
        case .crypto:
            choice("Coin", $form.coin, Coin.allCases, \.title)
            input("Address", $form.target, "Paste it, so every letter is right", keyboard: .asciiCapable)
        case .bluetooth:
            input("Device address", $form.target, "00:1A:7D:DA:71:13", keyboard: .asciiCapable)
            input("Device name, if you like", $form.extra, "Headphones", at: .extra)
            Text("Android phones can pair from this tag. iPhones can’t, because iOS doesn’t allow it.").font(.body)
        case .custom:
            input("Type", $form.target, "text/plain", keyboard: .URL)
            input("Data", $form.extra, "Anything another app or machine needs", at: .extra, lines: 2...8)
        }
    }

    private func choice<Item: Hashable & Identifiable>(
        _ title: String, _ item: Binding<Item>, _ all: [Item], _ name: KeyPath<Item, String>
    ) -> some View {
        NavigationLink {
            ChoiceList(title: title, groups: [("", all)], choice: item, name: name)
        } label: {
            field(title) {
                AnyView(
                    HStack {
                        Text(item.wrappedValue[keyPath: name])
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                    }
                    .font(.title3.weight(.semibold))
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(item.wrappedValue[keyPath: name])
    }

    private func input(
        _ title: String, _ text: Binding<String>, _ sample: LocalizedStringKey, at place: EditorView.Field = .details,
        lines: ClosedRange<Int> = 1...3, keyboard: UIKeyboardType = .default, content: UITextContentType? = nil
    ) -> some View {
        let isPlain = keyboard == .default
        return field(title) {
            AnyView(
                TextField(title, text: text, prompt: example(sample), axis: .vertical)
                    .font(.title3)
                    .lineLimit(lines)
                    .keyboardType(keyboard)
                    .textContentType(content)
                    .textInputAutocapitalization(isPlain ? .sentences : .never)
                    .autocorrectionDisabled(!isPlain)
                    .focused(focus, equals: place)
                    .accessibilityLabel(title)
            )
        }
    }
}

/// Choices as large rows on a page of their own, which goes back once one is chosen.
private struct ChoiceList<Item: Hashable & Identifiable>: View {
    let title: String
    let groups: [(title: String, items: [Item])]
    @Binding var choice: Item
    let name: KeyPath<Item, String>
    var symbol: KeyPath<Item, String>?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        List {
            ForEach(groups, id: \.title) { group in
                Section {
                    ForEach(group.items) { row($0) }
                } header: {
                    if !group.title.isEmpty {
                        Text(group.title)
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                            .textCase(nil)
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ item: Item) -> some View {
        Button {
            choice = item
            dismiss()
        } label: {
            HStack(spacing: 16) {
                // The icon would break words apart at the largest sizes.
                if let symbol, !typeSize.isAccessibilitySize {
                    Image(systemName: item[keyPath: symbol]).frame(width: 34).accessibilityHidden(true)
                }
                Text(item[keyPath: name]).frame(maxWidth: .infinity, alignment: .leading)
                if item == choice { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .font(.title3.weight(item == choice ? .bold : .medium))
            .foregroundStyle(Theme.ink)
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .accessibilityAddTraits(item == choice ? .isSelected : [])
    }
}
