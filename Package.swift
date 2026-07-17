// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FastApp",
    platforms: [
        .iOS(.v15)
    ],
    products: [
        // Core: paywalls + StoreKit 2 + first-party analytics + screen capture. No third-party deps.
        .library(name: "FastApp", targets: ["FastApp"]),
        // Optional adapter — pull in only if you choose RevenueCat for entitlements.
        .library(name: "FastAppRevenueCat", targets: ["FastAppRevenueCat"])
    ],
    dependencies: [
        .package(url: "https://github.com/RevenueCat/purchases-ios.git", from: "5.0.0")
    ],
    targets: [
        .target(
            name: "FastApp",
            resources: [.process("Resources")]
        ),
        .target(
            name: "FastAppRevenueCat",
            dependencies: [
                "FastApp",
                .product(name: "RevenueCat", package: "purchases-ios")
            ]
        ),
        .testTarget(
            name: "FastAppTests",
            dependencies: ["FastApp"]
        )
    ]
)
