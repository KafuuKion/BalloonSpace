// swift-tools-version: 5.10
import PackageDescription
import Foundation

// This branch selects the frozen liquid sources/macros. A fresh SwiftPM build is
// a new build identity; the historical six-stage native recipe is preserved too.
struct ReleaseProfile: Decodable { let modules: [String: [String]]; let sources: [String: [String]] }
let profileURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("packaging/liquid/build-profile.json")
let profile = try JSONDecoder().decode(ReleaseProfile.self, from: Data(contentsOf: profileURL))
func flags(_ module: String) -> [SwiftSetting] { profile.modules[module]!.map { .define($0) } }
// Keep Core on the frozen Release profile even in the explicit capture QA app.
let windowCaptureQA: [SwiftSetting] = ProcessInfo.processInfo.environment["BALLOON_BUILD_WINDOW_CAPTURE_QA"] == "1"
    ? [.define("BALLOONSPACE_WINDOW_CAPTURE_QA", .when(configuration: .release))] : []
let package = Package(
    name: "BalloonSpaceLiquid",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "BalloonSpace", targets: ["BalloonSpace"]),
        .executable(name: "balloonctl", targets: ["balloonctl"]),
        .library(name: "BalloonCore", targets: ["BalloonCore"]),
        .library(name: "BalloonMeshKit", targets: ["BalloonMeshKit"]),
        .library(name: "BalloonSolverV3", targets: ["BalloonSolverV3"])
    ],
    targets: [
        .target(name: "OrientationEnvironment", path: "Sources/OrientationEnvironment", publicHeadersPath: "include"),
        .executableTarget(name: "balloonctl", sources: ["main.swift"]),
        // Headless Round+Heart side-press probe (Batch B); release builds only.
        .executableTarget(name: "sidepress-probe", dependencies: ["BalloonCore"], path: "scripts/dev/sidepress-probe"),
        .executableTarget(name: "v3-verify", dependencies: ["BalloonCore", "BalloonMeshKit", "BalloonSolverV3"], path: "scripts/dev/v3-verify",
            linkerSettings: [.linkedFramework("CoreGraphics"), .linkedFramework("CoreText"), .linkedFramework("ImageIO")]),
        .target(name: "BalloonCore", dependencies: ["OrientationEnvironment"], sources: profile.sources["BalloonCore"], swiftSettings: flags("BalloonCore") + [.unsafeFlags(["-enforce-exclusivity=unchecked"], .when(configuration: .release))]),
        .target(name: "BalloonMeshKit", dependencies: ["BalloonCore"], sources: profile.sources["BalloonMeshKit"], swiftSettings: flags("BalloonMeshKit")),
        .target(name: "BalloonSolverV3", dependencies: ["BalloonCore"], path: "Sources/BalloonSolverV3"),
        .executableTarget(name: "BalloonSpace", dependencies: ["BalloonCore", "BalloonMeshKit", "BalloonSolverV3"],
            sources: profile.sources["BalloonSpace"],
            swiftSettings: flags("BalloonSpace") + windowCaptureQA,
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("QuartzCore"), .linkedFramework("Metal"), .linkedFramework("CoreGraphics"), .linkedFramework("CoreVideo"), .linkedFramework("IOKit"), .linkedFramework("Accelerate"), .linkedFramework("CoreMotion")]),
        // Swift Testing behaviour regressions; run in release via scripts/dev/run_release_tests.sh.
        .testTarget(name: "BalloonCoreTests", dependencies: ["BalloonCore"], path: "Tests/BalloonCoreTests"),
        .testTarget(name: "BalloonMeshKitTests", dependencies: ["BalloonMeshKit", "BalloonCore"], path: "Tests/BalloonMeshKitTests",
            resources: [.copy("Fixtures")]),
        .testTarget(name: "BalloonSolverV3Tests", dependencies: ["BalloonSolverV3", "BalloonCore", "BalloonMeshKit"], path: "Tests/BalloonSolverV3Tests"),
        // App-level product rules, importing the executable module @testable (no AppKit run loop).
        .testTarget(name: "BalloonSpaceAppTests", dependencies: ["BalloonSpace", "BalloonCore", "BalloonSolverV3"], path: "Tests/BalloonSpaceAppTests")
    ],
    swiftLanguageVersions: [.v5]
)
