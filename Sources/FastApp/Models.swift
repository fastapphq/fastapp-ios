import Foundation

/// Lifecycle events emitted by the SDK. Forwarded to every configured AnalyticsProvider
/// and to the `onEvent` closure.
public enum PaywallEvent {
    case impression(placement: String)
    case dismissed(placement: String)
    case purchaseStarted(productId: String)
    case purchased(productId: String)
    case purchaseCancelled(productId: String)
    case purchaseFailed(productId: String, error: Error?)
    case restored
    case restoreFailed(Error?)
    /// `track(...)` calls made from inside the paywall HTML.
    case custom(name: String, properties: [String: Any])

    public var name: String {
        switch self {
        case .impression: return "paywall_impression"
        case .dismissed: return "paywall_dismissed"
        case .purchaseStarted: return "purchase_started"
        case .purchased: return "purchase_completed"
        case .purchaseCancelled: return "purchase_cancelled"
        case .purchaseFailed: return "purchase_failed"
        case .restored: return "restore_completed"
        case .restoreFailed: return "restore_failed"
        case .custom(let name, _): return name
        }
    }

    /// Flat properties for analytics.
    public var properties: [String: Any] {
        switch self {
        case .impression(let placement), .dismissed(let placement):
            return ["placement": placement]
        case .purchaseStarted(let id), .purchased(let id), .purchaseCancelled(let id):
            return ["product_id": id]
        case .purchaseFailed(let id, let error):
            return ["product_id": id, "error": error?.localizedDescription ?? ""]
        case .restored:
            return [:]
        case .restoreFailed(let error):
            return ["error": error?.localizedDescription ?? ""]
        case .custom(_, let properties):
            return properties
        }
    }
}

/// How a paywall presentation ended.
public enum PaywallOutcome {
    case purchased(productId: String)
    case restored
    case dismissed
}

public enum PaywallError: LocalizedError {
    case notConfigured
    case productNotFound(String)
    case unverifiedTransaction

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "FastApp.configure(_:) must be called before register()."
        case .productNotFound(let id):
            return "Product not found: \(id)"
        case .unverifiedTransaction:
            return "Transaction failed verification."
        }
    }
}
