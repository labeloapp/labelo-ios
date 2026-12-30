import ComposableArchitecture
import GoogleMobileAds
import OSLog
import SwiftUI
import UserMessagingPlatform

private let adLog = Logger(subsystem: "app.labelo", category: "ads")

/// One small banner at the end of My labels. Nothing about ads happens before that list is shown.
@DependencyClient
struct AdsClient: Sendable {
    /// Asks for consent where the law needs it. Returns whether an ad may be loaded.
    var prepare: @Sendable () async -> Bool = { false }
    /// Whether the person has a consent choice they can go back and change.
    var hasChoices: @Sendable () -> Bool = { false }
    var showChoices: @Sendable () async -> Void
}

extension AdsClient: DependencyKey {
    static let liveValue = AdsClient {
        #if targetEnvironment(simulator)
        // Launch with `-hidesAds YES` to take App Store pictures.
        if UserDefaults.standard.bool(forKey: "hidesAds") { return false }
        #endif
        return await LiveAds.shared.prepare()
    } hasChoices: {
        ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    } showChoices: {
        try? await ConsentForm.presentPrivacyOptionsForm(from: nil)
    }
}

extension DependencyValues {
    var ads: AdsClient {
        get { self[AdsClient.self] }
        set { self[AdsClient.self] = newValue }
    }
}

@MainActor
private final class LiveAds {
    static let shared = LiveAds()
    private var preparation: Task<Void, Never>?

    func prepare() async -> Bool {
        let task = preparation ?? Task {
            do {
                try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
                try await ConsentForm.loadAndPresentIfRequired(from: nil)
            } catch {
                // Offline or not set up yet: an earlier choice still counts.
                adLog.error("Consent: \(error.localizedDescription, privacy: .public)")
            }
            guard ConsentInformation.shared.canRequestAds else { return }
            let ads = MobileAds.shared
            // An ad must never talk over a label, and ads here don't follow anyone around.
            ads.isApplicationMuted = true
            ads.requestConfiguration.publisherPrivacyPersonalizationState = .disabled
            ads.requestConfiguration.maxAdContentRating = .general
            await ads.start()
        }
        preparation = task
        await task.value
        return ConsentInformation.shared.canRequestAds
    }
}

struct AdRow: View {
    @Dependency(\.ads) private var ads
    @State private var isAllowed = false
    @State private var isLoaded = false
    @State private var hasFailed = false

    var body: some View {
        // The row is always here, because an empty one would never start its task.
        VStack(alignment: .leading, spacing: 6) {
            if isLoaded {
                // Said first, so nobody mistakes it for a label.
                Text("Advertisement")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
            }
            if isAllowed, !hasFailed {
                // Full size from the start: Google doesn't fill a banner that is smaller while it loads.
                Banner(isLoaded: $isLoaded, hasFailed: $hasFailed)
                    .frame(width: AdSizeBanner.size.width, height: AdSizeBanner.size.height)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 1)
        .padding(.top, isLoaded ? 32 : 0)
        .accessibilityHidden(!isLoaded)
        .listRowSeparator(.hidden)
        .task { isAllowed = await ads.prepare() }
    }
}

private struct Banner: UIViewRepresentable {
    @Binding var isLoaded: Bool
    @Binding var hasFailed: Bool

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: AdSizeBanner)
        // Google's test unit while developing: tapping real ads in your own app can close the AdMob account.
        #if DEBUG
        banner.adUnitID = "ca-app-pub-3940256099942544/2934735716"
        #else
        banner.adUnitID = "ca-app-pub-9364796125673713/3385033893"
        #endif
        banner.delegate = context.coordinator
        banner.load(Request())
        return banner
    }

    func updateUIView(_ banner: BannerView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(isLoaded: $isLoaded, hasFailed: $hasFailed) }

    final class Coordinator: NSObject, BannerViewDelegate {
        let isLoaded: Binding<Bool>
        let hasFailed: Binding<Bool>

        init(isLoaded: Binding<Bool>, hasFailed: Binding<Bool>) {
            self.isLoaded = isLoaded
            self.hasFailed = hasFailed
        }

        func bannerViewDidReceiveAd(_ bannerView: BannerView) { isLoaded.wrappedValue = true }
        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: any Error) {
            adLog.error("Banner: \(error.localizedDescription, privacy: .public)")
            // A banner already showing stays when only its refresh fails.
            if !isLoaded.wrappedValue { hasFailed.wrappedValue = true }
        }
    }
}
