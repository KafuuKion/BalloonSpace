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
// The SVG QA candidate uses a run-scoped socket, never the legacy product socket.
let appFlags = Set(profile.modules["BalloonSpace"]!)
let candidateControlSocket: [SwiftSetting] = appFlags.isSuperset(of: ["BALLOONSPACE_NC7_ORDINARY1X_DAILY", "BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE"])
    ? [.define("BALLOONSPACE_CANDIDATE_CONTROL_SOCKET")] : []
let package = Package(
    name: "BalloonSpaceLiquid",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "BalloonSpace", targets: ["BalloonSpace"]),
        .executable(name: "balloonctl", targets: ["balloonctl"]),
        .library(name: "BalloonCore", targets: ["BalloonCore"]),
        .library(name: "BalloonMeshKit", targets: ["BalloonMeshKit"]),
        .library(name: "BalloonWorld2", targets: ["BalloonWorld2"])
    ],
    targets: [
        .target(name: "OrientationEnvironment", path: "Sources/OrientationEnvironment", publicHeadersPath: "include"),
        .executableTarget(name: "balloonctl", sources: ["main.swift"], swiftSettings: candidateControlSocket),
        // Headless Round+Heart side-press probe (Batch B); release builds only.
        .executableTarget(name: "sidepress-probe", dependencies: ["BalloonCore"], path: "scripts/dev/sidepress-probe"),
        .target(name: "BalloonCore", dependencies: ["OrientationEnvironment"], sources: profile.sources["BalloonCore"], swiftSettings: flags("BalloonCore") + [.unsafeFlags(["-enforce-exclusivity=unchecked"], .when(configuration: .release))]),
        .target(name: "BalloonMeshKit", dependencies: ["BalloonCore"], sources: profile.sources["BalloonMeshKit"], swiftSettings: flags("BalloonMeshKit")),
        .target(name: "BalloonWorld2", dependencies: ["BalloonCore"], sources: profile.sources["BalloonWorld2"], swiftSettings: flags("BalloonWorld2"),
                linkerSettings: [.linkedFramework("Accelerate")]),
        .executableTarget(name: "BalloonSpace", dependencies: ["BalloonCore", "BalloonMeshKit", "BalloonWorld2"],
            sources: profile.sources["BalloonSpace"],
            swiftSettings: flags("BalloonSpace") + windowCaptureQA,
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("QuartzCore"), .linkedFramework("Metal"), .linkedFramework("CoreGraphics"), .linkedFramework("CoreVideo"), .linkedFramework("IOKit"), .linkedFramework("Accelerate"), .linkedFramework("CoreMotion")])
    ],
    swiftLanguageVersions: [.v5]
)
