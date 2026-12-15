// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "InstantTranslator",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "ControlVCore", targets: ["ControlVCore"]),
        .library(name: "KeyboardEngine", targets: ["KeyboardEngine"]),
    ],
    dependencies: [
        .package(url: "https://github.com/soffes/HotKey", from: "0.2.1"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.7.0"),
        .package(url: "https://github.com/TelemetryDeck/SwiftSDK", from: "2.11.0"),
    ],
    targets: [
        .target(
            name: "ControlVCore",
            dependencies: [],
            path: "Sources/ControlVCore"
        ),
        // The iOS keyboard's typing brain (word lists, suggestions, swipe
        // typing), kept free of UIKit so `swift test` exercises it on the Mac.
        .target(
            name: "KeyboardEngine",
            dependencies: [],
            path: "Sources/KeyboardEngine"
        ),
        .executableTarget(
            name: "InstantTranslator",
            dependencies: [
                "ControlVCore",
                "HotKey",
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "TelemetryDeck", package: "SwiftSDK"),
            ],
            path: "Sources/InstantTranslator"
        ),
        .testTarget(
            name: "KeyboardEngineTests",
            dependencies: ["KeyboardEngine"],
            path: "Tests/KeyboardEngineTests"
        ),
        .testTarget(
            name: "InstantTranslatorTests",
            dependencies: ["InstantTranslator", "ControlVCore"],
            path: "Tests/InstantTranslatorTests"
        ),
    ]
)
