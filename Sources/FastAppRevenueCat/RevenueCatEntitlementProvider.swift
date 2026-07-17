import Foundation
import FastApp
import RevenueCat

/// Routes entitlements and purchases through RevenueCat instead of raw StoreKit.
///
/// ```swift
/// Purchases.configure(withAPIKey: "appl_…")
/// FastApp.configure(FastAppOptions(
///     productIdentifiers: ["com.app.pro.monthly", "com.app.pro.yearly"],
///     entitlementProvider: RevenueCatEntitlementProvider(entitlementID: "pro")
/// ))
/// ```
///
/// Call `Purchases.configure(withAPIKey:)` yourself before configuring FastApp.
public final class RevenueCatEntitlementProvider: EntitlementProvider {
    /// The RevenueCat entitlement identifier that grants access (e.g. "pro").
    private let entitlementID: String

    public init(entitlementID: String) {
        self.entitlementID = entitlementID
    }

    public func products(for identifiers: [String]) async throws -> [ProductInfo] {
        let storeProducts = await Purchases.shared.products(identifiers)
        // Preserve requested order.
        let byID = Dictionary(uniqueKeysWithValues: storeProducts.map { ($0.productIdentifier, $0) })
        return identifiers.compactMap { byID[$0] }.map { $0.revProductInfo }
    }

    public func hasActiveEntitlement() async -> Bool {
        do {
            let info = try await Purchases.shared.customerInfo()
            return info.entitlements[entitlementID]?.isActive == true
        } catch {
            return false
        }
    }

    public func purchase(productId: String) async throws -> PurchaseResult {
        let products = await Purchases.shared.products([productId])
        guard let product = products.first else {
            throw PaywallError.productNotFound(productId)
        }
        let result = try await Purchases.shared.purchase(product: product)
        if result.userCancelled { return .cancelled }
        return result.customerInfo.entitlements[entitlementID]?.isActive == true ? .purchased : .pending
    }

    public func restore() async throws -> Bool {
        let info = try await Purchases.shared.restorePurchases()
        return info.entitlements[entitlementID]?.isActive == true
    }
}

// MARK: - RevenueCat StoreProduct → ProductInfo

private extension StoreProduct {
    var revProductInfo: ProductInfo {
        var period: String?
        var periodUnit: String?
        var periodValue: Int?
        var hasTrial = false
        var trialPeriod: String?
        var trialDays: Int?

        if let sub = subscriptionPeriod {
            periodValue = sub.value
            periodUnit = sub.unit.revName
            period = "\(sub.value) \(sub.unit.revName)\(sub.value == 1 ? "" : "s")"
        }
        if let intro = introductoryDiscount, intro.paymentMode == .freeTrial {
            hasTrial = true
            let p = intro.subscriptionPeriod
            trialPeriod = "\(p.value) \(p.unit.revName)\(p.value == 1 ? "" : "s")"
            trialDays = p.revApproximateDays
        }

        return ProductInfo(
            id: productIdentifier,
            name: localizedTitle,
            description: localizedDescription,
            displayPrice: localizedPriceString,
            rawPrice: (price as NSDecimalNumber).doubleValue,
            currencyCode: currencyCode ?? "",
            period: period,
            periodUnit: periodUnit,
            periodValue: periodValue,
            hasTrial: hasTrial,
            trialPeriod: trialPeriod,
            trialDays: trialDays
        )
    }
}

private extension SubscriptionPeriod.Unit {
    var revName: String {
        switch self {
        case .day: return "day"
        case .week: return "week"
        case .month: return "month"
        case .year: return "year"
        @unknown default: return "period"
        }
    }
}

private extension SubscriptionPeriod {
    var revApproximateDays: Int {
        switch unit {
        case .day: return value
        case .week: return value * 7
        case .month: return value * 30
        case .year: return value * 365
        @unknown default: return value
        }
    }
}
