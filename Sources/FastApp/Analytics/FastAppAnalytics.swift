import Foundation

/// First-party, event-based analytics — our own, no third party.
///
/// - Captures `track` events and `screen` views into a batched pipeline.
/// - Delivers batches via a pluggable `EventTransport` (your backend, or console in dev).
/// - Provides deterministic, sticky A/B assignment locally (no server round-trip).
///
/// ```swift
/// let analytics = FastAppAnalytics(transport: HTTPEventTransport(
///     endpoint: URL(string: "https://ingest.yourapp.com/e")!
/// ))
/// FastApp.configure(FastAppOptions(productIdentifiers: […], analytics: [analytics]))
/// ```
public final class FastAppAnalytics: AnalyticsProvider, @unchecked Sendable {
    private let pipeline: EventPipeline
    private let sessionID: String
    private let anonymousID: String
    /// Number of buckets an experiment splits users into (default 2 → A/B).
    private let experimentBuckets: Int

    public init(
        transport: EventTransport,
        batchSize: Int = 20,
        experimentBuckets: Int = 2
    ) {
        self.pipeline = EventPipeline(transport: transport, batchSize: batchSize)
        self.sessionID = UUID().uuidString
        self.anonymousID = FastAppAnalytics.persistentAnonymousID()
        self.experimentBuckets = max(2, experimentBuckets)
    }

    // MARK: AnalyticsProvider

    public func track(_ event: String, properties: [String: Any]) {
        let e = FastAppEvent(
            name: event,
            properties: properties,
            timestamp: Date(),
            sessionID: sessionID,
            anonymousID: anonymousID
        )
        Task { await pipeline.enqueue(e) }
    }

    public func screen(_ name: String, properties: [String: Any]) {
        var props = properties
        props["screen_name"] = name
        track("$screen", properties: props)
    }

    /// Deterministic, sticky variant for an experiment key. Same anonymous user +
    /// key always maps to the same bucket — no network, no flag service.
    /// Returns "variant_0", "variant_1", … (bucket 0 is the control).
    public func experimentVariant(_ key: String) -> String? {
        let bucket = Self.stableBucket(anonymousID + ":" + key, buckets: experimentBuckets)
        return "variant_\(bucket)"
    }

    /// Deliver anything buffered right now.
    public func flush() async {
        await pipeline.flush()
    }

    // MARK: - Helpers

    private static let anonKey = "com.fastapp.analytics.anonymousID"

    private static func persistentAnonymousID() -> String {
        if let existing = UserDefaults.standard.string(forKey: anonKey) {
            return existing
        }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: anonKey)
        return new
    }

    /// FNV-1a hash → stable bucket in [0, buckets).
    static func stableBucket(_ input: String, buckets: Int) -> Int {
        var hash: UInt64 = 1469598103934665603
        for byte in input.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return Int(hash % UInt64(buckets))
    }
}
