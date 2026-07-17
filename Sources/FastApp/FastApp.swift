import UIKit

/// **FastApp** — the product engine for apps. (Working name; the brand is not yet final —
/// renaming the module is a one-line find/replace.)
///
/// ```swift
/// // At launch
/// FastApp.configure(FastAppOptions(
///     productIdentifiers: ["com.app.pro.monthly", "com.app.pro.yearly"],
///     userAttributes: ["firstName": "Rahil"]
/// ))
///
/// // Gate a feature
/// FastApp.paywall.register(placement: "onboarding_complete") { unlockPro() }
///
/// // Analytics + subscription status
/// FastApp.track("workout_completed")
/// let active = await FastApp.subscriptions.isSubscribed
/// ```
@MainActor
public enum FastApp {
    private static var core: FastAppCore?

    /// Configure once, early in app launch.
    public static func configure(_ options: FastAppOptions) {
        let core = FastAppCore(options: options)
        self.core = core
        // Warm the product cache so the first paywall opens with prices ready.
        Task { _ = try? await options.entitlementProvider.products(for: options.productIdentifiers) }
        // Pull remote config (placement → hosted paywall) and pre-cache the HTML.
        // Non-blocking: a placement fired before this lands falls back to the
        // last cached config, then to the local paywall.
        if let service = core.remoteConfig {
            Task { await service.refresh() }
        }
    }

    /// Convenience for the common case.
    public static func configure(
        apiKey: String? = nil,
        productIdentifiers: [String],
        userAttributes: [String: Any] = [:],
        analytics: [AnalyticsProvider] = [],
        onEvent: ((PaywallEvent) -> Void)? = nil
    ) {
        configure(FastAppOptions(
            apiKey: apiKey,
            productIdentifiers: productIdentifiers,
            userAttributes: userAttributes,
            analytics: analytics,
            onEvent: onEvent
        ))
    }

    /// One-call setup pointing at your FastApp server: events post to `{baseURL}/events`,
    /// and (optionally) session-replay frames upload to `{baseURL}/frames`.
    public static func configure(
        baseURL: URL,
        productIdentifiers: [String],
        userAttributes: [String: Any] = [:],
        captureScreen: Bool = false
    ) {
        configure(FastAppOptions(
            baseURL: baseURL,
            productIdentifiers: productIdentifiers,
            userAttributes: userAttributes,
            analytics: [FastAppAnalytics(transport: HTTPEventTransport(baseURL: baseURL))]
        ))
        if captureScreen {
            startSessionReplay(sink: NetworkFrameSink(baseURL: baseURL))
        }
    }

    /// Paywall surface — `FastApp.paywall.register(...)`.
    public static var paywall: PaywallModule {
        PaywallModule(core: requireCore())
    }

    /// Subscription status — `FastApp.subscriptions.isSubscribed`.
    public static var subscriptions: SubscriptionsModule {
        SubscriptionsModule(provider: requireCore().options.entitlementProvider)
    }

    /// Track a product event; fans out to all analytics providers.
    public static func track(_ event: String, properties: [String: Any] = [:]) {
        requireCore().analytics.track(event, properties: properties)
    }

    /// Record a screen view; fans out to all analytics providers.
    public static func screen(_ name: String, properties: [String: Any] = [:]) {
        requireCore().analytics.screen(name, properties: properties)
    }

    // MARK: - Session replay (first-party screen capture)

    /// Start first-party session replay. Periodically snapshots the key window and
    /// sends privacy-masked JPEG frames to `sink` (defaults to on-disk in Caches).
    /// Secure text fields are masked automatically; register more with `FastApp.mask(_:)`.
    @discardableResult
    public static func startSessionReplay(
        sink: FrameSink? = nil,
        options: SessionRecorder.Options = .init()
    ) -> SessionRecorder {
        let recorder = SessionRecorder(sink: sink ?? DiskFrameSink(), options: options)
        requireCore().recorder = recorder
        recorder.start()
        return recorder
    }

    /// Stop session replay.
    public static func stopSessionReplay() {
        core?.recorder?.stop()
        core?.recorder = nil
    }

    /// Mask a sensitive view so it is painted over in every replay frame.
    public static func mask(_ view: UIView) {
        core?.recorder?.mask(view)
    }

    /// Subscription status without presenting anything.
    public static func isSubscribed() async -> Bool {
        await requireCore().options.entitlementProvider.hasActiveEntitlement()
    }

    private static func requireCore() -> FastAppCore {
        guard let core else {
            fatalError(PaywallError.notConfigured.localizedDescription)
        }
        return core
    }
}

/// Internal shared state.
@MainActor
final class FastAppCore {
    let options: FastAppOptions
    let analytics: AnalyticsDispatcher
    let remoteConfig: RemoteConfigService?
    var recorder: SessionRecorder?

    init(options: FastAppOptions) {
        self.options = options
        self.analytics = AnalyticsDispatcher(providers: options.analytics, onEvent: options.onEvent)
        self.remoteConfig = options.baseURL.map {
            RemoteConfigService(baseURL: $0, apiKey: options.apiKey)
        }
    }

    /// Which paywall a placement should show, in priority order:
    /// 1. an explicit local mapping in `FastAppOptions.paywalls`
    /// 2. the remote config (hosted paywall assigned to this placement in the panel)
    /// 3. `FastAppOptions.defaultPaywallURL`
    /// 4. nil → the SDK's bundled sample paywall
    func paywallURL(for placement: String) async -> URL? {
        if let local = options.paywalls[placement] { return local }
        if let remote = await remoteConfig?.placement(placement)?.paywallURL { return remote }
        return options.defaultPaywallURL
    }

    static func topViewController() -> UIViewController? {
        let keyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
