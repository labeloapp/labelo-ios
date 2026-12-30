import ComposableArchitecture
import Foundation

/// When to ask for an App Store review: after Labelo has been useful a few times, on more than one day,
/// and once for each version. iOS decides whether the question really shows, at most three times a year.
struct ReviewMoment: Codable, Equatable {
    static let page = URL(string: "https://apps.apple.com/app/id6737562761?action=write-review")!

    static let successesNeeded = 5
    static let daysNeeded = 2.0

    /// Tags read or written since the last time it asked.
    var successes = 0
    var firstSuccess: Date?
    var askedVersion: String?

    mutating func succeeded(at date: Date) {
        successes += 1
        firstSuccess = firstSuccess ?? date
    }

    func isRight(at date: Date, version: String) -> Bool {
        guard let firstSuccess, askedVersion != version, successes >= Self.successesNeeded else { return false }
        return date.timeIntervalSince(firstSuccess) >= Self.daysNeeded * 24 * 60 * 60
    }

    mutating func asked(version: String) {
        self = ReviewMoment(askedVersion: version)
    }

    static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
}

extension SharedKey where Self == FileStorageKey<ReviewMoment>.Default {
    static var reviewMoment: Self {
        Self[.fileStorage(.applicationSupportDirectory.appending(component: "review.json")), default: ReviewMoment()]
    }
}
