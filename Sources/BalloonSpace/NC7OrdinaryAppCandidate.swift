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

    /// Errors reach main.swift, which tells the user instead of vanishing from the Dock.
    static func prepare() throws {
        try NC7OrdinaryGasProductFactory.validateCompilation()
        guard let resources = Bundle.main.resourceURL else {
            throw Failure("The app's bundled resources are missing.")
        }
        // Bundled resources are part of the signed app; their own decoders
        // report damage. No pinned byte hashes or launch-argument gate.
        let prepared = try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        preparedWorldSelection = prepared
        let assets = prepared.familyAssets
        try NC7StableCheckpoint.prepare(resources: resources, assets: assets)
        try validateDirectoryAncestors(ipcDirectory.deletingLastPathComponent())
        try createFreshDirectory(ipcDirectory)
        selectedAssets = assets
        roundAsset = assets.first { $0.shape == "round" }
        fputs("NC7 stable ordinary route: \(NC7StableCheckpoint.rootURL.path)\n", stderr)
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
