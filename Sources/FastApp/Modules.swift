import UIKit

/// `FastApp.paywall` — the paywall surface.
@MainActor
public final class PaywallModule {
    private let core: FastAppCore
    init(core: FastAppCore) { self.core = core }

    /// Gate a feature behind the paywall.
    ///
    /// Runs `feature` immediately if the user is entitled; otherwise presents the
    /// paywall and runs `feature` only after a purchase/restore. `onDismiss` fires
    /// if the user closes without buying.
    public func register(
        placement: String,
        on presenter: UIViewController? = nil,
        onDismiss: (() -> Void)? = nil,
        feature: @escaping @MainActor () -> Void
    ) {
        let options = core.options
        let analytics = core.analytics

        Task { @MainActor in
            if await options.entitlementProvider.hasActiveEntitlement() {
                feature()
                return
            }
            guard let host = presenter ?? FastAppCore.topViewController() else {
                assertionFailure("FastApp: no view controller available to present from.")
                return
            }

            let url = await core.paywallURL(for: placement)

            let vc = PaywallViewController(
                placement: placement,
                paywallURL: url,
                userAttributes: options.userAttributes,
                productIdentifiers: options.productIdentifiers,
                entitlements: options.entitlementProvider,
                analytics: analytics
            ) { outcome in
                switch outcome {
                case .purchased, .restored: feature()
                case .dismissed: onDismiss?()
                }
            }
            analytics.emit(.impression(placement: placement))
            host.present(vc, animated: true)
        }
    }

    /// Which paywall variant a placement should show, per the analytics experiment
    /// backend (FastAppAnalytics's deterministic bucketing). nil if none is configured.
    public func variant(for placement: String) -> String? {
        core.analytics.experimentVariant("paywall_\(placement)")
    }
}

/// `FastApp.subscriptions` — subscription status.
public final class SubscriptionsModule {
    private let provider: EntitlementProvider
    init(provider: EntitlementProvider) { self.provider = provider }

    /// True if the user currently holds an active entitlement.
    public var isSubscribed: Bool {
        get async { await provider.hasActiveEntitlement() }
    }

    /// Restore purchases; returns whether an active entitlement resulted.
    @discardableResult
    public func restore() async throws -> Bool {
        try await provider.restore()
    }
}
