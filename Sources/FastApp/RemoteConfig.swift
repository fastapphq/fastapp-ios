import Foundation

/// What the server says about one placement.
public struct PlacementConfig: Codable, Sendable {
    public let paywallURL: URL?
    public let paywallID: String?
    public let paywallName: String?
    public let version: Int?

    enum CodingKeys: String, CodingKey {
        case paywallURL = "paywall_url"
        case paywallID = "paywall_id"
        case paywallName = "paywall_name"
        case version
    }
}

/// The config document served at `{baseURL}/config`.
public struct RemoteConfig: Codable, Sendable {
    public let project: String?
    public let productIdentifiers: [String]?
    public let placements: [String: PlacementConfig]

    enum CodingKeys: String, CodingKey {
        case project
        case productIdentifiers = "product_identifiers"
        case placements
    }
}

/// Fetches and caches the remote config so placements resolve to hosted paywalls.
///
/// Behaviour that matters on device:
/// - The last good config is persisted to Caches, so a cold launch with no network
///   still resolves placements (rather than falling back to the bundled paywall).
/// - Paywall HTML is pre-fetched into `URLCache` at configure time, so the WebView
///   opens instantly and works offline after first load.
actor RemoteConfigService {
    private let baseURL: URL
    private let apiKey: String?
    private let session: URLSession
    private var config: RemoteConfig?

    init(baseURL: URL, apiKey: String?, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.session = session
        self.config = Self.loadCached()
    }

    /// Current config — the freshest fetch, else the last cached one.
    var current: RemoteConfig? { config }

    func placement(_ name: String) -> PlacementConfig? {
        config?.placements[name]
    }

    /// Fetch from the server; on failure keep whatever was cached.
    @discardableResult
    func refresh() async -> RemoteConfig? {
        var request = URLRequest(url: baseURL.appendingPathComponent("config"))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 10
        if let apiKey { request.setValue(apiKey, forHTTPHeaderField: "x-api-key") }

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return config // keep cached config on 401/500/etc.
            }
            let fetched = try JSONDecoder().decode(RemoteConfig.self, from: data)
            config = fetched
            Self.persist(data)
            await prefetchPaywalls(fetched)
            return fetched
        } catch {
            return config // offline — cached config still resolves placements
        }
    }

    /// Warm `URLCache` so the paywall WebView opens instantly and works offline.
    private func prefetchPaywalls(_ config: RemoteConfig) async {
        await withTaskGroup(of: Void.self) { group in
            for (_, placement) in config.placements {
                guard let url = placement.paywallURL else { continue }
                group.addTask { [session] in
                    var request = URLRequest(url: url)
                    request.timeoutInterval = 10
                    _ = try? await session.data(for: request)
                }
            }
        }
    }

    // MARK: - Disk cache

    private static var cacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("fastapp-config.json")
    }

    private static func persist(_ data: Data) {
        guard let url = cacheURL else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func loadCached() -> RemoteConfig? {
        guard let url = cacheURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(RemoteConfig.self, from: data)
    }
}
