// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "BalloonSpace",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BalloonSpace", targets: ["BalloonSpace"]),
        .library(name: "BalloonMeshKit", targets: ["BalloonMeshKit"]),
        .executable(name: "balloonbench", targets: ["balloonbench"]),
        .executable(name: "balloonc", targets: ["balloonc"]),
        .executable(name: "balloonctl", targets: ["balloonctl"])
    ],
    targets: [
        .target(name: "BalloonCore"),
        .target(name: "BalloonMeshKit", dependencies: ["BalloonCore"]),
        .executableTarget(
            name: "BalloonSpace",
            dependencies: ["BalloonCore", "BalloonMeshKit"]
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
        .testTarget(
            name: "BalloonMeshKitTests",
            dependencies: ["BalloonMeshKit", "BalloonCore"]
        ),
        .testTarget(
            name: "BalloonSpaceTests",
            dependencies: ["BalloonSpace", "BalloonCore"]
        )
    ]
)
