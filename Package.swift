// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "BalloonBoard",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BalloonBoard", targets: ["BalloonBoard"]),
        .library(name: "BalloonMeshKit", targets: ["BalloonMeshKit"]),
        .executable(name: "balloonbench", targets: ["balloonbench"]),
        .executable(name: "balloonc", targets: ["balloonc"])
    ],
    targets: [
        .target(name: "BalloonCore"),
        .target(name: "BalloonMeshKit", dependencies: ["BalloonCore"]),
        .executableTarget(
            name: "BalloonBoard",
            dependencies: ["BalloonCore", "BalloonMeshKit"]
        ),
        .executableTarget(
            name: "balloonbench",
            dependencies: ["BalloonCore"]
        ),
        .executableTarget(
            name: "balloonc",
            dependencies: ["BalloonCore", "BalloonMeshKit"]
        ),
        .testTarget(
            name: "BalloonCoreTests",
            dependencies: ["BalloonCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "BalloonMeshKitTests",
            dependencies: ["BalloonMeshKit", "BalloonCore"]
        )
    ]
)
