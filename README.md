# FastApp (working name)

> The product engine for apps — paywalls, subscriptions, and product analytics in one SDK.
> **`FastApp` is a placeholder module name** while branding is decided; renaming is a one-line find/replace.

iOS-first, Swift Package, iOS 15+. Paywalls render as HTML in a WKWebView, templated with **Liquid**
(vendored LiquidJS, offline). Purchases are native. Subscriptions and analytics plug in via adapters.

## Modules

| Product | Depends on | Role |
|---|---|---|
| **`FastApp`** | *(nothing — StoreKit 2 only)* | Core: paywall gating, WebView + Liquid, StoreKit purchases, **first-party analytics + screen capture** |
| **`FastAppRevenueCat`** | RevenueCat 5 | Optional `EntitlementProvider` backed by RevenueCat (receipts, renewals, refunds) |

The core has **zero third-party dependencies**. Analytics and session replay are **our own** — no PostHog,
no external SDK. RevenueCat is the only optional adapter, and it's opt-in.

## Quick start

```swift
import FastApp

// Minimal — StoreKit 2 entitlements, no analytics
FastApp.configure(productIdentifiers: ["com.app.pro.monthly", "com.app.pro.yearly"])

FastApp.paywall.register(placement: "onboarding_complete") {
    unlockPro()   // runs if entitled, or right after purchase/restore
}
```

### Remote paywalls (no app release to change them)

Point the SDK at your [fastapp-server](../fastapp-server) and give it the project's API key. At launch it
fetches `{baseURL}/config`, caches it, and pre-warms the paywall HTML — then `register(placement:)`
shows whichever paywall you mapped to that placement in the panel.

```swift
FastApp.configure(FastAppOptions(
    apiKey: "rev_…",                                  // project API key (Projects page)
    baseURL: URL(string: "https://fastapp.yourapp.com")!,
    productIdentifiers: ["com.app.pro.monthly", "com.app.pro.yearly"]
))

// Server decides which paywall this shows. Change it in the panel, no release.
FastApp.paywall.register(placement: "onboarding") { unlockPro() }
```

**Resolution order** for a placement:
1. an explicit local mapping in `FastAppOptions.paywalls`
2. the **remote config** (paywall assigned to that placement in the panel)
3. `FastAppOptions.defaultPaywallURL`
4. the SDK's bundled sample paywall

The last good config is persisted to Caches, so a cold launch with no network still resolves
placements; paywall HTML is pre-fetched into `URLCache` so the WebView opens instantly and works
offline after first load.

### With first-party analytics + screen capture

```swift
import FastApp

// Our own event pipeline → your backend (or ConsoleEventTransport in dev)
let analytics = FastAppAnalytics(transport: HTTPEventTransport(
    endpoint: URL(string: "https://ingest.yourapp.com/e")!,
    headers: ["Authorization": "Bearer …"]
))

FastApp.configure(FastAppOptions(
    productIdentifiers: ["com.app.pro.monthly", "com.app.pro.yearly"],
    userAttributes: ["firstName": "Rahil"],
    analytics: [analytics]                 // RevenueCat is optional; omitted here → StoreKit 2
))

// Events + screen views
FastApp.track("workout_completed", properties: ["count": 3])
FastApp.screen("Home")

// Deterministic, sticky A/B (no server round-trip)
let variant = FastApp.paywall.variant(for: "onboarding_complete")   // "variant_0" (control) / "variant_1" …

// First-party session replay — periodic masked screenshots to a FrameSink
FastApp.startSessionReplay()                    // defaults to on-disk DiskFrameSink
FastApp.mask(cardNumberField)                   // secure fields masked automatically; add your own

FastApp.paywall.register(placement: "onboarding_complete") { unlockPro() }
```

### Optionally route entitlements through RevenueCat

```swift
import FastAppRevenueCat
import RevenueCat

Purchases.configure(withAPIKey: "appl_…")
FastApp.configure(FastAppOptions(
    productIdentifiers: ["com.app.pro.monthly", "com.app.pro.yearly"],
    entitlementProvider: RevenueCatEntitlementProvider(entitlementID: "pro"),  // <- opt-in
    analytics: [analytics]
))
```

## Architecture

```
FastApp.paywall.register("placement")
  └─ EntitlementProvider.hasActiveEntitlement()   ── StoreKit 2 | RevenueCat
       ├─ true  → run feature closure
       └─ false → PaywallViewController (WKWebView)
                    ├─ loads paywall.html + vendored liquid.browser.min.js
                    ├─ JS bridge: ready / purchase / restore / dismiss / track
                    ├─ injects Liquid context: user / products (localized) / device
                    └─ purchase → success → dismiss → run feature closure
  every event → AnalyticsDispatcher → [AnalyticsProvider…] + onEvent   ── PostHog
```

Swappable by protocol:
- `EntitlementProvider` — `StoreKitEntitlementProvider` (default) or `RevenueCatEntitlementProvider`.
- `AnalyticsProvider` — any number; `PostHogAnalyticsProvider` provided.

## Files

| File | Role |
|---|---|
| `FastApp.swift` | Public facade: `configure`, `paywall`, `subscriptions`, `track`, `screen`, session replay |
| `FastAppOptions.swift` | Configuration incl. placement→paywall map |
| `Providers.swift` | `EntitlementProvider`, `AnalyticsProvider`, `ProductInfo` |
| `StoreKitEntitlementProvider.swift` | Default StoreKit 2 backend |
| `AnalyticsDispatcher.swift` | Fans events to providers + `onEvent` |
| `Analytics/FastAppAnalytics.swift` | First-party event analytics + deterministic A/B |
| `Analytics/EventPipeline.swift`, `EventTransport.swift` | Batching + pluggable delivery (HTTP/console) |
| `ScreenCapture/SessionRecorder.swift` | First-party session replay (masked screenshots) |
| `ScreenCapture/FrameSink.swift` | Frame delivery (disk/callback) |
| `Modules.swift` | `PaywallModule`, `SubscriptionsModule` |
| `PaywallViewController.swift` | WKWebView presenter + JS bridge |
| `Resources/paywall.html`, `liquid.browser.min.js` | Sample paywall + vendored Liquid |
| `Sources/FastAppRevenueCat/…` | Optional RevenueCat adapter |

## AI-generated paywalls

The paywall is HTML against a fixed contract (JS bridge + injected Liquid variables), so new designs
are generated by prompting an AI — see [`../FastApp-Brief.md`](../FastApp-Brief.md) and the paywall contract.
Preview any design with no app: open `Sources/FastApp/Resources/paywall.html` in a browser (renders with mock data).

## Status

- ✅ Core SDK (paywall gating, WebView + Liquid, StoreKit 2)
- ✅ First-party analytics — event pipeline, screen views, deterministic A/B (no third party)
- ✅ First-party screen capture — session replay with privacy masking (no third party)
- ✅ RevenueCat adapter — optional, builds against RevenueCat 5.80
- ✅ Builds for iOS Simulator; 11/11 unit tests pass
- ⏭️ Next: ship an ingest backend for events/frames; remote config; AI paywall studio; dashboard
