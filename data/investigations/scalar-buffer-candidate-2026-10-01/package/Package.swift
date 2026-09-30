// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "SparseBufferCandidate", platforms: [.macOS(.v14)], targets: [.target(name: "BalloonCore"), .target(name: "BalloonWorld2", dependencies: ["BalloonCore"], swiftSettings: [.define("BALLOON_PRODUCT_LOCAL_FILL")], linkerSettings: [.linkedFramework("Accelerate")]), .testTarget(name: "BalloonWorld2Tests", dependencies: ["BalloonWorld2", "BalloonCore"])])
