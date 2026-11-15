#if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
import Foundation
import Darwin

/// Native release setup runs before candidate/settings/Core singletons. It does
/// not need a launcher, Python, a checkout path, or a supplied process environment.
enum LiquidReleaseBootstrap {
    #if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
    static let headlessArgument = "--svg-release-headless"
    private static let dataRootEnvironmentKey = "BALLOON_SVG_RELEASE_DATA_ROOT"
    private static let applicationSupportComponent = "BalloonSpace/SVGNextCandidate-SolutionA"
    #else
    static let headlessArgument = "--liquid-release-headless"
    private static let dataRootEnvironmentKey = "BALLOON_LIQUID_RELEASE_DATA_ROOT"
    private static let applicationSupportComponent = "BalloonSpace/LiquidCandidate"
    #endif
    static let observationArgument = "--liquid-release-observe-loop"
    static let isHeadless = CommandLine.arguments.contains(headlessArgument)
    // Explicit hidden natural-scheduler observation; ordinary headless restore
    // checks remain zero-step. This never enables windows or input monitors.
    static let observesProductLoop = isHeadless && CommandLine.arguments.contains(observationArgument)
    private(set) static var dataRoot: URL!
    private(set) static var stateRoot: URL!
    private(set) static var runRoot: URL!
    private(set) static var checkpoint: URL!
    private(set) static var recordedObstacles: URL?
    private(set) static var storageLocation = "unprepared"
    private static var storageClosed = false

    static func closeStorageIfNeeded() throws {
        precondition(Thread.isMainThread)
        guard !storageClosed else { return }
        try NC7StableCheckpoint.closeAfterDrain()
        storageClosed = true
    }

    static func prepare() throws {
        let environment = ProcessInfo.processInfo.environment
        // Diagnostic overrides are admitted only with an explicit native test
        // argument. A normal Finder launch cannot inherit a hidden/fixture route.
        let testRoot = isHeadless ? environment[dataRootEnvironmentKey] : nil
        let obstacleInput = isHeadless ? environment["BALLOON_R141_RECORDED_OBSTACLES"] : nil
        for key in environment.keys where key.hasPrefix("BALLOON_") { unsetenv(key) }
        let base: URL
        if let testRoot {
            guard !testRoot.isEmpty, (testRoot as NSString).isAbsolutePath else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            base = URL(fileURLWithPath: testRoot, isDirectory: true)
            storageLocation = "explicit-headless-test"
        } else {
            // Product state must not depend on where the .app is installed.
            // Existing repository-runtime state must be migrated explicitly at upgrade,
            // before launch; never switch roots after an access failure or silently
            // replace an existing per-user session with development state.
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            base = support.appendingPathComponent(applicationSupportComponent, isDirectory: true)
            storageLocation = "application-support"
        }
        dataRoot = base.standardizedFileURL
        stateRoot = dataRoot.appendingPathComponent("state", isDirectory: true)
        checkpoint = dataRoot.appendingPathComponent("owned-session.json")
        try FileManager.default.createDirectory(at: dataRoot, withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: 0o700)])
        let run = dataRoot.appendingPathComponent("runs/" + UUID().uuidString.lowercased(), isDirectory: true)
        runRoot = run
        try FileManager.default.createDirectory(at: run, withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: 0o700)])
        setenv("BALLOON_R141_REFERENCE_DOMAIN_SEPARATION", "1", 1)
        if observesProductLoop { setenv("BALLOON_R141_PIPELINE_OBSERVATION", "1", 1) }
        if let obstacleInput {
            guard (obstacleInput as NSString).isAbsolutePath else { throw CocoaError(.fileReadInvalidFileName) }
            recordedObstacles = URL(fileURLWithPath: obstacleInput)
        }
        let receipt: [String: Any] = ["nativeRelease": true, "headless": isHeadless,
            "observesProductLoop": observesProductLoop,
            "bundle": Bundle.main.bundleURL.path, "dataRoot": dataRoot.path,
            "runRoot": run.path, "storageLocation": storageLocation,
            "externalLauncherRequired": false, "initialization": "before candidate/settings/Core singletons"]
        try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
            .write(to: run.appendingPathComponent("native-launch.json"), options: .atomic)
    }

}
#endif
