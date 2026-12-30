import AVFoundation
import Foundation

@MainActor
final class Recorder: NSObject, AVAudioPlayerDelegate {
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var playing: CheckedContinuation<Void, Never>?

    nonisolated static func url(for id: UUID) -> URL {
        URL.applicationSupportDirectory.appending(path: "Recordings/\(id.uuidString).m4a")
    }

    private static let draft = URL.temporaryDirectory.appending(path: "draft.m4a")

    func start() async -> Bool {
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        stop()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker])
            try session.setActive(true)
            let recorder = try AVAudioRecorder(url: Self.draft, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1
            ])
            self.recorder = recorder
            return recorder.record(forDuration: 60)
        } catch {
            return false
        }
    }

    func finish() {
        recorder?.stop()
        recorder = nil
        AudioSession.end()
    }

    func play(_ id: UUID?) async {
        stop()
        AudioSession.beginPlayback()
        guard let player = try? AVAudioPlayer(contentsOf: id.map(Self.url(for:)) ?? Self.draft) else { return }
        player.delegate = self
        self.player = player
        await withCheckedContinuation { continuation in
            playing = continuation
            if !player.play() { ended() }
        }
        AudioSession.end()
    }

    func stop() {
        player?.stop()
        ended()
    }

    func keepDraft(for id: UUID) throws {
        let target = Self.url(for: id)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: target.path) {
            _ = try FileManager.default.replaceItemAt(target, withItemAt: Self.draft)
        } else {
            try FileManager.default.moveItem(at: Self.draft, to: target)
        }
    }

    func discardDraft() {
        recorder?.stop()
        recorder = nil
        stop()
        try? FileManager.default.removeItem(at: Self.draft)
    }

    private func ended() {
        player = nil
        playing?.resume()
        playing = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in
            if let current = self.player, ObjectIdentifier(current) == id { ended() }
        }
    }
}

extension RecordingClient {
    static var live: RecordingClient {
        let recorder = Task { @MainActor in Recorder() }

        return RecordingClient(
            exists: { FileManager.default.fileExists(atPath: Recorder.url(for: $0).path) },
            start: { await recorder.value.start() },
            finish: { await recorder.value.finish() },
            play: { await recorder.value.play($0) },
            stop: { await recorder.value.stop() },
            keepDraft: { try await recorder.value.keepDraft(for: $0) },
            discardDraft: { await recorder.value.discardDraft() },
            delete: { try? FileManager.default.removeItem(at: Recorder.url(for: $0)) },
            data: { try? Data(contentsOf: Recorder.url(for: $0)) },
            restore: { id, data in
                let url = Recorder.url(for: id)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
            }
        )
    }
}
