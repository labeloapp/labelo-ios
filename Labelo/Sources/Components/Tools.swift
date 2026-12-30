import SwiftUI

/// What one tool is doing. Every tool page shows this in the same place and the same way.
@MainActor @Observable
final class ToolRun {
    private(set) var isWorking = false
    var problem: NFCProblem?
    var outcome: String?

    /// Runs the work unless something is already running. The words it returns say how it went.
    func callAsFunction(_ work: @escaping () async throws -> String?) {
        guard !isWorking else { return }
        (isWorking, problem, outcome) = (true, nil, nil)
        Task {
            do { outcome = try await work() } catch let error as NFCProblem {
                if error != .cancelled {
                    problem = error
                    Task { await ReadAloud().problem(error) }
                }
            } catch is CancellationError {
            } catch is CardRefused {
                problem = .other(title: "The chip said no", advice: "It may be protected, or not the kind this tool is for.")
            } catch {
                problem = .movedAway
            }
            isWorking = false
        }
    }
}

/// A page for one tool: how it went at the top, then what the tool needs.
struct ToolPage<Content: View>: View {
    let title: String
    let purpose: String
    let run: ToolRun
    @ViewBuilder let content: () -> Content
    @AccessibilityFocusState private var isNewsFocused: Bool

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Group {
                        if let problem = run.problem {
                            ProblemNote(problem: problem)
                        } else if let outcome = run.outcome {
                            Label(outcome, systemImage: "checkmark.circle.fill").font(.title2.weight(.bold))
                        } else {
                            Text(purpose).font(.title3)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityFocused($isNewsFocused)
                    TagShopRemedy(problem: run.problem)
                    content()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .id("top")
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: run.isWorking) { _, isWorking in
                guard !isWorking, run.problem != nil || run.outcome != nil else { return }
                scroll.scrollTo("top", anchor: .top)
                isNewsFocused = true
            }
        }
        .foregroundStyle(Theme.ink)
        .tint(Theme.action)
        .background(Theme.paper)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: run.outcome) { _, outcome in outcome != nil }
    }
}

/// The main button of a tool that needs a tag.
struct ScanButton: View {
    let title: String
    let run: ToolRun
    var kind: BigButtonStyle.Kind = .filled
    let action: () -> Void

    var body: some View {
        Button(run.isWorking ? "Hold your iPhone on the tag…" : title, systemImage: "wave.3.right", action: action)
            .buttonStyle(.big(kind))
            .disabled(run.isWorking)
            .accessibilityHint("Then hold the top of your iPhone on the tag.")
    }
}

/// One fact with its name above it, read as one thing.
struct Fact: View {
    let title: String
    let value: String

    init(_ title: String, _ value: String) { (self.title, self.value) = (title, value) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(value).font(.title3.weight(.medium)).textSelection(.enabled)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// A box to type in, with its name above it.
struct EntryField: View {
    let title: String
    @Binding var text: String
    var sample = ""
    var lines = 1...4
    var keyboard: UIKeyboardType = .default
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(sample).foregroundStyle(Theme.ink.opacity(0.65)), axis: .vertical)
                .font(.title3)
                .lineLimit(lines)
                .keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .default ? .sentences : .never)
                .autocorrectionDisabled(keyboard != .default)
                .focused($isFocused)
                .submitLabel(isShort ? .done : .return)
                .onChange(of: text) { old, new in
                    // Return closes the keyboard. Pasted words keep their lines.
                    guard isShort, isFocused, new.count == old.count + 1, new.filter({ !$0.isNewline }) == old else { return }
                    text = old
                    isFocused = false
                }
                .accessibilityLabel(title)
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.ink.opacity(0.6), lineWidth: 2) }
        }
    }

    private var isShort: Bool { lines.upperBound <= 4 }
}

/// A place to go, as a tile. Two side by side at everyday text sizes, one under the other at large ones.
struct ToolTile: View {
    let title: String
    let symbol: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize >= .xxxLarge
        let layout = isLarge ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        layout {
            // The icon would break words apart at the largest sizes.
            if !typeSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.action)
                    .frame(height: 28)
                    .accessibilityHidden(true)
            }
            if !isLarge { Spacer(minLength: 14) }
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: isLarge ? 60 : 104, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Theme.ink)
        .background(Theme.tile, in: .rect(cornerRadius: Theme.cornerRadius))
        .contentShape(.rect(cornerRadius: Theme.cornerRadius))
    }
}

/// A named group of tiles.
struct TileGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.weight(.bold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Group(subviews: content()) { tiles in
                // An odd one out goes first and gets the whole width, so no row ends in a hole.
                let columns = typeSize >= .xxxLarge ? 1 : 2, lead = tiles.count % columns
                if lead == 1 { tiles[0] }
                ForEach(Array(stride(from: lead, to: tiles.count, by: columns)), id: \.self) { start in
                    HStack(spacing: 12) { ForEach(start..<min(start + columns, tiles.count), id: \.self) { tiles[$0] } }
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
                .buttonStyle(.plain)
        }
    }
}

/// Like `EntryField`, for words nobody nearby should see.
struct SecretField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).accessibilityHidden(true)
            SecureField(title, text: $text, prompt: Text(""))
                .font(.title3)
                .accessibilityLabel(title)
                .padding(16)
                .frame(minHeight: 60)
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.ink.opacity(0.6), lineWidth: 2) }
        }
    }
}
