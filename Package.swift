// swift-tools-version: 5.10

import PackageDescription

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
        .target(name: "BalloonCore"),
        .target(name: "BalloonWorld2", dependencies: ["BalloonCore"], swiftSettings: [.define("BALLOON_PRODUCT_LOCAL_FILL")], linkerSettings: [.linkedFramework("Accelerate")]),
        .target(name: "BalloonMeshKit", dependencies: ["BalloonCore"]),
        .executableTarget(
            name: "BalloonSpace",
            dependencies: ["BalloonCore", "BalloonMeshKit", "BalloonWorld2"]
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
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "BalloonWorld2Tests", dependencies: ["BalloonWorld2", "BalloonCore"]),
        .testTarget(
            name: "BalloonMeshKitTests",
            dependencies: ["BalloonMeshKit", "BalloonCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "BalloonSpaceTests",
            dependencies: ["BalloonSpace", "BalloonCore", "BalloonWorld2"]
        )
    ]
)
