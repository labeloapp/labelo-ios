import ComposableArchitecture
import Foundation

/// The person's own voice for a label. Recordings are too big for a sticker, so they stay on the phone.
@DependencyClient
struct RecordingClient {
    var exists: @Sendable (_ id: UUID) -> Bool = { _ in false }
    /// Asks for the microphone if needed. Returns false when it isn't allowed.
    var start: @Sendable () async -> Bool = { false }
    /// Ends the recording and keeps it as a draft.
    var finish: @Sendable () async -> Void
    /// Plays the saved recording, or the draft when `id` is nil. Returns when it ends.
    var play: @Sendable (_ id: UUID?) async -> Void
    var stop: @Sendable () async -> Void
    /// Moves the draft into place for this label.
    var keepDraft: @Sendable (_ id: UUID) async throws -> Void
    var discardDraft: @Sendable () async -> Void
    var delete: @Sendable (_ id: UUID) async -> Void
    /// For backups.
    var data: @Sendable (_ id: UUID) -> Data? = { _ in nil }
    var restore: @Sendable (_ id: UUID, _ data: Data) throws -> Void
}

extension RecordingClient: DependencyKey {
    static let liveValue = RecordingClient.live
}

extension DependencyValues {
    var recording: RecordingClient {
        get { self[RecordingClient.self] }
        set { self[RecordingClient.self] = newValue }
    }
}
