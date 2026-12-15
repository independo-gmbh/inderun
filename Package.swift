// swift-tools-version: 5.9
import PackageDescription

// This manifest lives at the repository root so the IndeRun Swift SDK is
// consumable via Swift Package Manager by URL + git tag, e.g.:
//   .package(url: "https://github.com/independo-gmbh/inderun.git", from: "0.1.0")
// The sources remain under ios/IndeRun/, referenced explicitly via `path:`.
let package = Package(
    name: "IndeRun",
    // The floor matches the deployment targets the committed route-core XCFrameworks are built for
    // (IOS_MIN / MACOS_MIN in scripts/build-route-core-apple.mjs); lowering it means rebuilding them.
    platforms: [
        .iOS(.v16),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "IndeRunContracts",
            targets: ["IndeRunContracts"]
        ),
        .library(
            name: "IndeRun",
            targets: ["IndeRunSwift"]
        ),
        .library(
            name: "IndeRunCore",
            targets: ["IndeRunCore"]
        ),
        .library(
            name: "IndeRunAppleProviders",
            targets: ["IndeRunAppleProviders"]
        ),
        .library(
            name: "IndeRunOpenAIProviders",
            targets: ["IndeRunOpenAIProviders"]
        ),
        .library(
            name: "IndeRunNeuralSpeech",
            targets: ["IndeRunNeuralSpeech"]
        ),
        .library(
            name: "IndeRunCoreAIProviders",
            targets: ["IndeRunCoreAIProviders"]
        )
    ],
    targets: [
        .target(
            name: "IndeRunContracts",
            dependencies: [],
            path: "ios/IndeRun/Sources/IndeRunContracts"
        ),
        .target(
            name: "IndeRunSwift",
            dependencies: ["IndeRunCore", "IndeRunContracts"],
            path: "ios/IndeRun/Sources/IndeRunSwift"
        ),
        // The shared Rust route planner, built by scripts/build-route-core-apple.mjs
        // and committed: SwiftPM resolves this package from a git tag, so the tag
        // has to contain the binary. See ios/IndeRun/README.md.
        .binaryTarget(
            name: "InderunRouteCoreFFI",
            path: "ios/IndeRun/Frameworks/InderunRouteCoreFFI.xcframework"
        ),
        // The German speech text normalizer, from the same crate with the `speech-text` feature
        // and committed for the same reason. Separate from the planner so only the neural speech
        // module carries it. See scripts/build-route-core-apple.mjs.
        .binaryTarget(
            name: "InderunSpeechTextFFI",
            path: "ios/IndeRun/Frameworks/InderunSpeechTextFFI.xcframework"
        ),
        .target(
            name: "IndeRunCore",
            dependencies: ["IndeRunContracts", "InderunRouteCoreFFI"],
            path: "ios/IndeRun/Sources/IndeRunCore"
        ),
        .target(
            name: "IndeRunAppleProviders",
            dependencies: ["IndeRunCore", "IndeRunContracts"],
            path: "ios/IndeRun/Sources/IndeRunAppleProviders"
        ),
        .target(
            name: "IndeRunOpenAIProviders",
            dependencies: ["IndeRunCore", "IndeRunContracts"],
            path: "ios/IndeRun/Sources/IndeRunOpenAIProviders"
        ),
        .target(
            name: "IndeRunNeuralSpeech",
            dependencies: ["IndeRunCore", "IndeRunContracts", "InderunSpeechTextFFI"],
            path: "ios/IndeRun/Sources/IndeRunNeuralSpeech"
        ),
        // Apple Core AI (iOS 27 / macOS 27). Everything Core AI-specific sits behind
        // `#if canImport(CoreAI)`, so the target builds to a stub on an older Xcode.
        .target(
            name: "IndeRunCoreAIProviders",
            dependencies: ["IndeRunNeuralSpeech", "IndeRunCore", "IndeRunContracts"],
            path: "ios/IndeRun/Sources/IndeRunCoreAIProviders"
        ),
        // Consumer-compilation smoke tests. Each depends on exactly one product and
        // proves that product's `@_exported import` chain hands a consumer the types
        // its own signatures use. IndeRunTests below cannot: it depends on all seven
        // modules directly, which is what hid the missing re-exports until #189.
        // Do not add dependencies to either of these -- the short list is the test.
        .testTarget(
            name: "IndeRunUmbrellaConsumerTests",
            dependencies: ["IndeRunSwift"],
            path: "ios/IndeRun/Tests/IndeRunUmbrellaConsumerTests"
        ),
        .testTarget(
            name: "IndeRunProviderConsumerTests",
            dependencies: ["IndeRunOpenAIProviders"],
            path: "ios/IndeRun/Tests/IndeRunProviderConsumerTests"
        ),
        .testTarget(
            name: "IndeRunTests",
            dependencies: [
                "IndeRunSwift",
                "IndeRunContracts",
                "IndeRunCore",
                "IndeRunAppleProviders",
                "IndeRunOpenAIProviders",
                "IndeRunNeuralSpeech",
                "IndeRunCoreAIProviders"
            ],
            path: "ios/IndeRun/Tests/IndeRunTests"
        )
    ]
)
