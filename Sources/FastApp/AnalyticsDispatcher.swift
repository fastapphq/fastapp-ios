import Foundation

/// Fans a single event out to every configured AnalyticsProvider and the onEvent closure.
struct AnalyticsDispatcher {
    let providers: [AnalyticsProvider]
    let onEvent: ((PaywallEvent) -> Void)?

    func emit(_ event: PaywallEvent) {
        onEvent?(event)
        let name = event.name
        let props = event.properties
        for provider in providers {
            provider.track(name, properties: props)
        }
    }

    func track(_ name: String, properties: [String: Any]) {
        emit(.custom(name: name, properties: properties))
    }

    func screen(_ name: String, properties: [String: Any]) {
        onEvent?(.custom(name: "$screen", properties: properties.merging(["screen_name": name]) { _, new in new }))
        for provider in providers {
            provider.screen(name, properties: properties)
        }
    }

    /// First non-nil variant across providers for an experiment key.
    func experimentVariant(_ key: String) -> String? {
        for provider in providers {
            if let v = provider.experimentVariant(key) { return v }
        }
        return nil
    }
}
