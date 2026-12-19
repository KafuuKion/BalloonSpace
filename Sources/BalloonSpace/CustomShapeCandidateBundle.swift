import Foundation
import BalloonCore

/// Root's 2026-10-01 candidate contract. Byte integrity only: no generator, certifier,
/// schema-2 storage, runtime registration or topology/physical validation is implemented.
enum CustomShapeCandidateBundle {
    static let contractVersion = "custom-shape-candidate-bundle-v1"
    // Existing four attachment roles share their former total budget.
    static let generatedPayloadByteLimit = 4 * 8_000_000
    static let generatedContractVersion = "custom-shape-generated-candidate-bundle-v2"
    static let generatedDependencyNames: Set<String> = ["generator", "standard-neck-reference"]
    static let digestVersion = "sorted-json-role-dependency-v1"
    static let requiredDependencyNames: Set<String> = ["generator", "standard-neck-reference", "certifier"]

    enum Stage: String, Codable, Sendable { case integrityPrepared, generatedUncertified }
    enum FutureReport: String, Codable, Sendable { case pending }
    enum SemanticValidation: String, Codable, Sendable { case unvalidated }
    enum Role: String, Codable, CaseIterable, Hashable, Sendable {
        case mesh, ssfSidecar, localFillMapping, mappingRecipe, materialRegions
        var relativePath: String {
            switch self {
            case .mesh: return "generated.balloonmesh"
            case .ssfSidecar: return "ssf.json"
            case .localFillMapping: return "local-fill-mapping.bin"
            case .mappingRecipe: return "mapping-recipe.json"
            case .materialRegions: return "material-regions.json"
            }
        }
    }

    /// Opaque except for mesh JSON decoding/provenance. The declared version is bound
    /// to the bytes, not an assertion that this format's semantics have been validated.
    struct File: Equatable, Sendable {
        let role: Role
        let version: String
        let bytes: Data
        var relativePath: String { role.relativePath }
    }
    struct Dependency: Equatable, Codable, Sendable {
        let name: String
        let revision: String
        let sha256: String
    }
    struct FileDigest: Equatable, Codable, Sendable {
        let role: Role
        let relativePath: String
        let version: String
        let byteCount: Int
        let sha256: String
    }
    struct Recipe: Equatable, Codable, Sendable {
        let digestVersion: String
        let id: CustomShapeID
        let sourceSHA256: String
        let options: CustomShapeImportOptions
        let conversionRecipe: CustomShapeGeometryInput.ConversionRecipe
        let convertedSelection: CustomShapeGeometryInput.Selection
        let generation: CustomShapeGeneration
        let dependencySHA256: String
        let dependencies: [Dependency]
    }
    struct Manifest: Equatable, Codable, Sendable {
        let contractVersion: String
        let digestVersion: String
        let stage: Stage
        let futureReport: FutureReport
        /// Explicitly includes SSF, delta data, mapping/recipe and material-region semantics.
        let semanticValidation: SemanticValidation
        let recipe: Recipe
        let files: [FileDigest]
        /// Keeps the existing meaning: SHA-256 of mesh bytes only.
        let assetSHA256: String
        let recipeSHA256: String
        let bundleSHA256: String
        var id: CustomShapeID { recipe.id }
        var sourceSHA256: String { recipe.sourceSHA256 }
    }
    struct Prepared: Equatable, Sendable {
        let manifest: Manifest
        let manifestBytes: Data
        let files: [File]
        var stage: Stage { manifest.stage }
        var futureReport: FutureReport { .pending }
        var semanticValidation: SemanticValidation { .unvalidated }
        /// The existing generator attachment records this separately from draft options.
        var recordedTransitionHeightMeters: Double? { recordedPreparation?.preparationRecipe.transitionHeightMeters }
        var requestedTransitionHeightMeters: Double? {
            guard let recorded = recordedPreparation else { return nil }
            return recorded.requestedPreparationRecipe?.transitionHeightMeters ?? recorded.preparationRecipe.transitionHeightMeters
        }
        var requestedAutomaticTransitionHeight: Bool { recordedPreparation?.requestedAutomaticTransitionHeight == true }
        private var recordedPreparation: RecordedPreparation? {
            guard let file = files.first(where: { $0.role == .mappingRecipe }) else { return nil }
            return try? JSONDecoder().decode(RecordedPreparation.self, from: file.bytes)
        }
        private struct RecordedPreparation: Decodable {
            struct Recipe: Decodable { let transitionHeightMeters: Double }
            let preparationRecipe: Recipe
            let requestedPreparationRecipe: Recipe?
            let requestedAutomaticTransitionHeight: Bool?
        }
        // Deliberately no registration-eligibility property or certification report.
    }
    enum IntegrityError: Error, Equatable {
        case invalidSHA256
        case invalidDependencies
        case contradictoryGeneratorRevision
        case invalidFileSet
        case invalidFileVersion
        case geometryInputMismatch
        case meshProvenanceMismatch
        case manifestMismatch
        case expectedBundleMismatch
    }

    static func fitsGeneratedPayload(_ byteCounts: [Int]) -> Bool {
        var remaining = generatedPayloadByteLimit
        for count in byteCounts {
            guard count > 0, count <= remaining else { return false }
            remaining -= count
        }
        return true
    }

    private struct DependencyPayload: Encodable {
        let digestVersion: String
        let dependencies: [Dependency]
    }
    private struct BundlePayload: Encodable {
        let contractVersion: String
        let digestVersion: String
        let stage: Stage
        let futureReport: FutureReport
        let semanticValidation: SemanticValidation
        let recipe: Recipe
        let files: [FileDigest]
        let assetSHA256: String
        let recipeSHA256: String
    }

    /// Canonical v1 bytes: JSONEncoder.sortedKeys, compact JSON, default escaping;
    /// dependencies sorted by ASCII name. File arrays are sorted by Role.rawValue.
    /// These bytes are exposed for an independent digest-vector check.
    static func canonicalDependencyPayload(_ dependencies: [Dependency], stage: Stage = .integrityPrepared) throws -> Data {
        try CustomShapeDigest.encode(DependencyPayload(digestVersion: digestVersion,
                                                       dependencies: sortedDependencies(dependencies, stage: stage)))
    }

    /// Reprepare the actual source/request before binding any candidate files. Dependency
    /// hashes bind supplied declarations only. A future runner must measure real dependency
    /// bytes and prove which implementations actually executed; this function cannot do so.
    static func prepare(input: CustomShapeGeometryInput, generation: CustomShapeGeneration,
                        dependencies: [Dependency], files: [File], stage: Stage = .integrityPrepared) throws -> Prepared {
        try validateSHA(input.sourceSHA256)
        let actual = try CustomShapeGeometryInput.prepare(id: input.id, sourceSVG: input.sourceSVG,
                                                         expectedSourceSHA256: input.sourceSHA256,
                                                         options: input.requestedOptions,
                                                         automaticAnchorPolicy: input.conversionRecipe.automaticAnchorPolicy)
        guard actual == input else { throw IntegrityError.geometryInputMismatch }
        try generation.validate(options: actual.requestedOptions)
        let dependencies = try sortedDependencies(dependencies, stage: stage)
        guard dependencies.first(where: { $0.name == "generator" })?.revision == generation.pipelineRevision else {
            throw IntegrityError.contradictoryGeneratorRevision
        }
        let files = try sortedFiles(files)
        let meshFile = files.first(where: { $0.role == .mesh })!
        let mesh = try BalloonMeshAsset.load(meshFile.bytes)
        guard mesh.shape == actual.id.rawValue, mesh.sourceSVG == "source.svg",
              mesh.sourceSHA256 == actual.sourceSHA256, mesh.schema == meshFile.version else {
            throw IntegrityError.meshProvenanceMismatch
        }
        let dependencyHash = CustomShapeDigest.sha256(try canonicalDependencyPayload(dependencies, stage: stage))
        let recipe = Recipe(digestVersion: digestVersion, id: actual.id, sourceSHA256: actual.sourceSHA256,
                            options: actual.requestedOptions, conversionRecipe: actual.conversionRecipe,
                            convertedSelection: actual.selection, generation: generation,
                            dependencySHA256: dependencyHash, dependencies: dependencies)
        let recipeHash = CustomShapeDigest.sha256(try CustomShapeDigest.encode(recipe))
        let fileDigests = files.map { FileDigest(role: $0.role, relativePath: $0.relativePath, version: $0.version,
                                               byteCount: $0.bytes.count, sha256: CustomShapeDigest.sha256($0.bytes)) }
        let meshHash = CustomShapeDigest.sha256(meshFile.bytes)
        let payload = BundlePayload(contractVersion: contractVersion(for: stage), digestVersion: digestVersion,
                                    stage: stage, futureReport: .pending, semanticValidation: .unvalidated,
                                    recipe: recipe, files: fileDigests, assetSHA256: meshHash, recipeSHA256: recipeHash)
        let bundleHash = CustomShapeDigest.sha256(try CustomShapeDigest.encode(payload))
        let manifest = Manifest(contractVersion: contractVersion(for: stage), digestVersion: digestVersion,
                                stage: stage, futureReport: .pending, semanticValidation: .unvalidated,
                                recipe: recipe, files: fileDigests, assetSHA256: meshHash,
                                recipeSHA256: recipeHash, bundleSHA256: bundleHash)
        return Prepared(manifest: manifest, manifestBytes: try CustomShapeDigest.encode(manifest), files: files)
    }

    /// The caller supplies current expected request, generation and dependencies, plus a
    /// trusted bundle binding. Rebuilding both manifest and files cannot bypass that binding.
    /// Canonical manifest bytes are required; unknown fields, schema-1 manifests, stale
    /// recipes, reordered arrays and any claimed passed report are rejected.
    static func verify(manifestBytes: Data, sourceSVG: Data, expectedID: CustomShapeID,
                       expectedSourceSHA256: String, expectedOptions: CustomShapeImportOptions,
                       expectedGeneration: CustomShapeGeneration, expectedDependencies: [Dependency],
                       expectedBundleSHA256: String, files: [File], expectedStage: Stage = .integrityPrepared) throws -> Prepared {
        try validateSHA(expectedSourceSHA256)
        try validateSHA(expectedBundleSHA256)
        let manifest = try JSONDecoder().decode(Manifest.self, from: manifestBytes)
        try validateManifest(manifest, expectedStage: expectedStage)
        guard manifest.bundleSHA256 == expectedBundleSHA256 else { throw IntegrityError.expectedBundleMismatch }
        let input = try CustomShapeGeometryInput.prepare(id: expectedID, sourceSVG: sourceSVG,
                                                        expectedSourceSHA256: expectedSourceSHA256,
                                                        options: expectedOptions,
                                                        automaticAnchorPolicy: manifest.recipe.conversionRecipe.automaticAnchorPolicy)
        let actual = try prepare(input: input, generation: expectedGeneration,
                                 dependencies: expectedDependencies, files: files, stage: expectedStage)
        guard actual.manifest == manifest, actual.manifestBytes == manifestBytes else {
            throw IntegrityError.manifestMismatch
        }
        return actual
    }

    private static func validateSHA(_ hash: String) throws {
        guard hash.utf8.count == 64, hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw IntegrityError.invalidSHA256
        }
    }
    private static func validVersion(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.count <= 128 && text.utf8.allSatisfy { (33...126).contains($0) }
    }
    private static func contractVersion(for stage: Stage) -> String {
        stage == .integrityPrepared ? contractVersion : generatedContractVersion
    }
    private static func sortedDependencies(_ dependencies: [Dependency], stage: Stage = .integrityPrepared) throws -> [Dependency] {
        let required = stage == .integrityPrepared ? requiredDependencyNames : generatedDependencyNames
        guard dependencies.count == required.count,
              Set(dependencies.map(\.name)) == required,
              dependencies.allSatisfy({ validVersion($0.revision) }) else { throw IntegrityError.invalidDependencies }
        for dependency in dependencies { try validateSHA(dependency.sha256) }
        return dependencies.sorted { $0.name < $1.name }
    }
    /// Shared contract check, also used by generated storage before payload reads.
    static func validateRoles(_ roles: [Role]) throws {
        let required: Set<Role> = [.mesh, .ssfSidecar, .materialRegions]
        let set = Set(roles)
        guard roles.count == 4, set.count == roles.count, required.isSubset(of: set),
              set.contains(.localFillMapping) != set.contains(.mappingRecipe) else { throw IntegrityError.invalidFileSet }
    }
    private static func sortedFiles(_ files: [File]) throws -> [File] {
        try validateRoles(files.map(\.role))
        guard files.allSatisfy({ !$0.bytes.isEmpty && validVersion($0.version) }) else { throw IntegrityError.invalidFileVersion }
        return files.sorted { $0.role.rawValue < $1.role.rawValue }
    }
    private static func validateManifest(_ manifest: Manifest, expectedStage: Stage) throws {
        guard manifest.stage == expectedStage, manifest.contractVersion == contractVersion(for: expectedStage),
              manifest.futureReport == .pending, manifest.semanticValidation == .unvalidated,
              manifest.digestVersion == digestVersion,
              manifest.recipe.digestVersion == digestVersion else { throw IntegrityError.manifestMismatch }
        try validateSHA(manifest.sourceSHA256)
        try validateSHA(manifest.assetSHA256)
        try validateSHA(manifest.recipeSHA256)
        try validateSHA(manifest.bundleSHA256)
        try validateSHA(manifest.recipe.dependencySHA256)
        _ = try sortedDependencies(manifest.recipe.dependencies, stage: expectedStage)
        try validateRoles(manifest.files.map(\.role))
        for file in manifest.files {
            guard file.relativePath == file.role.relativePath, file.byteCount > 0, validVersion(file.version) else {
                throw IntegrityError.invalidFileSet
            }
            try validateSHA(file.sha256)
        }
    }
}
