import Foundation
import BalloonCore

/// Values only. The editor owns its task; the existing coordinator owns publication.
struct CustomShapeAuthoringService: Sendable {
    struct Request: Sendable {
        let record: CustomShapeRecord
        let transitionHeightMeters: Double
        let previousCandidateRevision: UUID?
    }
    let generate: @Sendable (Request) async throws -> CustomShapeCandidateStore.Snapshot
    let load: @Sendable (CustomShapeRecord) async throws -> CustomShapeCandidateStore.Snapshot?
}
typealias CustomShapeAuthoringFactory = @Sendable () async throws -> CustomShapeAuthoringService

/// One lazy capability per library, shared by all its editors. No startup file reads.
actor CustomShapeAuthoringCapability {
    private let root: URL
    private var pending: Task<CustomShapeAuthoringService, Error>?
    init(root: URL) { self.root = root }
    func service() async throws -> CustomShapeAuthoringService {
        if let pending { return try await pending.value }
        let root = root
        let task = Task.detached { try CustomShapeAuthoringProvider.bundled(storageRoot: root) }
        pending = task
        do { return try await task.value }
        catch { pending = nil; throw error }
    }
}

enum CustomShapeAuthoringProvider {
    /// Frozen authoring implementation/closure, independent of current physical Core build.
    private static let generatorImplementationIdentity = "9066ea3f21fb53b27628249a19c9521b51f8494fd3a5c1f05d571f22f2387d4b"
    static var availableInProfile: Bool {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && !BALLOONSPACE_SVG_FUTURE
        false
        #else
        true
        #endif
    }
    /// Provisioned by the build owner, never selected from SVG metadata or a file picker.
    /// This is an environment input, separate from the compiled source identity.
    struct Manifest: Codable, Sendable {
        let schema: String
        let sourceIdentity: String
        let python: URL
        let driver: URL
        let repository: URL
        let closurePins: [String: String]
        let numericalRuntimePins: [String: String]
        let referenceImplementationSHA256: String
        let timeoutSeconds: Double
        let bundledRepositoryPath: String?
        let bundledDriverPath: String?
    }
    static func bundled(storageRoot: URL) throws -> CustomShapeAuthoringService {
        guard availableInProfile else { throw failure("profile_unavailable") }
        guard let url = Bundle.main.url(forResource: "CustomShapeAuthoringProvider", withExtension: "json") else {
            throw failure("provider_unconfigured")
        }
        return try provisioned(manifestURL: url, storageRoot: storageRoot)
    }
    /// Internal provision/test entry, not exposed through any App UI or uploaded file.
    static func provisioned(manifestURL: URL, storageRoot: URL) throws -> CustomShapeAuthoringService {
        guard availableInProfile else { throw failure("profile_unavailable") }
        let decoded = try JSONDecoder().decode(Manifest.self, from: CustomShapeNativeGenerationTool.read(manifestURL, maximum: 100_000))
        // Build-owned resource paths only; preserve every source/runtime content pin.
        // Resolve at load time so moving this App does not retain a diagnostics path.
        let resources = manifestURL.deletingLastPathComponent().resolvingSymlinksInPath()
        func resource(_ relative: String?, fallback: URL) throws -> URL {
            guard let relative else { return fallback }
            guard !relative.isEmpty, !relative.hasPrefix("/"),
                  !relative.split(separator: "/").contains("..") else { throw failure("provider_binding") }
            let resolved = resources.appendingPathComponent(relative).standardizedFileURL
            guard resolved.path.hasPrefix(resources.path + "/"),
                  resolved == resolved.resolvingSymlinksInPath() else { throw failure("provider_binding") }
            return resolved
        }
        let manifest = Manifest(schema: decoded.schema, sourceIdentity: decoded.sourceIdentity,
            python: decoded.python, driver: try resource(decoded.bundledDriverPath, fallback: decoded.driver),
            repository: try resource(decoded.bundledRepositoryPath, fallback: decoded.repository),
            closurePins: decoded.closurePins, numericalRuntimePins: decoded.numericalRuntimePins,
            referenceImplementationSHA256: decoded.referenceImplementationSHA256,
            timeoutSeconds: decoded.timeoutSeconds, bundledRepositoryPath: nil, bundledDriverPath: nil)
        guard manifest.schema == "trusted-custom-shape-authoring-provider/1",
              manifest.sourceIdentity == generatorImplementationIdentity,
              !manifest.numericalRuntimePins.isEmpty, manifest.numericalRuntimePins.count <= 256,
              [manifest.python, manifest.driver, manifest.repository].allSatisfy({ $0.isFileURL && $0.path.hasPrefix("/") && $0.standardizedFileURL == $0.resolvingSymlinksInPath() }) else { throw failure("provider_binding") }
        let reference = manifest.repository.appendingPathComponent("Sources/BalloonSpace/FrozenRoundStandardNeckProfile.swift")
        guard CustomShapeDigest.sha256(try CustomShapeNativeGenerationTool.read(reference)) == manifest.referenceImplementationSHA256 else { throw failure("provider_binding") }
        try verifyRuntime(manifest)
        let outputRoot = storageRoot.deletingLastPathComponent().appendingPathComponent("custom-shape-authoring", isDirectory: true)
        guard outputRoot.standardizedFileURL == outputRoot.resolvingSymlinksInPath() else { throw failure("provider_binding") }
        let tool = try CustomShapeNativeGenerationTool(configuration: .init(python: manifest.python, driver: manifest.driver,
            repository: manifest.repository, jobsRoot: outputRoot.appendingPathComponent("jobs"),
            driverSHA256: manifest.closurePins["driver"] ?? "", timeoutSeconds: manifest.timeoutSeconds))
        guard tool.closureSHA256 == CustomShapeDigest.sha256(try CustomShapeDigest.encode(manifest.closurePins)) else { throw failure("provider_binding") }
        // No output directory is created until the trusted configuration has been checked.
        try FileManager.default.createDirectory(at: outputRoot, withIntermediateDirectories: true)
        let candidates = CustomShapeCandidateStore(root: outputRoot.appendingPathComponent("candidates"))
        let candidateRoot = candidates.root
        let coordinator = try CustomShapeGenerationCoordinator(sourceStore: CustomShapeStore(root: storageRoot), candidateStore: candidates,
            tool: tool, nativeImplementationSHA256: manifest.sourceIdentity, referenceImplementationSHA256: manifest.referenceImplementationSHA256,
            expectedNumericalRuntime: manifest.numericalRuntimePins)
        let closure = ["native": manifest.sourceIdentity, "tool": tool.closureSHA256,
            "numericalRuntime": CustomShapeDigest.sha256(try CustomShapeDigest.encode(manifest.numericalRuntimePins))]
        let dependencies: [CustomShapeCandidateBundle.Dependency] = [
            .init(name: "generator", revision: CustomShapeNativeGenerationTool.revision, sha256: CustomShapeDigest.sha256(try CustomShapeDigest.encode(closure))),
            .init(name: "standard-neck-reference", revision: FrozenRoundStandardNeckProfile.recipeID, sha256: manifest.referenceImplementationSHA256)]
        return CustomShapeAuthoringService(generate: { request in
            try verifyRuntime(manifest)
            return try await coordinator.generate(id: request.record.id, expectedDraftRevision: request.record.revision,
                expectedSourceSHA256: request.record.sourceSHA256, expectedOptions: request.record.options,
                recipe: .singleRegion(transitionHeightMeters: request.transitionHeightMeters), expectedCandidateRevision: request.previousCandidateRevision).candidate
        }, load: { record in
            try CustomShapeCandidateStore(root: candidateRoot).loadGenerated(draft: record, dependencies: dependencies)
        })
    }
    private static func verifyRuntime(_ manifest: Manifest) throws {
        for (path, expected) in manifest.numericalRuntimePins {
            let url = URL(fileURLWithPath: path)
            guard path.hasPrefix("/"), url.standardizedFileURL == url.resolvingSymlinksInPath(),
                  CustomShapeDigest.sha256(try CustomShapeNativeGenerationTool.read(url)) == expected else { throw failure("provider_binding") }
        }
    }
    private static func failure(_ code: String) -> CustomShapeGenerationFailure {
        .init(code: code, reason: "受信任的草稿生成器未配置或不匹配。原草稿已保留。")
    }
}
