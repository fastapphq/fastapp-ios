import Foundation

/// A single analytics event, serialized for delivery.
public struct FastAppEvent {
    public let name: String
    public let properties: [String: Any]
    public let timestamp: Date
    public let sessionID: String
    public let anonymousID: String

    /// JSON-safe dictionary for a batch payload.
    public var jsonObject: [String: Any] {
        [
            "event": name,
            "timestamp": ISO8601DateFormatter().string(from: timestamp),
            "session_id": sessionID,
            "anonymous_id": anonymousID,
            "properties": Self.sanitize(properties)
        ]
    }

    /// Keep only JSON-encodable values so JSONSerialization never throws.
    static func sanitize(_ dict: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (k, v) in dict {
            switch v {
            case let s as String: out[k] = s
            case let n as NSNumber: out[k] = n
            case let b as Bool: out[k] = b
            case let nested as [String: Any]: out[k] = sanitize(nested)
            case let arr as [Any]: out[k] = arr.compactMap { $0 as? String ?? ($0 as? NSNumber).map { "\($0)" } }
            default: out[k] = String(describing: v)
            }
        }
        return out
    }
}

/// Where batched events are delivered. Swap this to point at your own backend.
public protocol EventTransport: Sendable {
    func send(_ batch: [FastAppEvent]) async throws
}

/// Default transport: POSTs a JSON batch to your ingest endpoint.
///
/// Payload: `{ "batch": [ { event, timestamp, session_id, anonymous_id, properties } ] }`
public struct HTTPEventTransport: EventTransport {
    public let endpoint: URL
    public let headers: [String: String]

    public init(endpoint: URL, headers: [String: String] = [:]) {
        self.endpoint = endpoint
        self.headers = headers
    }

    /// Convenience: posts to `{baseURL}/events`.
    public init(baseURL: URL, headers: [String: String] = [:]) {
        self.init(endpoint: baseURL.appendingPathComponent("events"), headers: headers)
    }

    public func send(_ batch: [FastAppEvent]) async throws {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let payload: [String: Any] = ["batch": batch.map { $0.jsonObject }]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        _ = try await URLSession.shared.data(for: request)
    }
}

/// Dev transport: prints events instead of sending them. Handy before a backend exists.
public struct ConsoleEventTransport: EventTransport {
    public init() {}
    public func send(_ batch: [FastAppEvent]) async throws {
        for e in batch {
            print("[FastApp.analytics] \(e.name) \(FastAppEvent.sanitize(e.properties))")
        }
    }
}
