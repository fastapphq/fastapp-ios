import XCTest
@testable import FastApp

final class FastAppTests: XCTestCase {
    func testBundledResourcesExist() {
        XCTAssertNotNil(Bundle.module.url(forResource: "paywall", withExtension: "html"))
        XCTAssertNotNil(Bundle.module.url(forResource: "liquid.browser.min", withExtension: "js"))
    }

    func testEventNamesAndProperties() {
        XCTAssertEqual(PaywallEvent.impression(placement: "onboarding").name, "paywall_impression")
        XCTAssertEqual(PaywallEvent.purchased(productId: "p1").name, "purchase_completed")
        XCTAssertEqual(PaywallEvent.impression(placement: "x").properties["placement"] as? String, "x")
        XCTAssertEqual(PaywallEvent.purchased(productId: "p1").properties["product_id"] as? String, "p1")
    }

    func testProductInfoLiquidContext() {
        let p = ProductInfo(
            id: "pro.monthly", name: "Monthly", description: "desc",
            displayPrice: "₹499.00", rawPrice: 499, currencyCode: "INR",
            period: "1 month", periodUnit: "month", periodValue: 1,
            hasTrial: true, trialPeriod: "7 days", trialDays: 7
        )
        let ctx = p.liquidContext
        XCTAssertEqual(ctx["price"] as? String, "₹499.00")
        XCTAssertEqual(ctx["hasTrial"] as? Bool, true)
        XCTAssertEqual(ctx["trialDays"] as? Int, 7)
    }

    func testAnalyticsDispatcherFansOut() {
        final class Spy: AnalyticsProvider, @unchecked Sendable {
            var events: [String] = []
            func track(_ event: String, properties: [String: Any]) { events.append(event) }
        }
        let spy = Spy()
        var closureEvents: [String] = []
        let dispatcher = AnalyticsDispatcher(providers: [spy], onEvent: { closureEvents.append($0.name) })

        dispatcher.emit(.purchased(productId: "p1"))
        dispatcher.track("custom_event", properties: [:])

        XCTAssertEqual(spy.events, ["purchase_completed", "custom_event"])
        XCTAssertEqual(closureEvents, ["purchase_completed", "custom_event"])
    }

    func testExperimentVariantFirstNonNil() {
        final class Fixed: AnalyticsProvider, @unchecked Sendable {
            let variant: String?
            init(_ v: String?) { variant = v }
            func track(_ event: String, properties: [String: Any]) {}
            func experimentVariant(_ key: String) -> String? { variant }
        }
        let dispatcher = AnalyticsDispatcher(providers: [Fixed(nil), Fixed("B")], onEvent: nil)
        XCTAssertEqual(dispatcher.experimentVariant("paywall_onboarding"), "B")
    }

    // MARK: - First-party analytics

    func testStableBucketIsDeterministicAndInRange() {
        let a = FastAppAnalytics.stableBucket("anon-123:paywall_onboarding", buckets: 2)
        let b = FastAppAnalytics.stableBucket("anon-123:paywall_onboarding", buckets: 2)
        XCTAssertEqual(a, b, "Same input must always map to the same bucket (sticky).")
        XCTAssertTrue((0..<2).contains(a))
        XCTAssertTrue((0..<4).contains(FastAppAnalytics.stableBucket("x:y", buckets: 4)))
    }

    func testStableBucketDistributesAcrossKeys() {
        // Different keys should not all collapse to one bucket.
        let buckets = Set((0..<50).map { FastAppAnalytics.stableBucket("anon:\($0)", buckets: 2) })
        XCTAssertEqual(buckets, [0, 1], "Both A and B buckets should be reachable.")
    }

    func testRevEventJSONIsSerializable() throws {
        let event = FastAppEvent(
            name: "workout_completed",
            properties: ["count": 3, "premium": true, "tag": "abs"],
            timestamp: Date(timeIntervalSince1970: 0),
            sessionID: "s1",
            anonymousID: "a1"
        )
        let data = try JSONSerialization.data(withJSONObject: event.jsonObject)
        XCTAssertFalse(data.isEmpty)
        let round = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(round?["event"] as? String, "workout_completed")
        XCTAssertEqual((round?["properties"] as? [String: Any])?["count"] as? Int, 3)
    }

    func testEventPipelineFlushesBatch() async throws {
        final class Capturing: EventTransport, @unchecked Sendable {
            var sent: [FastAppEvent] = []
            func send(_ batch: [FastAppEvent]) async throws { sent.append(contentsOf: batch) }
        }
        let transport = Capturing()
        let pipeline = EventPipeline(transport: transport, batchSize: 100)
        await pipeline.enqueue(FastAppEvent(name: "e1", properties: [:], timestamp: Date(), sessionID: "s", anonymousID: "a"))
        let pending = await pipeline.pendingCount
        XCTAssertEqual(pending, 1, "Below batchSize, event stays buffered.")
        await pipeline.flush()
        let afterFlush = await pipeline.pendingCount
        XCTAssertEqual(afterFlush, 0)
        XCTAssertEqual(transport.sent.map(\.name), ["e1"])
    }

    func testConsoleTransportDoesNotThrow() async throws {
        try await ConsoleEventTransport().send([
            FastAppEvent(name: "e", properties: ["k": "v"], timestamp: Date(), sessionID: "s", anonymousID: "a")
        ])
    }

    // MARK: - Remote config

    func testRemoteConfigDecodesServerPayload() throws {
        // Exactly the shape fastapp-server's GET /config returns.
        let json = """
        {
          "project": "Verselix App",
          "product_identifiers": ["pro.monthly", "pro.yearly"],
          "placements": {
            "onboarding": {
              "paywall_url": "https://fastapp.example.com/paywall/pw_abc",
              "paywall_id": "pw_abc",
              "paywall_name": "Onboarding paywall",
              "version": 2
            }
          }
        }
        """.data(using: .utf8)!

        let config = try JSONDecoder().decode(RemoteConfig.self, from: json)
        XCTAssertEqual(config.project, "Verselix App")
        XCTAssertEqual(config.productIdentifiers, ["pro.monthly", "pro.yearly"])
        let onboarding = try XCTUnwrap(config.placements["onboarding"])
        XCTAssertEqual(onboarding.paywallURL?.absoluteString, "https://fastapp.example.com/paywall/pw_abc")
        XCTAssertEqual(onboarding.version, 2)
        XCTAssertNil(config.placements["not_configured"])
    }

    func testRemoteConfigToleratesMissingOptionalFields() throws {
        let json = #"{"placements":{"home":{"paywall_url":null}}}"#.data(using: .utf8)!
        let config = try JSONDecoder().decode(RemoteConfig.self, from: json)
        XCTAssertNil(config.placements["home"]?.paywallURL)
        XCTAssertNil(config.project)
    }

    func testPaywallURLResolution() {
        let specific = URL(string: "file:///specific.html")!
        let fallback = URL(string: "file:///default.html")!
        let options = FastAppOptions(
            productIdentifiers: ["p1"],
            paywalls: ["onboarding": specific],
            defaultPaywallURL: fallback
        )
        XCTAssertEqual(options.paywallURL(for: "onboarding"), specific)
        XCTAssertEqual(options.paywallURL(for: "unknown"), fallback)
    }
}
