import ComposableArchitecture
import Testing
@testable import Labelo
// This import is needed so the test target pick ups the tests
// without it bazel doesn't seem to see the tests annotated with @Tests
// TODO: Research
import XCTest


@Suite("AppFeature")
@MainActor
struct AppFeatureTests {
    private func makeStore(
        _ state: AppFeature.State = .init(), labels: [Tag] = [], hasVoiceOver: Bool = false
    ) -> TestStoreOf<AppFeature> {
        let store = TestStore(initialState: state) { AppFeature() } withDependencies: {
            $0.nfcSession.read = { throw NFCProblem.cancelled }
            $0.uuid = .incrementing
            $0.database.getTags = { labels }
            $0.speechClient = SpeechClient(speak: { _, _ in }, stop: {}, isVoiceOverRunning: { hasVoiceOver })
            $0.recording.stop = {}
            $0.date.now = .now
        }
        store.exhaustivity = .off
        return store
    }

    @Test
    func newPeopleTryItAndEndOnTheirFirstLabel() async {
        let store = makeStore()
        await store.send(.launched)
        await store.receive(\.foundLabels) { $0.welcome = WelcomeFeature.State() }
        await store.send(.welcome(.lightTapped)) { $0.welcome?.step = .answer }
        await store.send(.welcome(.nextTapped))
        await store.receive(\.welcome.showStep) { $0.welcome?.step = .voice }
        await store.send(.welcome(.readAloudTapped(true))) { $0.welcome?.readsAloud = true }
        #expect(store.state.settings.isAutoSpeechEnabled)
        await store.send(.welcome(.nextTapped)) { $0.welcome?.step = .start }
        await store.send(.welcome(.finished(.makeLabel))) { $0.welcome = nil }
        await store.receive(\.selectTab) { $0.selectedTab = .write }
        #expect(store.state.hasSeenWelcome)
    }

    @Test
    func staysQuietUnlessAsked() async {
        let store = makeStore()
        await store.send(.launched)
        await store.receive(\.foundLabels)
        await store.send(.welcome(.finished(.lookAround)))
        await store.finish()
        #expect(!store.state.settings.isAutoSpeechEnabled)
        // Looking at the introduction again changes nothing.
        store.state.settings.$isAutoSpeechEnabled.withLock { $0 = true }
        await store.send(.settings(.introductionTapped))
        await store.send(.welcome(.finished(.lookAround)))
        await store.finish()
        #expect(store.state.settings.isAutoSpeechEnabled)
    }

    @Test
    func anotherAppGetsItsAnswer() async throws {
        let opened = LockIsolated<URL?>(nil)
        let store = makeStore(labels: [Tag(name: "Tea")])
        store.dependencies.nfcSession.read = { .text("Hello") }
        store.dependencies.openURL = OpenURLEffect { opened.setValue($0); return true }
        await store.send(.callbackRequested(try #require(Callback(URL(string: "labelo://x-callback-url/scan?x-success=myapp://done")!))))
        await store.receive(\.scan.scanned)
        await store.finish()
        #expect(opened.value?.absoluteString.hasPrefix("myapp://done?title=Hello") == true)
        #expect(store.state.scan.callback == nil)
    }

    @Test
    func voiceOverSkipsTheVoiceQuestion() async {
        let store = makeStore(hasVoiceOver: true)
        await store.send(.launched)
        await store.receive(\.foundLabels)
        await store.send(.welcome(.lightTapped))
        await store.send(.welcome(.nextTapped))
        await store.receive(\.welcome.showStep) { $0.welcome?.step = .start }
    }

    @Test
    func peopleWithLabelsGoStraightIn() async {
        let store = makeStore(labels: [Tag(name: "Tea")])
        await store.send(.launched)
        await store.receive(\.foundLabels) { $0.isDeciding = false }
        #expect(store.state.welcome == nil && store.state.hasSeenWelcome)
    }

    @Test
    func aRequestDoesNotWaitForTheIntroduction() async {
        let store = makeStore()
        await store.send(.launched)
        await store.receive(\.foundLabels)
        await store.send(.requested(.scan)) { $0.welcome = nil }
        await store.receive(\.scan.scanTapped)
        #expect(!store.state.hasSeenWelcome)
    }

    @Test
    func testTabBar() async throws {
        let store = makeStore()
        await store.send(.selectTab(.tools)) { $0.selectedTab = .tools }
        await store.send(.selectTab(.scan)) { $0.selectedTab = .scan }
    }

    @Test
    func requestToScanStartsAScan() async throws {
        let store = makeStore(AppFeature.State(selectedTab: .tools))
        await store.send(.requested(.scan)) { $0.selectedTab = .scan }
        await store.receive(\.scan.scanTapped) { $0.scan.isScanning = true }
        await store.receive(\.scan.scanFailed) { $0.scan.isScanning = false }
    }

    @Test
    func requestNeverInterruptsALabelBeingMade() async throws {
        var state = AppFeature.State(selectedTab: .labels)
        state.labels.editor = EditorFeature.State(tag: Tag(name: "Half done"), isNew: true)
        let store = makeStore(state)
        await store.send(.requested(.scan))
        #expect(store.state.selectedTab == .labels)
        #expect(store.state.scan.isScanning == false)
    }
}
