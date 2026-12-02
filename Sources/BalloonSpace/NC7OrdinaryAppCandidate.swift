import Foundation
import BalloonCore
import Darwin

/// Geometry-only ordinary 1.x trial. It has no bridge/controller or command filter.
/// Every process has a fresh namespace; no production or prior-candidate restore.
enum NC7OrdinaryAppCandidate {
    // Product-development bundle identity only; never broadens the NC7 admission.
    static var svgFutureSelected: Bool {
        return Bundle.main.bundleIdentifier == "com.balloonspace.svg-next-candidate"
    }

    static let launchArgument = "--nc7-ordinary-round"
    static let bundleIdentifier = "com.balloonspace.nc7-ordinary-round-candidate"
    static let executableName = "BalloonSpaceNC7Ordinary"
    // A separate opt-in identity: the reviewed ROUND launch never broadens.
    static let familiesLaunchArgument = "--nc7-ordinary-families"
    static let familiesBundleIdentifier = "com.balloonspace.nc7-ordinary-families-candidate"
    static let familiesExecutableName = "BalloonSpaceNC7OrdinaryFamilies"
    static let familiesCompiled = true
    static let compiled = true
    static func isSelected(arguments: [String]) -> Bool {
        (compiled && arguments.contains(launchArgument))
            || (familiesCompiled && arguments.contains(familiesLaunchArgument))
    }
    // A dedicated daily build selects itself without hidden launch arguments.
    // The reviewed candidate CLI identities and validation stay independent.
    static let selected = isSelected(arguments: CommandLine.arguments)
        || NC7Ordinary1xDailyEntry.profileRequested
    // Production paths and default backend stay unchanged when this route is absent.
    static var applicationSupportName: String {
        if svgFutureSelected { return "BalloonSpace-SVG-Future" }
        return NC7StableCheckpoint.supportName
    }
    static var supportDirectory: URL {
        return NC7StableCheckpoint.rootURL
    }
    static let runID = UUID().uuidString
    static let supportDirectoryName = "BalloonSpace-NC7/" + runID
    // A short private socket path avoids sockaddr_un's 104-byte limit even when
    // the user's home is long. State stays in Application Support, never /tmp.
    // macOS /tmp is a system symlink. Use its canonical spelling so the
    // candidate's ancestor check does not reject the normal system temp root.
    static let ipcDirectory = URL(fileURLWithPath: "/private/tmp/bs-r141-optical-isolated-" + runID, isDirectory: true)
    private(set) static var roundAsset: BalloonMeshAsset?
    private(set) static var selectedAssets: [BalloonMeshAsset] = []
    private(set) static var preparedWorldSelection = NC7OrdinaryWorldConstruction.Selection()


    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// Pure admission for tests. A dedicated bundle must explicitly select this
    /// route; a request in an ordinary/miscompiled bundle fails before settings.
    static func validate(arguments: [String], bundleID: String?, executable: String?,
                         compiled: Bool = NC7OrdinaryAppCandidate.compiled,
                         familiesCompiled: Bool = NC7OrdinaryAppCandidate.familiesCompiled) throws -> Bool {
        let roundRequests = arguments.filter { $0 == launchArgument }.count
        let familyRequests = arguments.filter { $0 == familiesLaunchArgument }.count
        let requested = roundRequests + familyRequests > 0
        let dedicated = [bundleIdentifier, familiesBundleIdentifier].contains(bundleID ?? "")
            || [executableName, familiesExecutableName].contains(executable ?? "")
        guard requested || dedicated else { return false }
        guard compiled else { throw Failure("NC7 ordinary candidate support is not compiled.") }
        guard roundRequests + familyRequests == 1 else {
            throw Failure("Select exactly one NC7 ordinary launch mode, without duplicates.")
        }
        let families = familyRequests == 1
        guard !families || familiesCompiled else {
            throw Failure("NC7 ordinary family extension is not compiled.")
        }
        let expectedBundle = families ? familiesBundleIdentifier : bundleIdentifier
        let expectedExecutable = families ? familiesExecutableName : executableName
        guard bundleID == expectedBundle, executable == expectedExecutable else {
            throw Failure("Use the dedicated NC7 ordinary bundle for the selected mode.")
        }
        let allowed: Set<String> = [families ? familiesLaunchArgument : launchArgument,
            "--legacy-world1-backend", "--debug-menu"]
        // The family route is a fixed five-family selection, not a positional
        // family filter. Do not silently accept labels or unknown extra options.
        guard !families || arguments.dropFirst().allSatisfy({ allowed.contains($0) }) else {
            throw Failure("The NC7 family mode does not accept family names or extra arguments.")
        }
        guard !arguments.dropFirst().contains(where: { $0.hasPrefix("--") && !allowed.contains($0) }) else {
            throw Failure("The NC7 ordinary candidate cannot be combined with other launch modes.")
        }
        return true
    }

    static func prepareOrExit() {
        do {
            try NC7OrdinaryGasProductFactory.validateCompilation()
            let daily = try NC7Ordinary1xDailyEntry.validate(arguments: CommandLine.arguments,
                bundleID: Bundle.main.bundleIdentifier, executable: Bundle.main.executableURL?.lastPathComponent)
            if !daily {
                guard try validate(arguments: CommandLine.arguments, bundleID: Bundle.main.bundleIdentifier,
                                   executable: Bundle.main.executableURL?.lastPathComponent) else { return }
            }
            guard let root = Bundle.main.resourceURL?.appendingPathComponent("NC7") else {
                throw Failure("NC7 bundle resource directory is missing.")
            }
            if daily { try NC7Ordinary1xDailyEntry.validateResourceSet(at: Bundle.main.resourceURL!) }
            // Only the dedicated bundle. No CWD/environment search or legacy fallback.
            let assets: [BalloonMeshAsset]
            if daily || CommandLine.arguments.contains(familiesLaunchArgument) {
                if daily {
                    let prepared = try NC7OrdinaryWorldConstruction.prepareDaily(resources: root.deletingLastPathComponent())
                    preparedWorldSelection = prepared
                    assets = prepared.familyAssets
                } else {
                    assets = try loadFamilyAssets(at: root)
                }
            } else {
                assets = [try loadRound(at: root)]
            }
            guard daily else { throw Failure("Daily compiled profile requires its daily identity.") }
            try NC7StableCheckpoint.prepare(resources: Bundle.main.resourceURL!, assets: assets)
            try validateDirectoryAncestors(ipcDirectory.deletingLastPathComponent())
            try createFreshDirectory(ipcDirectory)
            selectedAssets = assets
            roundAsset = assets.first { $0.shape == "round" }
            fputs("NC7 stable ordinary route: \(NC7StableCheckpoint.rootURL.path)\n", stderr)
        } catch {
            let message = "NC7 ordinary candidate refused to start: \(error)"
            fputs(message + "\n", stderr)
            // Admission failures are terminal and never open a modal UI.
            exit(EXIT_FAILURE)
        }
    }

    static func validateDirectoryAncestors(_ url: URL) throws {
        var ancestor = url
        while true {
            var info = stat()
            if lstat(ancestor.path, &info) == 0 {
                guard (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
                      info.st_uid == getuid() || info.st_uid == 0 else {
                    throw Failure("Candidate state ancestor is aliased or not owned: \(ancestor.path)")
                }
            } else if errno != ENOENT {
                throw Failure("Cannot inspect candidate state ancestor: \(ancestor.path)")
            }
            if ancestor.path == "/" { break }
            ancestor.deleteLastPathComponent()
        }
    }

    static func createFreshDirectory(_ url: URL) throws {
        guard mkdir(url.path, mode_t(0o700)) == 0 else {
            throw Failure("Cannot create a fresh private candidate directory at \(url.path) (errno \(errno)).")
        }
    }

    static func loadRound(at root: URL) throws -> BalloonMeshAsset {
        try NC7OrdinaryGeometry.makeAsset(
            indexData: Data(contentsOf: root.appendingPathComponent("accepted-index.json")),
            resourceData: Data(contentsOf: root.appendingPathComponent("assets/round.nc7geometry.json")))
    }

    /// All-or-nothing, bundle-only reads. Canonical notes is the accepted finalnotes
    /// geometry. No alias/resource guessing and no donor physical recipe decoding.
    static func loadFamilyAssets(at root: URL) throws -> [BalloonMeshAsset] {
        let index = try Data(contentsOf: root.appendingPathComponent("accepted-index.json"))
        var assets = [try NC7OrdinaryGeometry.makeAsset(indexData: index,
            resourceData: Data(contentsOf: root.appendingPathComponent("assets/round.nc7geometry.json")))]
        for policy in NC7OrdinaryFamilyGeometry.addedPolicies {
            let family = policy.descriptor.family
            let bytes = try Data(contentsOf: root.appendingPathComponent("assets/\(family).nc7geometry.json"))
            assets.append(try NC7OrdinaryFamilyGeometry.makeAsset(indexData: index,
                resourceData: bytes, family: family, policy: policy))
        }
        return assets
    }
}

/// The same prepared, immutable selection feeds initial and joined replacement worlds.
/// Preparation completes before the stable checkpoint or App publishes any state.
enum NC7OrdinaryWorldConstruction {
    static let materialCompiled = true
    struct Selection {
        var familyAssets: [BalloonMeshAsset] = []
        var holeAssets: [BalloonMeshAsset] = []
        var policies: [BalloonShape: OrdinaryBirthMaterialPolicy] = [:]
        var assets: [BalloonMeshAsset] { familyAssets + holeAssets }
    }
    static func prepareDaily(resources: URL) throws -> Selection {
        try NC7Ordinary1xDailyEntry.validateResourceSet(at: resources)
        var selection = Selection()
        let index = try Data(contentsOf: resources.appendingPathComponent("NC7/accepted-index.json"))
        let policies: [NC7LegacyGeometryAdapter.CompatibilityPolicy] = [.current1xSingleBodyV1] + NC7OrdinaryFamilyGeometry.addedPolicies
        for policy in policies {
            let family = policy.descriptor.family
            let recipe = try LocalNeckMaterialRecipe.prepare(indexData: index,
                resourceData: Data(contentsOf: resources.appendingPathComponent("NC7/assets/\(family).nc7geometry.json")),
                family: family, policy: policy)
            guard let shape = BalloonShape(rawValue: family), selection.policies[shape] == nil else {
                throw NC7OrdinaryAppCandidate.Failure("Duplicate or unknown daily material family.")
            }
            selection.familyAssets.append(recipe.sourceBoundAsset)
            selection.policies[shape] = .authenticatedLocalNeck(recipe)
        }
        // Closed, named reads only. Extra files in meshes never broaden daily selection.
        for family in ["donut", "treble"] {
            let asset = try BalloonMeshAsset.load(Data(contentsOf: resources.appendingPathComponent("meshes/\(family).balloonmesh")))
            guard asset.shape == family else { throw NC7OrdinaryAppCandidate.Failure("Daily hole family mismatch.") }
            selection.holeAssets.append(asset)
        }
        if NC7OrdinaryGasProductFactory.compiled {
            try NC7OrdinaryGasProductFactory.validateSelection(selection)
        }
        return selection
    }
    /// All normal App world construction uses this seam. Off retains makeWorld's
    /// original behavior; on fresh and resumed worlds use the same selected policy.
    static func makeRoutedWorld(settings: PhysicsSettings, rng: RandomSource,
                          selection: Selection = NC7OrdinaryAppCandidate.preparedWorldSelection) throws -> PhysicsWorld {
        return PhysicsWorld.makeDryZeroStockOwned(settings: settings, rng: rng, birthMaterialPolicies: selection.policies)
    }
    static func makeWorld(settings: PhysicsSettings, rng: RandomSource,
                          selection: Selection = NC7OrdinaryAppCandidate.preparedWorldSelection) -> PhysicsWorld {
        PhysicsWorld(settings: settings, rng: rng, birthMaterialPolicies: selection.policies)
    }
}
