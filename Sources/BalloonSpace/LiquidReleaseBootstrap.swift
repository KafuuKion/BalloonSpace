import Foundation
import Darwin

/// Native release setup runs before candidate/settings/Core singletons. It does
/// not need a launcher, Python, a checkout path, or a supplied process environment.
enum LiquidReleaseBootstrap {
    static let headlessArgument = "--svg-release-headless"
    private static let dataRootEnvironmentKey = "BALLOON_SVG_RELEASE_DATA_ROOT"
    private static let applicationSupportComponent = "BalloonSpace/SVGNextCandidate-SolutionA"
    static let applicationSupportName = applicationSupportComponent

    static func validateDirectoryAncestors(_ directory: URL) throws {
        var current = directory.standardizedFileURL
        while current.path != "/" {
            var info = stat()
            if lstat(current.path, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFLNK) {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            let parent = current.deletingLastPathComponent()
            if parent == current { break }
            current = parent
        }
    }
    static let observationArgument = "--liquid-release-observe-loop"
    static let isHeadless = CommandLine.arguments.contains(headlessArgument)
    #if DEBUG || BALLOONSPACE_WINDOW_CAPTURE_QA
    static let consumedInputCaptureArgument = "--dev-capture-consumed-input"
    static let capturesConsumedInput = CommandLine.arguments.contains(consumedInputCaptureArgument)
    #else
    static let capturesConsumedInput = false
    #endif
    // Explicit hidden natural-scheduler observation; ordinary headless restore
    // checks remain zero-step. This never enables windows or input monitors.
    static let observesProductLoop = isHeadless && CommandLine.arguments.contains(observationArgument)
    /// Length of the one-shot hidden loop observation (World pause after resume).
    /// Default 6.5 s; a headless observer may ask for a longer whole-App
    /// measurement window with `--liquid-release-observe-seconds <6.5...600>`.
    static let observationSecondsArgument = "--liquid-release-observe-seconds"
    static let defaultObservationSeconds = 6.5
    static let observationSeconds: Double = {
        let arguments = CommandLine.arguments
        guard observesProductLoop, let index = arguments.firstIndex(of: observationSecondsArgument),
              index + 1 < arguments.count, let value = Double(arguments[index + 1]),
              value.isFinite else { return defaultObservationSeconds }
        return min(max(value, defaultObservationSeconds), 600)
    }()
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

    private static func developmentCaptureRoot(_ path: String?) throws -> URL {
        func existingPath(_ path: String) -> String? {
            guard let resolved = realpath(path, nil) else { return nil }
            defer { free(resolved) }
            return String(cString: resolved)
        }
        let count = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        guard count > 0 else { throw CocoaError(.fileWriteInvalidFileName) }
        var buffer = [CChar](repeating: 0, count: count)
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, count) == count,
              let temporaryParent = existingPath(String(cString: buffer)),
              let path, (path as NSString).isAbsolutePath,
              let selected = existingPath(path), selected.hasPrefix(temporaryParent + "/") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        // Darwin may return TMPDIR. Only its regular per-user T directory is admissible.
        let parentComponents = URL(fileURLWithPath: temporaryParent).pathComponents
        var info = stat()
        guard parentComponents.count == 7, temporaryParent.hasPrefix("/private/var/folders/"),
              parentComponents.last == "T", lstat(temporaryParent, &info) == 0,
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              info.st_uid == getuid(), info.st_mode & 0o777 == 0o700 else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let root = URL(fileURLWithPath: selected, isDirectory: true)
        let seed = root.appendingPathComponent("owned-session.json")
        guard existingPath(seed.path) == seed.path,
              try seed.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try Self.validateDirectoryAncestors(root.appendingPathComponent("runs", isDirectory: true))
        return root
    }

    static func prepare() throws {
        let environment = ProcessInfo.processInfo.environment
        // Diagnostic overrides are admitted only with an explicit native test
        // argument. A normal Finder launch cannot inherit a hidden/fixture route.
        let testRoot = isHeadless || capturesConsumedInput ? environment[dataRootEnvironmentKey] : nil
        let obstacleInput = isHeadless ? environment["BALLOON_R141_RECORDED_OBSTACLES"] : nil
        for key in environment.keys where key.hasPrefix("BALLOON_") { unsetenv(key) }
        let base: URL
        if capturesConsumedInput {
            base = try developmentCaptureRoot(testRoot)
            storageLocation = "explicit-development-capture"
        } else if let testRoot {
            guard !testRoot.isEmpty, (testRoot as NSString).isAbsolutePath else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            let selected = URL(fileURLWithPath: testRoot, isDirectory: true)
            guard !selected.pathComponents.contains(where: { $0 == "." || $0 == ".." }) else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            try Self.validateDirectoryAncestors(selected.appendingPathComponent("runs", isDirectory: true))
            base = selected
            storageLocation = "explicit-headless-test"
        } else {
            // Product state must not depend on where the .app is installed.
            // Existing repository-runtime state must be migrated explicitly at upgrade,
            // before launch; never switch roots after an access failure or silently
            // replace an existing per-user session with development state.
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            base = support.appendingPathComponent(applicationSupportComponent, isDirectory: true).standardizedFileURL
            storageLocation = "application-support"
        }
        // Keep validated explicit paths as supplied. Foundation may shorten
        // /private/var to the /var symlink, which the no-follow lease must reject.
        dataRoot = base
        stateRoot = dataRoot.appendingPathComponent("state", isDirectory: true)
        checkpoint = dataRoot.appendingPathComponent("owned-session.json")
        try FileManager.default.createDirectory(at: dataRoot, withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: 0o700)])
        setenv("BALLOON_R141_REFERENCE_DOMAIN_SEPARATION", "1", 1)
        if observesProductLoop { setenv("BALLOON_R141_PIPELINE_OBSERVATION", "1", 1) }
        if let obstacleInput {
            guard (obstacleInput as NSString).isAbsolutePath else { throw CocoaError(.fileReadInvalidFileName) }
            recordedObstacles = URL(fileURLWithPath: obstacleInput)
        }
    }

    /// One fixed folder for this launch's diagnostic receipts, reused (and
    /// overwritten) by the next launch instead of a new folder per run. The
    /// instance lock is already held, so no other process writes here.
    static func prepareRun() throws {
        let run = dataRoot.appendingPathComponent("runtime", isDirectory: true)
        runRoot = run
        try FileManager.default.createDirectory(at: run, withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: 0o700)])
        let receipt: [String: Any] = ["nativeRelease": true, "headless": isHeadless,
            "observesProductLoop": observesProductLoop,
            "bundle": Bundle.main.bundleURL.path, "dataRoot": dataRoot.path,
            "runRoot": run.path, "storageLocation": storageLocation,
            "externalLauncherRequired": false, "initialization": "after stable lease; before App runtime construction"]
        try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
            .write(to: run.appendingPathComponent("native-launch.json"), options: .atomic)
    }

}
