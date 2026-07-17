import Foundation

/// A normalized product the paywall renders, independent of StoreKit vs RevenueCat.
/// Exposed to the paywall HTML as a `products.*` Liquid variable.
public struct ProductInfo: Sendable {
    public let id: String
    public let name: String
    public let description: String
    /// Localized, currency-formatted price string — e.g. "₹499.00". Always use this for display.
    public let displayPrice: String
    /// Numeric price for math only (e.g. computing savings %).
    public let rawPrice: Double
    public let currencyCode: String
    public let period: String?
    public let periodUnit: String?
    public let periodValue: Int?
    public let hasTrial: Bool
    public let trialPeriod: String?
    public let trialDays: Int?

    public init(
        id: String,
        name: String,
        description: String,
        displayPrice: String,
        rawPrice: Double,
        currencyCode: String,
        period: String? = nil,
        periodUnit: String? = nil,
        periodValue: Int? = nil,
        hasTrial: Bool = false,
        trialPeriod: String? = nil,
        trialDays: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.displayPrice = displayPrice
        self.rawPrice = rawPrice
        self.currencyCode = currencyCode
        self.period = period
        self.periodUnit = periodUnit
        self.periodValue = periodValue
        self.hasTrial = hasTrial
        self.trialPeriod = trialPeriod
        self.trialDays = trialDays
    }

    /// Dictionary form injected into the Liquid context.
    public var liquidContext: [String: Any] {
        var dict: [String: Any] = [
            "id": id,
            "name": name,
            "description": description,
            "price": displayPrice,
            "rawPrice": rawPrice,
            "currencyCode": currencyCode,
            "hasTrial": hasTrial
        ]
        if let period { dict["period"] = period }
        if let periodUnit { dict["periodUnit"] = periodUnit }
        if let periodValue { dict["periodValue"] = periodValue }
        if let trialPeriod { dict["trialPeriod"] = trialPeriod }
        if let trialDays { dict["trialDays"] = trialDays }
        return dict
    }
}

/// Outcome of a purchase attempt.
public enum PurchaseResult: Sendable {
    case purchased
    case cancelled
    case pending
}

/// Supplies subscription state and drives purchases.
///
/// The core ships `StoreKitEntitlementProvider`. Install the RevenueCat adapter
/// (`RevenueCatEntitlementProvider`) to route entitlements/purchases through RevenueCat.
public protocol EntitlementProvider: Sendable {
    /// Fetch products by identifier, preserving order.
    func products(for identifiers: [String]) async throws -> [ProductInfo]
    /// True if the user holds an active, non-revoked entitlement.
    func hasActiveEntitlement() async -> Bool
    /// Start a purchase for the given product id.
    func purchase(productId: String) async throws -> PurchaseResult
    /// Sync with the store and re-check entitlement.
    func restore() async throws -> Bool
}

/// Receives analytics events. The first-party `FastAppAnalytics` implements this
/// (event pipeline + screen views + deterministic A/B). Bring your own to fan
/// events to another sink.
public protocol AnalyticsProvider: Sendable {
    func track(_ event: String, properties: [String: Any])
    /// Record a screen view.
    func screen(_ name: String, properties: [String: Any])
    /// Return the assigned variant for an experiment key, or nil if unknown.
    /// Used to pick which paywall a placement shows.
    func experimentVariant(_ key: String) -> String?
}

public extension AnalyticsProvider {
    func screen(_ name: String, properties: [String: Any]) {
        track("$screen", properties: properties.merging(["screen_name": name]) { _, new in new })
    }
    func experimentVariant(_ key: String) -> String? { nil }
}
