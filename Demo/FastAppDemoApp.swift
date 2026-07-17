import SwiftUI
import FastApp

// MARK: - Mock entitlement provider (so the demo needs no StoreKit config)

/// Returns fake products and simulates a successful purchase, so we can drive the
/// real paywall WebView + purchase flow on the simulator without App Store setup.
final class MockEntitlementProvider: EntitlementProvider, @unchecked Sendable {
    private var entitled = false

    func products(for identifiers: [String]) async throws -> [ProductInfo] {
        [
            ProductInfo(id: "pro.monthly", name: "Monthly", description: "Pro monthly",
                        displayPrice: "₹499.00", rawPrice: 499, currencyCode: "INR",
                        period: "1 month", periodUnit: "month", periodValue: 1,
                        hasTrial: true, trialPeriod: "7 days", trialDays: 7),
            ProductInfo(id: "pro.yearly", name: "Yearly", description: "Pro yearly",
                        displayPrice: "₹3,999.00", rawPrice: 3999, currencyCode: "INR",
                        period: "1 year", periodUnit: "year", periodValue: 1)
        ].filter { identifiers.contains($0.id) }
    }

    func hasActiveEntitlement() async -> Bool { entitled }

    func purchase(productId: String) async throws -> PurchaseResult {
        try? await Task.sleep(nanoseconds: 400_000_000)   // simulate StoreKit latency
        entitled = true
        return .purchased
    }

    func restore() async throws -> Bool { entitled }
}

// MARK: - App

@main
struct FastAppDemoApp: App {
    init() {
        FastApp.configure(FastAppOptions(
            productIdentifiers: ["pro.monthly", "pro.yearly"],
            userAttributes: ["firstName": "Rahil"],
            entitlementProvider: MockEntitlementProvider(),
            analytics: [FastAppAnalytics(transport: ConsoleEventTransport())],   // events print to console
            onEvent: { print("‣ event:", $0.name, $0.properties) }
        ))
    }
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var status = "Not subscribed"
    @State private var replayOn = false
    @State private var frames = 0
    private let diskSink = DiskFrameSink()   // writes JPEGs to Library/Caches/FastAppSessionReplay

    var body: some View {
        VStack(spacing: 24) {
            Text("FastApp Demo").font(.largeTitle.bold())
            Text(status).foregroundStyle(.secondary)

            Button {
                FastApp.screen("Home")
                FastApp.paywall.register(placement: "home_cta") {
                    status = "✅ Pro unlocked — feature ran"
                }
            } label: {
                Text("Show Paywall").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)

            Button {
                FastApp.track("demo_button_tapped", properties: ["where": "home"])
            } label: {
                Text("Fire an event").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).controlSize(.large)

            Toggle("Session replay", isOn: $replayOn)
                .onChange(of: replayOn) { on in
                    if on {
                        FastApp.startSessionReplay(
                            sink: CallbackFrameSink { [diskSink] frame in
                                diskSink.record(frame)          // persist JPEG to Caches
                                frames += 1
                                status = "📸 \(frames) frame(s) → Caches/FastAppSessionReplay"
                            },
                            options: .init(interval: 0.5)
                        )
                    } else {
                        FastApp.stopSessionReplay()
                    }
                }
        }
        .padding(32)
    }
}
