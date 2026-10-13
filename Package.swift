// swift-tools-version: 5.10

import PackageDescription
import Foundation

// Explicit dedicated packaging profile; ordinary and candidate builds are unchanged.
let gasProductTesting = ProcessInfo.processInfo.environment["BALLOONSPACE_BUILD_PROFILE"] == "nc7-ordinary1x-gas-product-tests"
let gasProduct = gasProductTesting || ProcessInfo.processInfo.environment["BALLOONSPACE_BUILD_PROFILE"] == "nc7-ordinary1x-gas-product"
let ordinary1xDaily = gasProduct || ProcessInfo.processInfo.environment["BALLOONSPACE_BUILD_PROFILE"] == "nc7-ordinary1x-daily"
let ordinary1xDailySettings: [SwiftSetting] = ordinary1xDaily ? [
    .define("BALLOON_NC7_ORDINARY_FAMILY_EXTENSION"),
    .define("BALLOON_NC7_ORDINARY_APP_CANDIDATE"),
    .define("BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT"),
    .define("BALLOONSPACE_LEGACY_RELEASE"),
    .define("BALLOONSPACE_NC7_ORDINARY1X_DAILY")
] : []

// Separate opt-in compilation; explicit World/factory policy still defaults to ordinary.
let materialBirthSettings: [SwiftSetting] = ProcessInfo.processInfo.environment["BALLOONSPACE_LOCAL_MATERIAL_BIRTH"] == "1"
    ? [.define("BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT")] : []

// New opt-in capability uses normal World/public cold APIs, with no fixture flags.
let gasCoreSettings: [SwiftSetting] = gasProduct ? [.define("BALLOON_GAS_PRODUCT_PROFILE")] : []
let gasAppSettings: [SwiftSetting] = gasProduct ? [
    .define("BALLOON_GAS_PRODUCT_PROFILE"),
    .define("BALLOONSPACE_SELECTED_DRY_APP_COLD_RESTORE"),
    .define("BALLOONSPACE_ORDINARY_GAS_PRODUCT_ROUTING")
] : []
let gasTestingSettings: [SwiftSetting] = gasProductTesting ? [.define("BALLOON_GAS_PRODUCT_TESTING")] : []
let selectedMaterialSettings: [SwiftSetting] = gasProduct
    ? [.define("BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT")] : materialBirthSettings

let package = Package(
    name: "BalloonSpace",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BalloonSpace", targets: ["BalloonSpace"]),
        .library(name: "BalloonMeshKit", targets: ["BalloonMeshKit"]),
        .library(name: "BalloonWorld2", targets: ["BalloonWorld2"]),
        .executable(name: "balloonbench", targets: ["balloonbench"]),
        .executable(name: "balloonc", targets: ["balloonc"]),
        .executable(name: "balloonctl", targets: ["balloonctl"])
    ],
    targets: [
        .target(name: "BalloonCore", swiftSettings: ordinary1xDailySettings + selectedMaterialSettings + gasCoreSettings + gasTestingSettings),
        .target(name: "BalloonWorld2", dependencies: ["BalloonCore"], swiftSettings: [.define("BALLOON_PRODUCT_LOCAL_FILL")], linkerSettings: [.linkedFramework("Accelerate")]),
        .target(name: "BalloonMeshKit", dependencies: ["BalloonCore"]),
        .executableTarget(
            name: "BalloonSpace",
            dependencies: ["BalloonCore", "BalloonMeshKit", "BalloonWorld2"],
            swiftSettings: ordinary1xDailySettings + selectedMaterialSettings + gasAppSettings + gasTestingSettings
        ),
        .executableTarget(
            name: "balloonbench",
            dependencies: ["BalloonCore", "BalloonMeshKit"]
        ),
        .executableTarget(
            name: "balloonc",
            dependencies: ["BalloonCore", "BalloonMeshKit"]
        ),
        .executableTarget(name: "balloonctl"),
        .testTarget(
            name: "BalloonCoreTests",
            dependencies: ["BalloonCore"],
            resources: [.copy("Fixtures")],
            swiftSettings: ordinary1xDailySettings + selectedMaterialSettings + gasCoreSettings + gasTestingSettings
        ),
        .testTarget(name: "BalloonWorld2Tests", dependencies: ["BalloonWorld2", "BalloonCore"]),
        .testTarget(
            name: "BalloonMeshKitTests",
            dependencies: ["BalloonMeshKit", "BalloonCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "BalloonSpaceTests",
            dependencies: ["BalloonSpace", "BalloonCore", "BalloonWorld2"],
            swiftSettings: ordinary1xDailySettings + selectedMaterialSettings + gasAppSettings + gasTestingSettings
        )
    ]
)
