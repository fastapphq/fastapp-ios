import Foundation

/// Configuration passed to `FastApp.configure(_:)`.
public struct FastAppOptions {
    /// Optional API key for hosted config/dashboard (reserved for a later phase).
    public var apiKey: String?

    /// Base URL of your FastApp server. When set, analytics post to `{baseURL}/events`
    /// and session-replay frames upload to `{baseURL}/frames`.
    public var baseURL: URL?

    /// Product identifiers, in display order.
    /// Index 0 = `products.primary`, 1 = `products.secondary`, 2 = `products.tertiary` in Liquid.
    public var productIdentifiers: [String]

    /// Optional mapping of placement → paywall URL (https:// cached, or file://).
    /// A placement not listed here falls back to `defaultPaywallURL`, then the bundled sample.
    public var paywalls: [String: URL]

    /// Fallback paywall for placements without a specific mapping. `nil` uses the bundled sample.
    public var defaultPaywallURL: URL?

    /// Attributes exposed to Liquid as `{{ user.* }}`.
    public var userAttributes: [String: Any]

    /// Entitlement/purchase backend. Defaults to StoreKit 2; swap for RevenueCat adapter.
    public var entitlementProvider: EntitlementProvider

    /// Analytics sinks (e.g. first-party `FastAppAnalytics`). Events fan out to all of them.
    public var analytics: [AnalyticsProvider]

    /// Convenience closure receiving every lifecycle event.
    public var onEvent: ((PaywallEvent) -> Void)?

    public init(
        apiKey: String? = nil,
        baseURL: URL? = nil,
        productIdentifiers: [String],
        paywalls: [String: URL] = [:],
        defaultPaywallURL: URL? = nil,
        userAttributes: [String: Any] = [:],
        entitlementProvider: EntitlementProvider = StoreKitEntitlementProvider(),
        analytics: [AnalyticsProvider] = [],
        onEvent: ((PaywallEvent) -> Void)? = nil
    ) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.productIdentifiers = productIdentifiers
        self.paywalls = paywalls
        self.defaultPaywallURL = defaultPaywallURL
        self.userAttributes = userAttributes
        self.entitlementProvider = entitlementProvider
        self.analytics = analytics
        self.onEvent = onEvent
    }

    /// Resolve the paywall URL for a placement (specific mapping → default → bundled sample).
    func paywallURL(for placement: String) -> URL? {
        paywalls[placement] ?? defaultPaywallURL
    }
}
