import ComposableArchitecture
import SwiftUI

/// What happens by itself after a scan. Everything is off until the person turns it on.
struct AfterScan: Codable, Equatable, Sendable {
    var opensLinks = false
    /// The name of a shortcut in Apple's Shortcuts app. Empty means none.
    var shortcut = ""
    /// Where to send each scan. Empty means nowhere.
    var address = ""

    var isOn: Bool { opensLinks || !shortcut.isEmpty || webhook != nil }

    var webhook: URL? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), url.host() != nil else { return nil }
        switch url.scheme?.lowercased() {
        case "https": return url
        // Without encryption only to something at home, such as Home Assistant.
        case "http": return Self.isAtHome(url.host() ?? "") ? url : nil
        default: return nil
        }
    }

    static func isAtHome(_ host: String) -> Bool {
        if host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard parts.count == 4, host.filter({ $0 == "." }).count == 3 else { return false }
        return parts[0] == 10 || parts[0] == 127 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1]))
    }

    struct Message: Encodable, Equatable {
        var event = "scan"
        let scannedAt: Date
        let title: String
        let text: String
        let link: String?
        /// Labelo's own number for the tag, when Labelo wrote it.
        let tag: String?

        init(_ result: NFCSessionClient.ReadResult, at date: Date) {
            let state = ResultFeature.State(content: result, isKept: true)
            (scannedAt, title, text) = (date, state.title, state.details ?? "")
            link = state.action?.url?.absoluteString
            if case .tag(let label) = result { tag = label.id.uuidString } else { tag = nil }
        }
    }

    static func request(to url: URL, _ message: Message, password: String?) throws -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let password, !password.isEmpty { request.setValue("Bearer " + password, forHTTPHeaderField: "Authorization") }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        request.httpBody = try encoder.encode(message)
        return request
    }

    /// Returns words only when something went wrong.
    func callAsFunction(_ result: NFCSessionClient.ReadResult, at date: Date) async -> String? {
        guard result != .empty, result != .unknown else { return nil }
        var problems: [String] = []
        let message = Message(result, at: date)
        if let webhook {
            do { try await Self.send(message, to: webhook) } catch { problems.append("The scan couldn’t be sent to \(webhook.host() ?? "your address").") }
        }
        // Only one thing can come to the front, and a shortcut gets the link too.
        if !shortcut.isEmpty {
            var parts = URLComponents(string: "shortcuts://run-shortcut")!
            parts.queryItems = [.init(name: "name", value: shortcut), .init(name: "input", value: "text"),
                                .init(name: "text", value: message.link ?? [message.title, message.text].filter { !$0.isEmpty }.joined(separator: "\n"))]
            if let url = parts.url, await !UIApplication.shared.open(url) { problems.append("The shortcut couldn’t be started.") }
        } else if opensLinks, let action = ResultFeature.State(content: result, isKept: true).action, action.opensByItself {
            _ = await ActionRunner()(action)
        }
        return problems.isEmpty ? nil : problems.joined(separator: " ")
    }

    static let passwordName = "webhook"

    static func send(_ message: Message, to url: URL) async throws {
        let password = KeyStore.load(passwordName).map { String(decoding: $0, as: UTF8.self) }
        let (_, response) = try await URLSession.shared.data(for: try request(to: url, message, password: password))
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else { throw URLError(.badServerResponse) }
    }
}

extension LabelAction {
    /// Only pages and places. A tag should never start a call, a message or a shortcut without being asked.
    var opensByItself: Bool {
        switch self {
        case .openPage(let url): ["http", "https"].contains(url.scheme?.lowercased())
        case .profile, .place, .directions: true
        default: false
        }
    }
}

extension SharedKey where Self == FileStorageKey<AfterScan>.Default {
    static var afterScan: Self { Self[.fileStorage(.applicationSupportDirectory.appending(path: "AfterScan.json")), default: AfterScan()] }
}

struct AfterScanView: View {
    @State private var run = ToolRun()
    @State private var password = ""
    @Shared(.afterScan) private var steps

    var body: some View {
        ToolPage(title: "After every scan", purpose: "Choose what Labelo does by itself when a tag is read.", run: run) {
            Toggle("Open web pages and places right away", isOn: Binding($steps.opensLinks)).toggleStyle(.wholeRow)
            Text("Calls, messages and shortcuts on a tag still wait for you.").font(.body)
            Divider()
            EntryField(title: "Run a shortcut", text: Binding($steps.shortcut), sample: "Name in the Shortcuts app")
            Text("The shortcut gets the link or the words from the tag as its input.").font(.body)
            Divider()
            EntryField(title: "Send to a web address (webhook)", text: Binding($steps.address), sample: "https://example.com/scan", keyboard: .URL)
            if !steps.address.isEmpty, steps.webhook == nil {
                Text("Use an address that starts with https. Addresses at home can start with http.").font(.body.weight(.semibold))
            }
            SecretField(title: "Password, if it needs one", text: $password)
            Text("Every scan goes there as JSON: the time, the words and the link. That works with Zapier, Make, n8n and Home Assistant. The password is sent as a Bearer token.").font(.body)
            Button(run.isWorking ? "Sending…" : "Send a test") {
                guard let url = steps.webhook else { return }
                run {
                    do { try await AfterScan.send(.init(.text("This is a test from Labelo"), at: .now), to: url) } catch {
                        throw NFCProblem.other(title: "The test didn’t arrive", advice: "Check the address and the password. It has to answer with a status between 200 and 299.")
                    }
                    return "The test arrived."
                }
            }
            .buttonStyle(.big(.outlined))
            .disabled(steps.webhook == nil || run.isWorking)
        }
        .onAppear { password = KeyStore.load(AfterScan.passwordName).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        .onChange(of: password) { _, new in
            if new.isEmpty { KeyStore.delete(AfterScan.passwordName) } else { try? KeyStore.save(Data(new.utf8), as: AfterScan.passwordName) }
        }
    }
}
