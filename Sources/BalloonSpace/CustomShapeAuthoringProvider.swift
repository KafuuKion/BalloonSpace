import Foundation
import BalloonCore

/// Values only. The editor owns its task; the existing coordinator owns publication.
struct CustomShapeAuthoringService: Sendable {
    struct Request: Sendable {
        let record: CustomShapeRecord
        let transitionHeightMeters: Double
        let previousCandidateRevision: UUID?
        var automaticallyFitTransitionHeight = false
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
    private static let generatorImplementationIdentity = "c38621fe6451cc6baaf8bab4f6b7d46119a469904048e2d7632d613e9c985698"
    /// True only when this build bundles the generator manifest (builds with
    /// `BALLOON_SVG_AUTHORING_RUNTIME=none` do not), so the UI shows the
    /// "drafts only" wording instead of offering a generate button that cannot work.
    static var availableInProfile: Bool { hasBundledManifest(in: .main) }
    static func hasBundledManifest(in bundle: Bundle) -> Bool {
        bundle.url(forResource: "CustomShapeAuthoringProvider", withExtension: "json") != nil
    }
    /// Provisioned by the build owner, never selected from SVG metadata or a file picker.
    /// This is an environment input, separate from the compiled source identity.
    struct BundledRuntime: Codable, Sendable {
        let rootPath: String
        let pythonPath: String
        let versionPath: String
        let frameworksPath: String
        let librariesPath: String
        let manifestPath: String
        let manifestSHA256: String
        let canonicalPrefix: String
    }
    private struct RuntimeFiles: Decodable, Sendable {
        struct File: Decodable, Sendable { let path: String; let bytes: Int; let SHA256: String }
        let schema: String
        let files: [File]
    }
    private struct RuntimeBinding: Sendable {
        let root: URL
        let python: URL
        let version: URL
        let frameworks: URL
        let libraries: URL
        let catalog: URL
        let specification: BundledRuntime
    }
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
        let bundledRuntime: BundledRuntime?
        init(schema: String, sourceIdentity: String, python: URL, driver: URL, repository: URL,
             closurePins: [String: String], numericalRuntimePins: [String: String],
             referenceImplementationSHA256: String, timeoutSeconds: Double,
             bundledRepositoryPath: String?, bundledDriverPath: String?, bundledRuntime: BundledRuntime? = nil) {
            self.schema = schema; self.sourceIdentity = sourceIdentity; self.python = python
            self.driver = driver; self.repository = repository; self.closurePins = closurePins
            self.numericalRuntimePins = numericalRuntimePins
            self.referenceImplementationSHA256 = referenceImplementationSHA256; self.timeoutSeconds = timeoutSeconds
            self.bundledRepositoryPath = bundledRepositoryPath; self.bundledDriverPath = bundledDriverPath
            self.bundledRuntime = bundledRuntime
        }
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
        let runtime: RuntimeBinding?
        if let specification = decoded.bundledRuntime {
            let root = try resource(specification.rootPath, fallback: resources)
            let binding = RuntimeBinding(root: root,
                python: try contained(specification.pythonPath, in: root),
                version: try contained(specification.versionPath, in: root),
                frameworks: try contained(specification.frameworksPath, in: root),
                libraries: try contained(specification.librariesPath, in: root),
                catalog: try contained(specification.manifestPath, in: root), specification: specification)
            guard specification.canonicalPrefix.hasPrefix("/"),
                  URL(fileURLWithPath: specification.canonicalPrefix).standardizedFileURL.path == specification.canonicalPrefix,
                  FileManager.default.isExecutableFile(atPath: binding.python.path) else { throw failure("provider_binding") }
            runtime = binding
        } else { runtime = nil }
        guard runtime != nil else { throw failure("provider_binding") }
        let manifest = Manifest(schema: decoded.schema, sourceIdentity: decoded.sourceIdentity,
            python: runtime?.python ?? decoded.python, driver: try resource(decoded.bundledDriverPath, fallback: decoded.driver),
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
        try verifyRuntime(manifest, binding: runtime)
        let outputRoot = storageRoot.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent("custom-shape-authoring", isDirectory: true)
        guard outputRoot.standardizedFileURL == outputRoot.resolvingSymlinksInPath() else { throw failure("provider_binding") }
        let tool = try CustomShapeNativeGenerationTool(configuration: .init(python: manifest.python, driver: manifest.driver,
            repository: manifest.repository, jobsRoot: outputRoot.appendingPathComponent("jobs"),
            driverSHA256: manifest.closurePins["driver"] ?? "", timeoutSeconds: manifest.timeoutSeconds,
            frameworkSearchPath: runtime?.frameworks, librarySearchPath: runtime?.libraries,
            runtimeRelocation: runtime.map { CustomShapeNativeGenerationTool.RuntimeRelocation(actualPrefix: $0.version,
                canonicalPrefix: $0.specification.canonicalPrefix, expectedPins: manifest.numericalRuntimePins) }))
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
        // Retain exact bindings for candidates generated by the earlier reviewed closures.
        func binding(for pins: [String: String]) throws -> [CustomShapeCandidateBundle.Dependency] {
            var old = closure
            old["tool"] = CustomShapeDigest.sha256(try CustomShapeDigest.encode(pins))
            return [.init(name: "generator", revision: CustomShapeNativeGenerationTool.revision,
                          sha256: CustomShapeDigest.sha256(try CustomShapeDigest.encode(old))), dependencies[1]]
        }
        var previousPins = manifest.closurePins
        previousPins["scripts/ssf_standard/reference_topology_repair.py"] = "ed0d28a7bc64fbec45eb65c96bc209ebb91cc39efc3454d351f312ec40c4f7f2"
        let beforeExactPartition = try binding(for: previousPins)
        previousPins["scripts/ssf_standard/seed_api.py"] = "b65d4242296cc84dc6390fcbe8588eaadfa472af431544968d13c379ec283a22"
        previousPins["scripts/ssf_standard/ssf_generator_rn3.py"] = "c17094fbb0f3fce10ce1d1bd614cbc250e6be20ccbe2371be79cd7dce9b1e3b4"
        let beforeAuthoredNeck = try binding(for: previousPins)
        previousPins["driver"] = "d2e6016c5e246c22ad4f4803ea5fb46548789a6ea13993f3f44f869cc235ccc0"
        previousPins["scripts/ssf_standard/chart_render_mapping.py"] = "9082cbe727a7beb0856c33483af18dec1a36453f6e557b0b1b958f7284b02df4"
        previousPins["scripts/ssf_standard/authoring_boundary_report.py"] = "5ce911bfd3f5ce76f7d1e50bf8248835095427c3c34fe44fe7998f68af4b362d"
        let previousDependencies = [beforeExactPartition, beforeAuthoredNeck, try binding(for: previousPins)]
        return CustomShapeAuthoringService(generate: { request in
            try verifyRuntime(manifest, binding: runtime)
            return try await coordinator.generate(id: request.record.id, expectedDraftRevision: request.record.revision,
                expectedSourceSHA256: request.record.sourceSHA256, expectedOptions: request.record.options,
                recipe: .singleRegion(transitionHeightMeters: request.transitionHeightMeters,
                                      connection: request.record.options.standardNeckConnection),
                expectedCandidateRevision: request.previousCandidateRevision,
                automaticallyFitTransitionHeight: request.automaticallyFitTransitionHeight).candidate
        }, load: { record in
            try CustomShapeCandidateStore(root: candidateRoot).loadGenerated(draft: record, dependencies: dependencies, previousDependencies: previousDependencies)
        })
    }
    private static func contained(_ relative: String, in root: URL) throws -> URL {
        guard !relative.isEmpty, !relative.hasPrefix("/"),
              !relative.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }) else { throw failure("provider_binding") }
        let url = root.appendingPathComponent(relative).standardizedFileURL
        guard url.path.hasPrefix(root.path + "/"), url == url.resolvingSymlinksInPath() else { throw failure("provider_binding") }
        return url
    }
    private static func verifyRuntime(_ manifest: Manifest, binding: RuntimeBinding?) throws {
        if let binding {
            let bytes = try CustomShapeNativeGenerationTool.read(binding.catalog, maximum: 2_000_000)
            guard CustomShapeDigest.sha256(bytes) == binding.specification.manifestSHA256 else { throw failure("provider_binding") }
            let catalog = try JSONDecoder().decode(RuntimeFiles.self, from: bytes)
            guard catalog.schema == "bundled-python-runtime/1", !catalog.files.isEmpty, catalog.files.count <= 10000,
                  Set(catalog.files.map(\.path)).count == catalog.files.count,
                  catalog.files.allSatisfy({ $0.bytes >= 0 && $0.bytes <= 64_000_000 }),
                  catalog.files.reduce(Int64(0), { $0 + Int64($1.bytes) }) <= 512_000_000 else { throw failure("provider_binding") }
            let expectedFiles = Set(catalog.files.map(\.path))
            guard expectedFiles.contains(binding.specification.pythonPath),
                  !expectedFiles.contains(binding.specification.manifestPath) else { throw failure("provider_binding") }
            for canonical in manifest.numericalRuntimePins.keys {
                let prefix = binding.specification.canonicalPrefix
                guard canonical.hasPrefix(prefix + "/") else { throw failure("provider_binding") }
                let relative = binding.specification.versionPath + "/" + String(canonical.dropFirst(prefix.count + 1))
                guard expectedFiles.contains(relative) else { throw failure("provider_binding") }
            }
            var folders = [binding.root], actualFiles = Set<String>(), entries = 0
            while let folder = folders.popLast() {
                for item in try FileManager.default.contentsOfDirectory(at: folder,
                    includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]) {
                    entries += 1
                    guard entries <= 20000 else { throw failure("provider_binding") }
                    let values = try item.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
                    guard values.isSymbolicLink != true else { throw failure("provider_binding") }
                    if values.isDirectory == true { folders.append(item) }
                    else {
                        let path = item.resolvingSymlinksInPath().path
                        guard values.isRegularFile == true, path.hasPrefix(binding.root.path + "/") else { throw failure("provider_binding") }
                        actualFiles.insert(String(path.dropFirst(binding.root.path.count + 1)))
                    }
                }
            }
            guard actualFiles == expectedFiles.union([binding.specification.manifestPath]) else { throw failure("provider_binding") }
            for file in catalog.files {
                let actual = try contained(file.path, in: binding.root)
                let value = try CustomShapeNativeGenerationTool.read(actual, maximum: 64_000_000)
                guard value.count == file.bytes, CustomShapeDigest.sha256(value) == file.SHA256 else { throw failure("provider_binding") }
            }
        }
        for (path, expected) in manifest.numericalRuntimePins {
            let url: URL
            if let binding {
                let prefix = binding.specification.canonicalPrefix
                guard path.hasPrefix(prefix + "/") else { throw failure("provider_binding") }
                url = try contained(String(path.dropFirst(prefix.count + 1)), in: binding.version)
            } else { url = URL(fileURLWithPath: path) }
            guard path.hasPrefix("/"), url.standardizedFileURL == url.resolvingSymlinksInPath(),
                  CustomShapeDigest.sha256(try CustomShapeNativeGenerationTool.read(url)) == expected else { throw failure("provider_binding") }
        }
    }
    private static func failure(_ code: String) -> CustomShapeGenerationFailure {
        .init(code: code, reason: "受信任的草稿生成器未配置或不匹配。原草稿已保留。")
    }
}
