import AppIntents
import ComposableArchitecture

/// Gives a shortcut the words and link of the newest scan.
struct LastTagIntent: AppIntent {
    static let title: LocalizedStringResource = "Get the last scan"
    static let description = IntentDescription("Returns what the last tag said: its link if it has one, or its words.")

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        @Shared(.recentScans) var scans
        guard let scan = scans.first else { return .result(value: "") }
        let message = AfterScan.Message(scan.content, at: scan.readAt)
        return .result(value: message.link ?? [message.title, message.text].filter { !$0.isEmpty }.joined(separator: "\n"))
    }
}
