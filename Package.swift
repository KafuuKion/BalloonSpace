// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "BalloonBoard",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BalloonBoard", targets: ["BalloonBoard"])
    ],
    targets: [
        .target(name: "BalloonCore"),
        .executableTarget(
            name: "BalloonBoard",
            dependencies: ["BalloonCore"]
        ),
        .testTarget(
            name: "BalloonCoreTests",
            dependencies: ["BalloonCore"],
            resources: [.copy("Fixtures")]
        )
    ]
)
