import ComposableArchitecture
import Foundation
import Testing

@testable import Labelo

@MainActor
@Suite("Scan Tests")
struct ScanTests {
    private let tag = Tag(name: "Tea", payload: .text("Mint"))

    private func makeStore(
        saved: [Tag] = [],
        read: @escaping @Sendable () async throws -> NFCSessionClient.ReadResult,
        onSave: @escaping @Sendable (Tag) -> Void = { _ in },
        onHistory: @escaping @Sendable (HistoryEntry) -> Void = { _ in },
        onSpeak: @escaping @Sendable (String) -> Void = { _ in }
    ) -> TestStoreOf<ScanFeature> {
        let store = TestStore(initialState: ScanFeature.State()) { ScanFeature() } withDependencies: {
            $0.nfcSession.read = read
            $0.recording.stop = {}
            $0.recording.exists = { _ in false }
            $0.database.getTags = { saved }
            $0.database.save = { onSave($0) }
            $0.database.saveHistoryEntry = { onHistory($0) }
            $0.speechClient = SpeechClient(speak: { text, _ in onSpeak(text) }, stop: {}, isVoiceOverRunning: { false })
            $0.uuid = .incrementing
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.continuousClock = ImmediateClock()
        }
        store.exhaustivity = .off
        return store
    }

    @Test
    func knownLabelIsUpdatedFromTheTagAndRemembered() async {
        let saves = LockIsolated<[Tag]>([]), entries = LockIsolated<[HistoryEntry]>([])
        var old = tag
        old.name = "Coffee"
        let store = makeStore(saved: [old], read: { [tag] in .tag(tag) },
                              onSave: { tag in saves.withValue { $0.append(tag) } },
                              onHistory: { entry in entries.withValue { $0.append(entry) } })
        await store.send(.scanTapped) { $0.isScanning = true }
        await store.receive(\.scanned) {
            $0.isScanning = false
            $0.result = ResultFeature.State(content: .tag(tag), isKept: true)
        }
        #expect(saves.value == [tag])
        #expect(entries.value.map(\.tag) == [tag])
    }

    @Test
    func labelFromAnotherPhoneIsShownButNotSaved() async {
        let saves = LockIsolated(0)
        let store = makeStore(read: { [tag] in .tag(tag) }, onSave: { _ in saves.withValue { $0 += 1 } })
        await store.send(.scanTapped)
        await store.receive(\.scanned) { $0.result = ResultFeature.State(content: .tag(tag), isKept: false) }
        #expect(saves.value == 0)
    }

    @Test
    func problemsAreShownAndSpoken() async {
        let spoken = LockIsolated<[String]>([])
        let store = makeStore(read: { throw NFCProblem.timedOut }, onSpeak: { text in spoken.withValue { $0.append(text) } })
        await store.send(.scanTapped)
        await store.receive(\.scanFailed) { $0.problem = .timedOut }
        await store.finish()
        #expect(spoken.value == [NFCProblem.timedOut.spoken])
    }

    @Test
    func closingTheScanIsNotAProblem() async {
        let store = makeStore(read: { throw NFCProblem.cancelled })
        await store.send(.scanTapped)
        await store.receive(\.scanFailed) {
            $0.isScanning = false
            $0.problem = nil
        }
    }

    @Test
    func blankTagLeadsToMakingALabel() async {
        let store = makeStore(read: { .empty })
        await store.send(.scanTapped)
        await store.receive(\.scanned)
        await store.send(.result(.presented(.makeLabelTapped)))
        await store.receive(\.openEditor) { $0.result = nil }
        #expect(store.state.editor?.tag.name == "")
        #expect(store.state.editor?.replaces == false)
    }

    @Test
    func scanAnotherStartsAgain() async {
        let store = makeStore(read: { .text("Bus stop") })
        await store.send(.scanTapped)
        await store.receive(\.scanned)
        await store.send(.result(.presented(.scanAnotherTapped)))
        await store.receive(\.scanTapped) { $0.isScanning = true }
        await store.receive(\.scanned)
    }
}
