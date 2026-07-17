import UIKit
import WebKit

/// Presents a paywall HTML page in a WKWebView and bridges it to the entitlement provider.
///
/// JS → native (`window.webkit.messageHandlers.paywall.postMessage`):
///   {action:"ready"} · {action:"purchase",productId} · {action:"restore"}
///   {action:"dismiss"} · {action:"track",event,properties}
/// Native → JS: `window.__paywall.receive({type,payload})`.
@MainActor
final class PaywallViewController: UIViewController {
    private let placement: String
    private let paywallURL: URL?
    private let userAttributes: [String: Any]
    private let productIdentifiers: [String]
    private let entitlements: EntitlementProvider
    private let analytics: AnalyticsDispatcher
    private let onOutcome: (PaywallOutcome) -> Void

    private var webView: WKWebView!
    private let handlerName = "paywall"
    private var didFinish = false

    init(
        placement: String,
        paywallURL: URL?,
        userAttributes: [String: Any],
        productIdentifiers: [String],
        entitlements: EntitlementProvider,
        analytics: AnalyticsDispatcher,
        onOutcome: @escaping (PaywallOutcome) -> Void
    ) {
        self.placement = placement
        self.paywallURL = paywallURL
        self.userAttributes = userAttributes
        self.productIdentifiers = productIdentifiers
        self.entitlements = entitlements
        self.analytics = analytics
        self.onOutcome = onOutcome
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        isModalInPresentation = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let controller = WKUserContentController()
        controller.add(WeakScriptMessageHandler(delegate: self), name: handlerName)

        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.allowsInlineMediaPlayback = true

        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        view.addSubview(webView)

        loadPaywall()
    }

    // MARK: - Loading

    private func loadPaywall() {
        if let url = paywallURL {
            if url.isFileURL {
                webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            } else {
                // TODO(remote config phase): disk-cache remote paywalls for instant/offline display.
                webView.load(URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad))
            }
        } else if let bundled = Bundle.module.url(forResource: "paywall", withExtension: "html") {
            webView.loadFileURL(bundled, allowingReadAccessTo: bundled.deletingLastPathComponent())
        } else {
            assertionFailure("No paywall URL and bundled sample missing.")
            finish(with: .dismissed)
        }
    }

    // MARK: - Native → JS

    private func send(type: String, payload: [String: Any]) {
        guard
            let data = try? JSONSerialization.data(withJSONObject: ["type": type, "payload": payload]),
            let json = String(data: data, encoding: .utf8)
        else { return }
        webView.evaluateJavaScript("window.__paywall && window.__paywall.receive(\(json));", completionHandler: nil)
    }

    private func sendContext() async {
        var productsPayload: [String: Any] = [:]
        var all: [[String: Any]] = []
        if let products = try? await entitlements.products(for: productIdentifiers) {
            let slots = ["primary", "secondary", "tertiary"]
            for (i, product) in products.enumerated() {
                let ctx = product.liquidContext
                all.append(ctx)
                if i < slots.count { productsPayload[slots[i]] = ctx }
            }
        }
        productsPayload["all"] = all

        let locale = Locale.current
        let country: String, language: String
        if #available(iOS 16.0, *) {
            country = locale.region?.identifier ?? ""
            language = locale.language.languageCode?.identifier ?? ""
        } else {
            country = locale.regionCode ?? ""
            language = locale.languageCode ?? ""
        }

        send(type: "context", payload: [
            "placement": placement,
            "user": userAttributes,
            "products": productsPayload,
            "device": [
                "locale": locale.identifier,
                "country": country,
                "languageCode": language,
                "systemVersion": UIDevice.current.systemVersion,
                "model": UIDevice.current.model,
                "appVersion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
            ]
        ])
    }

    // MARK: - Actions

    private func handlePurchase(productId: String) {
        analytics.emit(.purchaseStarted(productId: productId))
        send(type: "purchasing", payload: ["productId": productId])
        Task {
            do {
                switch try await entitlements.purchase(productId: productId) {
                case .purchased:
                    analytics.emit(.purchased(productId: productId))
                    send(type: "purchaseResult", payload: ["success": true, "productId": productId])
                    finish(with: .purchased(productId: productId))
                case .cancelled:
                    analytics.emit(.purchaseCancelled(productId: productId))
                    send(type: "purchaseResult", payload: ["success": false, "cancelled": true, "productId": productId])
                case .pending:
                    send(type: "purchaseResult", payload: ["success": false, "pending": true, "productId": productId])
                }
            } catch {
                analytics.emit(.purchaseFailed(productId: productId, error: error))
                send(type: "purchaseResult", payload: ["success": false, "productId": productId, "error": error.localizedDescription])
            }
        }
    }

    private func handleRestore() {
        Task {
            do {
                let ok = try await entitlements.restore()
                send(type: "restoreResult", payload: ["success": ok])
                if ok {
                    analytics.emit(.restored)
                    finish(with: .restored)
                }
            } catch {
                analytics.emit(.restoreFailed(error))
                send(type: "restoreResult", payload: ["success": false, "error": error.localizedDescription])
            }
        }
    }

    private func finish(with outcome: PaywallOutcome) {
        guard !didFinish else { return }
        didFinish = true
        if case .dismissed = outcome {
            analytics.emit(.dismissed(placement: placement))
        }
        dismiss(animated: true) { [onOutcome] in onOutcome(outcome) }
    }
}

// MARK: - WKScriptMessageHandler

extension PaywallViewController: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard
            message.name == handlerName,
            let body = message.body as? [String: Any],
            let action = body["action"] as? String
        else { return }

        switch action {
        case "ready":
            Task { await sendContext() }
        case "purchase":
            if let id = body["productId"] as? String { handlePurchase(productId: id) }
        case "restore":
            handleRestore()
        case "dismiss":
            finish(with: .dismissed)
        case "track":
            analytics.track(
                body["event"] as? String ?? "paywall_custom_event",
                properties: body["properties"] as? [String: Any] ?? [:]
            )
        default:
            break
        }
    }
}

/// Breaks the WKUserContentController → handler retain cycle.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var delegate: WKScriptMessageHandler?
    init(delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        delegate?.userContentController(c, didReceive: m)
    }
}
