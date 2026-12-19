import GoogleMobileAds
import SwiftUI
import UIKit
import UserMessagingPlatform

/// Google consent (UMP) and the single Home banner. Ads are requested only after consent allows it,
/// and never on the route or navigation screens. No tracking permission (ATT) is requested.
@MainActor
final class AdsController: ObservableObject {
    static let shared = AdsController()

    @Published private(set) var canShowAds = false
    @Published private(set) var privacyChoicesRequired = false

    private var started = false
    private var gathering = false

    #if DEBUG
    /// Google's sample banner unit: test ads only in debug builds.
    static let bannerUnit = "ca-app-pub-3940256099942544/2435281174"
    #else
    static let bannerUnit = "ca-app-pub-8024879537999535/7929041886"
    #endif

    /// Called at every launch, as Google requires, before any ad request.
    func gatherConsent() async {
        guard !gathering else { return }
        gathering = true
        defer { gathering = false }
        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters()) { error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                }
            }
            try await ConsentForm.loadAndPresentIfRequired(from: nil)
        } catch {
            // Offline or form unavailable: consent gathered earlier may still allow ads.
        }
        refresh()
    }

    func showPrivacyChoices() async {
        try? await ConsentForm.presentPrivacyOptionsForm(from: nil)
        refresh()
    }

    private func refresh() {
        privacyChoicesRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        guard ConsentInformation.shared.canRequestAds else {
            canShowAds = false
            return
        }
        if !started {
            started = true
            MobileAds.shared.start(completionHandler: nil)
        }
        canShowAds = true
    }
}

/// A standard 320 × 50 banner, shown only on Home.
struct HomeBanner: View {
    @ObservedObject private var ads = AdsController.shared

    var body: some View {
        if ads.canShowAds {
            BannerSlot()
                .frame(width: 320, height: 50)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Theme.ground)
                .accessibilityLabel("Advertisement")
        }
    }
}

private struct BannerSlot: UIViewRepresentable {
    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: AdSizeBanner)
        banner.adUnitID = AdsController.bannerUnit
        banner.rootViewController = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
            .first
        banner.load(Request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {}
}
