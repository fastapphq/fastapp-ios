import Foundation
import StoreKit

/// Default `EntitlementProvider` backed by StoreKit 2. Used unless you install
/// another provider (e.g. RevenueCat) via `FastAppOptions.entitlementProvider`.
public actor StoreKitEntitlementProvider: EntitlementProvider {
    private var cache: [String: Product] = [:]

    public init() {}

    public func products(for identifiers: [String]) async throws -> [ProductInfo] {
        let missing = identifiers.filter { cache[$0] == nil }
        if !missing.isEmpty {
            for product in try await Product.products(for: missing) {
                cache[product.id] = product
            }
        }
        return identifiers.compactMap { cache[$0] }.map { $0.productInfo }
    }

    public func hasActiveEntitlement() async -> Bool {
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.revocationDate == nil {
                return true
            }
        }
        return false
    }

    public func purchase(productId: String) async throws -> PurchaseResult {
        let product: Product
        if let cached = cache[productId] {
            product = cached
        } else if let fetched = try await Product.products(for: [productId]).first {
            cache[productId] = fetched
            product = fetched
        } else {
            throw PaywallError.productNotFound(productId)
        }

        switch try await product.purchase() {
        case .success(let verification):
            switch verification {
            case .verified(let transaction):
                await transaction.finish()
                return .purchased
            case .unverified:
                throw PaywallError.unverifiedTransaction
            }
        case .userCancelled:
            return .cancelled
        case .pending:
            return .pending
        @unknown default:
            return .cancelled
        }
    }

    public func restore() async throws -> Bool {
        try await AppStore.sync()
        return await hasActiveEntitlement()
    }
}

// MARK: - StoreKit → ProductInfo

extension Product {
    var productInfo: ProductInfo {
        var period: String?
        var periodUnit: String?
        var periodValue: Int?
        var hasTrial = false
        var trialPeriod: String?
        var trialDays: Int?

        if let subscription {
            period = subscription.subscriptionPeriod.paywallDescription
            periodUnit = subscription.subscriptionPeriod.unitName
            periodValue = subscription.subscriptionPeriod.value
            if let intro = subscription.introductoryOffer, intro.paymentMode == .freeTrial {
                hasTrial = true
                trialPeriod = intro.period.paywallDescription
                trialDays = intro.period.approximateDays
            }
        }

        return ProductInfo(
            id: id,
            name: displayName,
            description: description,
            displayPrice: displayPrice,
            rawPrice: NSDecimalNumber(decimal: price).doubleValue,
            currencyCode: priceFormatStyle.currencyCode,
            period: period,
            periodUnit: periodUnit,
            periodValue: periodValue,
            hasTrial: hasTrial,
            trialPeriod: trialPeriod,
            trialDays: trialDays
        )
    }
}

extension Product.SubscriptionPeriod {
    var unitName: String {
        switch unit {
        case .day: return "day"
        case .week: return "week"
        case .month: return "month"
        case .year: return "year"
        @unknown default: return "period"
        }
    }

    var paywallDescription: String {
        "\(value) \(unitName)\(value == 1 ? "" : "s")"
    }

    var approximateDays: Int {
        switch unit {
        case .day: return value
        case .week: return value * 7
        case .month: return value * 30
        case .year: return value * 365
        @unknown default: return value
        }
    }
}
