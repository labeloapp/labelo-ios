import AVFoundation
import NaturalLanguage
import UIKit

@MainActor
final class Speech: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var waiting: [ObjectIdentifier: CheckedContinuation<Void, Never>] = [:]

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, speed: SpeakingSpeed) async {
        synthesizer.stopSpeaking(at: .immediate)
        AudioSession.beginPlayback()

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice(for: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed.multiplier)
        await withCheckedContinuation { continuation in
            waiting[ObjectIdentifier(utterance)] = continuation
            synthesizer.speak(utterance)
        }
        if !synthesizer.isSpeaking { AudioSession.end() }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// Reads a label in its own language, choosing only among languages the person uses.
    private static func voice(for text: String) -> AVSpeechSynthesisVoice? {
        let preferred = Locale.preferredLanguages
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = preferred.compactMap {
            Locale(identifier: $0).language.languageCode.map { NLLanguage($0.identifier) }
        }
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage?.rawValue else { return nil }
        let match = preferred.first { $0.hasPrefix(language) } ?? language
        return AVSpeechSynthesisVoice(language: match) ?? AVSpeechSynthesisVoice(language: language)
    }

    private func finished(_ id: ObjectIdentifier) {
        waiting.removeValue(forKey: id)?.resume()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in finished(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in finished(id) }
    }
}

private extension SpeakingSpeed {
    var multiplier: Double {
        switch self {
        case .slow: 0.8
        case .normal: 1
        case .fast: 1.15
        }
    }
}

enum AudioSession {
    /// Labels are heard even with the silent switch on, and quieten music instead of stopping it.
    static func beginPlayback() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
    }

    static func end() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

extension SpeechClient {
    static var live: Self {
        let speech = Task { @MainActor in Speech() }

        return SpeechClient { text, speed in
            await speech.value.speak(text, speed: speed)
        } stop: {
            await speech.value.stop()
        } isVoiceOverRunning: {
            await UIAccessibility.isVoiceOverRunning
        }
    }
}
