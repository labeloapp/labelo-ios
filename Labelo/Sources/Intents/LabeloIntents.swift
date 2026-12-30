import AppIntents
import Foundation
import Observation

enum AppRequest: String, Sendable {
    case scan, makeLabel

    /// Opened by the widgets.
    var url: URL { URL(string: "labelo://\(rawValue)")! }

    init?(_ url: URL) {
        guard url.scheme == "labelo", let request = Self.allCases.first(where: { $0.url == url }) else { return nil }
        self = request
    }
}

extension AppRequest: CaseIterable {}

/// Carries a request from Siri, Shortcuts or the Action button to the app's screen.
@MainActor @Observable
final class AppRequests {
    static let shared = AppRequests()
    var pending: AppRequest?
}

struct ScanTagIntent: AppIntent {
    static let title: LocalizedStringResource = "Scan a tag"
    static let description = IntentDescription("Opens Labelo and starts a scan.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRequests.shared.pending = .scan
        return .result()
    }
}

struct MakeLabelIntent: AppIntent {
    static let title: LocalizedStringResource = "Write a tag"
    static let description = IntentDescription("Opens Labelo with a new tag to fill in.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRequests.shared.pending = .makeLabel
        return .result()
    }
}
