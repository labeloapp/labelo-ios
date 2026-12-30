import ComposableArchitecture
import Foundation
import Testing

@testable import Labelo

@MainActor
@Suite("Editor Tests")
struct EditorTests {
    @Test
    func everyKindCanBeChosen() {
        let shown = ActionForm.Kind.groups.flatMap(\.kinds)
        #expect(shown.count == ActionForm.Kind.allCases.count && Set(shown) == Set(ActionForm.Kind.allCases))
    }

    private func makeStore(
        _ tag: Tag = Tag(name: ""), isNew: Bool = true,
        write: @escaping @Sendable (Tag, Bool) async throws -> Void = { _, _ in },
        onSave: @escaping @Sendable (Tag) -> Void = { _ in },
        onKeepDraft: @escaping @Sendable (UUID) -> Void = { _ in }
    ) -> TestStoreOf<EditorFeature> {
        let store = TestStore(initialState: EditorFeature.State(tag: tag, isNew: isNew)) { EditorFeature() } withDependencies: {
            $0.nfcSession.write = write
            $0.database.save = { onSave($0) }
            $0.speechClient = SpeechClient(speak: { _, _ in }, stop: {}, isVoiceOverRunning: { false })
            $0.recording.start = { true }
            $0.recording.finish = {}
            $0.recording.keepDraft = { onKeepDraft($0) }
            $0.recording.discardDraft = {}
            $0.uuid = .incrementing
            $0.date.now = Date(timeIntervalSince1970: 0)
        }
        store.exhaustivity = .off
        return store
    }

    @Test
    func needsAName() async {
        let store = makeStore()
        await store.send(.binding(.set(\.tag.name, "   ")))
        await store.send(.writeTapped) { $0.isNameMissing = true }
        #expect(!store.state.isWriting)
    }

    @Test
    func writesThenSaves() async {
        let written = LockIsolated<[Tag]>([]), saved = LockIsolated<[Tag]>([])
        let store = makeStore(write: { tag, _ in written.withValue { $0.append(tag) } },
                              onSave: { tag in saved.withValue { $0.append(tag) } })
        await store.send(.binding(.set(\.tag.name, " Tea ")))
        await store.send(.binding(.set(\.form.note, "www.example.com")))
        await store.send(.writeTapped)
        await store.receive(\.written) { $0.isWritten = true }
        #expect(written.value.map(\.name) == ["Tea"])
        #expect(written.value.first?.payload == .url(URL(string: "https://www.example.com")!))
        #expect(saved.value == written.value)
    }

    @Test
    func anActionNeedsItsDetails() async {
        let store = makeStore(Tag(name: "Pharmacy"))
        await store.send(.binding(.set(\.form.kind, .call)))
        await store.send(.writeTapped) { $0.isTargetMissing = true }
        #expect(!store.state.isWriting)
        var form = store.state.form
        // Focusing the empty field saves it unchanged, and the message has to stay.
        await store.send(.binding(.set(\.form, form)))
        #expect(store.state.isTargetMissing)
        form.target = "033 123 456"
        await store.send(.binding(.set(\.form, form))) { $0.isTargetMissing = false }
        await store.send(.writeTapped)
        await store.receive(\.written)
        #expect(store.state.tag.action == .call("033123456"))
    }

    @Test
    func aFailedWriteSavesNothing() async {
        let saved = LockIsolated(0)
        let store = makeStore(Tag(name: "Tea"), write: { _, _ in throw NFCProblem.readOnly },
                              onSave: { _ in saved.withValue { $0 += 1 } })
        await store.send(.writeTapped)
        await store.receive(\.writeFailed) { $0.problem = .readOnly }
        #expect(saved.value == 0)
    }

    @Test
    func replacesAnotherLabelOnlyWhenAsked() async {
        let store = makeStore(Tag(name: "Tea"), write: { _, replacing in
            if !replacing { throw NFCProblem.occupied("Soup") }
        })
        await store.send(.writeTapped)
        await store.receive(\.writeFailed) { $0.problem = .occupied("Soup") }
        await store.send(.replaceTapped)
        await store.receive(\.written)
    }

    @Test
    func keepsARecordingStillRunning() async {
        let kept = LockIsolated<UUID?>(nil)
        let tag = Tag(name: "Tea")
        let store = makeStore(tag, onKeepDraft: { kept.setValue($0) })
        await store.send(.recordTapped)
        await store.receive(\.recordingStarted) { $0.recording = .recording }
        await store.send(.writeTapped)
        await store.receive(\.written)
        #expect(kept.value == tag.id)
    }

    @Test
    func asksBeforeLosingChanges() async {
        let store = makeStore()
        await store.send(.binding(.set(\.form.note, "Mint")))
        await store.send(.closeTapped)
        #expect(store.state.discard != nil)
        await store.send(.discard(.presented(.confirm)))
        await store.receive(\.delegate.close)

        let untouched = makeStore()
        await untouched.send(.closeTapped)
        await untouched.receive(\.delegate.close)
    }

    @Test
    func makeAnotherStartsClean() async {
        let first = Tag(name: "Tea")
        let store = makeStore(first)
        await store.send(.writeTapped)
        await store.receive(\.written)
        await store.send(.makeAnotherTapped)
        #expect(store.state.tag.name == "")
        #expect(store.state.tag.id != first.id)
        #expect(!store.state.isWritten)
    }
}
