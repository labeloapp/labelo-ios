import Foundation

/// Another app asking for a scan: labelo://x-callback-url/scan?x-success=myapp://done
struct Callback: Equatable {
    let success: URL

    init?(_ url: URL) {
        guard url.scheme == "labelo", url.host() == "x-callback-url", url.path() == "/scan",
              let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "x-success" })?.value,
              let success = URL(string: text), let scheme = success.scheme?.lowercased(),
              // Only back to an app. A web page must not be able to collect what is on someone's tags.
              !["http", "https", "labelo", "file", "javascript", "data", "shortcuts"].contains(scheme) else { return nil }
        self.success = success
    }

    func answer(_ message: AfterScan.Message) -> URL? {
        var parts = URLComponents(url: success, resolvingAgainstBaseURL: false)
        let own = parts?.queryItems ?? []
        parts?.queryItems = own + [
            .init(name: "title", value: message.title), .init(name: "text", value: message.text), .init(name: "link", value: message.link ?? "")
        ]
        return parts?.url
    }
}
