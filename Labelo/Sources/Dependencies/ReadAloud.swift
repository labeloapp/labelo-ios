import ComposableArchitecture
import Foundation

/// Says a label: the person's own recording when there is one, otherwise the words.
struct ReadAloud {
    @Dependency(\.speechClient) var speech
    @Dependency(\.recording) var recording
    @Dependency(\.date.now) var now
    @Shared(.appStorage("speakingSpeed")) var speed: SpeakingSpeed = .normal
    @Shared(.appStorage("isAutoSpeechEnabled")) var isOn: Bool = true

    func callAsFunction(_ tag: Tag) async {
        let today = CalendarDay(now)
        guard recording.exists(tag.id) else {
            await speech.speak(tag.spoken(today: today), speed)
            return
        }
        await recording.play(tag.id)
        // A recording can't know what day it is, so a passed or close date is still spoken.
        if !Task.isCancelled, let status = tag.useBy.map({ UseByStatus(day: $0, today: today) }), status.urgency != .later {
            await speech.speak(status.spoken, speed)
        }
    }

    func callAsFunction(_ text: String) async {
        await speech.speak(text, speed)
    }

    /// Speaks what went wrong, unless VoiceOver will read it or the person has turned reading aloud off.
    func problem(_ problem: NFCProblem) async {
        guard isOn, await !speech.isVoiceOverRunning() else { return }
        await speech.speak(problem.spoken, speed)
    }

    func stop() async {
        await speech.stop()
        await recording.stop()
    }
}
