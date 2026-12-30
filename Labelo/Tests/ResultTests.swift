import ComposableArchitecture
import Foundation
import Testing

@testable import Labelo

@MainActor
@Suite("Result Tests", .serialized)
struct ResultTests {
    /// 1 March 2027, midday.
    private let now = CalendarDay(year: 2027, month: 3, day: 1).date

    /// Opens a label and returns everything heard, in order.
    private func heard(
        _ content: NFCSessionClient.ReadResult, voiceOver: Bool = false, hasRecording: Bool = false, readsAloud: Bool = true
    ) async -> [String] {
        let heard = LockIsolated<[String]>([])
        await withDependencies {
            $0.defaultAppStorage = UserDefaults(suiteName: UUID().uuidString)!
            $0.date.now = now
            $0.speechClient = SpeechClient(
                speak: { text, _ in heard.withValue { $0.append(text) } }, stop: {}, isVoiceOverRunning: { voiceOver }
            )
            $0.recording.exists = { _ in hasRecording }
            $0.recording.play = { _ in heard.withValue { $0.append("recording") } }
            $0.defaultAppStorage.set(readsAloud, forKey: "isAutoSpeechEnabled")
        } operation: {
            let store = TestStore(initialState: ResultFeature.State(content: content, isKept: true)) { ResultFeature() }
            store.exhaustivity = .off
            await store.send(.onAppear)
            await store.finish()
        }
        return heard.value
    }

    @Test
    func readsTheLabel() async {
        #expect(await heard(.tag(Tag(name: "Tea", payload: .text("Mint")))) == ["Tea. Mint"])
        #expect(await heard(.tag(Tag(name: "Dr. Oetker mix!", payload: .text("Stir.\n")))) == ["Dr. Oetker mix! Stir."])
        #expect(await heard(.tag(Tag(
            name: "Curry", payload: .text("Top drawer"), useBy: CalendarDay(year: 2027, month: 3, day: 1)
        ))).first?.hasPrefix("Curry. Use today") == true)
        #expect(await heard(.empty) == ["This tag is blank. Nothing is written on it yet."])
    }

    @Test
    func staysQuietWhenAskedOrWhenVoiceOverReads() async {
        let tea = NFCSessionClient.ReadResult.tag(Tag(name: "Tea"))
        #expect(await heard(tea, readsAloud: false).isEmpty)
        #expect(await heard(tea, voiceOver: true).isEmpty)
        #expect(await heard(tea, voiceOver: true, hasRecording: true) == ["recording"])
    }

    @Test
    func aRecordingStillWarnsAboutAPassedDate() async {
        let past = Tag(name: "Curry", useBy: CalendarDay(year: 2027, month: 2, day: 26))
        let heard = await heard(.tag(past), hasRecording: true)
        #expect(heard.count == 2)
        #expect(heard.first == "recording")
        #expect(heard.last?.hasPrefix("Past its date by 3 days") == true)
    }

    @Test
    func opensLinks() async {
        let url = URL(string: "https://example.com")!
        let opened = LockIsolated<URL?>(nil)
        let store = TestStore(initialState: ResultFeature.State(content: .content(.url(url), title: ""), isKept: false)) {
            ResultFeature()
        } withDependencies: {
            $0.openURL = OpenURLEffect { opened.setValue($0); return true }
            $0.speechClient = SpeechClient(speak: { _, _ in }, stop: {}, isVoiceOverRunning: { false })
            $0.recording.stop = {}
        }
        await store.send(.actionTapped)
        await store.receive(\.actionFinished)
        await store.finish()
        #expect(opened.value == url)
    }

    @Test
    func keepingSavesTheLabel() async {
        let tag = Tag(name: "Tea")
        let saved = LockIsolated<Tag?>(nil), entry = LockIsolated<HistoryEntry?>(nil)
        let store = TestStore(initialState: ResultFeature.State(content: .tag(tag), isKept: false)) {
            ResultFeature()
        } withDependencies: {
            $0.database.save = { saved.setValue($0) }
            $0.database.saveHistoryEntry = { entry.setValue($0) }
            $0.uuid = .incrementing
            $0.date.now = now
        }
        await store.send(.keepTapped)
        await store.receive(\.kept) { $0.isKept = true }
        #expect(saved.value == tag)
        #expect(entry.value?.tag == tag)
    }
}
