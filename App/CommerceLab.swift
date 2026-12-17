#if DEBUG && targetEnvironment(simulator) && canImport(GoogleMobileAds)
import GoogleMobileAds
import StoreKit
import SwiftUI

struct CommerceLab: View {
    private let ids = ["test.route.noads", "test.route.premium"]
    @State private var products: [Product] = []
    @State private var owned: Set<String> = []
    @State private var consent = false
    @State private var status = "Checking local products…"

    var body: some View {
        List {
            Section("Xcode simulation only") {
                Text("Test prices and entitlements only. Premium currently simulates ad removal.")
                Text(status)
                ForEach(products, id: \.id) { product in
                    Button(product.displayName + (owned.contains(product.id) ? " · Active" : " · " + product.displayPrice)) {
                        Task { await purchase(product) }
                    }
                    .disabled(owned.contains(product.id))
                }
                Button("Refresh local purchases") { Task { await refresh() } }
            }
            if owned.isEmpty {
                Section("AdMob test banner") {
                    Text("Loading a sample ad connects to Google and may share your IP address, device details and interactions. No route information is supplied.")
                    if consent {
                        SampleBanner().frame(height: 50)
                        Button("Remove test banner") { consent = false }
                    } else {
                        Button("Allow and load one test banner") { consent = true }
                    }
                }
                .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle("Simulator tests")
        .task {
            await refresh()
            do {
                products = try await Product.products(for: ids)
                status = products.isEmpty ? "Select Test.storekit in the Run scheme." : "Local test products"
            } catch { status = "Products unavailable." }
        }
        .task {
            for await result in StoreKit.Transaction.updates {
                await accept(result)
            }
        }
    }

    private func refresh() async {
        var current = Set<String>()
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.environment == .xcode, transaction.revocationDate == nil,
               ids.contains(transaction.productID) {
                current.insert(transaction.productID)
            }
        }
        owned = current
    }

    private func accept(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result, transaction.environment == .xcode,
              ids.contains(transaction.productID) else {
            status = "Unverified or non-local purchase ignored."
            return
        }
        await transaction.finish()
        await refresh()
    }

    private func purchase(_ product: Product) async {
        do {
            switch try await product.purchase() {
            case .success(let result): await accept(result)
            case .pending: status = "Pending approval."
            case .userCancelled: status = "Cancelled."
            @unknown default: status = "Unknown result."
            }
        } catch { status = "Test purchase failed." }
    }
}

private struct SampleBanner: UIViewRepresentable {
    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: AdSizeBanner)
        banner.adUnitID = "ca-app-pub-3940256099942544/2934735716"
        banner.load(Request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {}
}
#endif
